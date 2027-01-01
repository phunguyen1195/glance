-- Glance step 2: accounts, friends and messages.
-- Paste into the Supabase SQL editor and run it once, after step1.sql.
--
-- How access works:
--   * The app can only READ these tables, and only the rows the policies below allow.
--   * Every change goes through a function that checks who is asking.
--   * Phone numbers are never copied here. They stay in auth.users, which the app can't read,
--     so nobody can fetch another person's number.

begin;

-- Tables ---------------------------------------------------------------------

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  name text not null
    constraint profiles_name_length
    check (char_length(btrim(name, E' \t\r\n')) between 1 and 40),
  created_at timestamptz not null default now()
);

create table public.friendships (
  id uuid primary key default gen_random_uuid(),
  requester_id uuid not null
    constraint friendships_requester_fkey references public.profiles (id) on delete cascade,
  recipient_id uuid not null
    constraint friendships_recipient_fkey references public.profiles (id) on delete cascade,
  status text not null default 'pending'
    constraint friendships_status check (status in ('pending', 'accepted')),
  created_at timestamptz not null default now(),
  accepted_at timestamptz,
  constraint friendships_not_self check (requester_id <> recipient_id)
);

-- One row per pair of people, whichever of them asked first.
create unique index friendships_one_per_pair on public.friendships
  (least(requester_id, recipient_id), greatest(requester_id, recipient_id));
create index friendships_requester_idx on public.friendships (requester_id);
create index friendships_recipient_idx on public.friendships (recipient_id);

-- The latest message from one person to another. Sending again replaces it.
create table public.messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null
    constraint messages_sender_fkey references public.profiles (id) on delete cascade,
  receiver_id uuid not null
    constraint messages_receiver_fkey references public.profiles (id) on delete cascade,
  plugin text not null default 'text'
    constraint messages_plugin check (plugin in ('text')),
  body text not null
    constraint messages_body_length
    check (char_length(btrim(body, E' \t\r\n')) between 1 and 140),
  created_at timestamptz not null default now(),  -- first message between these two, this way round
  updated_at timestamptz not null default now(),  -- when the current message was sent
  constraint messages_one_per_pair unique (sender_id, receiver_id),
  constraint messages_not_self check (sender_id <> receiver_id)
);

create index messages_receiver_idx on public.messages (receiver_id);

-- Reading --------------------------------------------------------------------

alter table public.profiles enable row level security;
alter table public.friendships enable row level security;
alter table public.messages enable row level security;

-- Remove Supabase's default table privileges, then allow signed-in people to read.
revoke all on table public.profiles, public.friendships, public.messages
  from public, anon, authenticated;
grant select on table public.profiles, public.friendships, public.messages
  to authenticated;

create policy "people can read their own requests and friendships"
  on public.friendships
  for select
  to authenticated
  using ((select auth.uid()) in (requester_id, recipient_id));

create policy "people can read their own name and names they are connected to"
  on public.profiles
  for select
  to authenticated
  using (
    id = (select auth.uid())
    or exists (
      select 1
      from public.friendships f
      where (f.requester_id = (select auth.uid()) and f.recipient_id = profiles.id)
         or (f.recipient_id = (select auth.uid()) and f.requester_id = profiles.id)
    )
  );

create policy "only the sender and receiver can read a message"
  on public.messages
  for select
  to authenticated
  using ((select auth.uid()) in (sender_id, receiver_id));

-- Changing -------------------------------------------------------------------
-- These run with the owner's rights, so each one checks auth.uid() itself.
-- The exception messages are codes that the app turns into friendly text.

-- Finishes sign-up. The number must already be verified. If the account exists, its name is kept.
create function public.create_profile(p_name text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_name text := btrim(coalesce(p_name, ''), E' \t\r\n');
begin
  if not exists (
    select 1 from auth.users u
    where u.id = v_user and u.phone_confirmed_at is not null
  ) then
    raise exception 'phone_not_verified';
  end if;

  if char_length(v_name) not between 1 and 40 then
    raise exception 'invalid_name';
  end if;

  insert into public.profiles (id, name) values (v_user, v_name)
  on conflict (id) do nothing;

  return (select p.name from public.profiles p where p.id = v_user);
end;
$$;

-- Changes your own name. There is no way to name another person, so nobody can edit someone else.
create function public.update_name(p_name text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text := btrim(coalesce(p_name, ''), E' \t\r\n');
begin
  if char_length(v_name) not between 1 and 40 then
    raise exception 'invalid_name';
  end if;

  update public.profiles set name = v_name where id = auth.uid();
  if not found then
    raise exception 'no_profile';
  end if;

  return v_name;
end;
$$;

create function public.send_friend_request(p_phone text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  -- auth.users stores numbers as digits with the country code and no plus sign.
  v_phone text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  v_recipient uuid;
  v_existing public.friendships;
begin
  if not exists (select 1 from public.profiles p where p.id = v_user) then
    raise exception 'no_profile';
  end if;

  if char_length(v_phone) not between 8 and 15 then
    raise exception 'invalid_phone';
  end if;

  select u.id into v_recipient
  from auth.users u
  join public.profiles p on p.id = u.id
  where u.phone = v_phone and u.phone_confirmed_at is not null;

  if v_recipient is null then
    raise exception 'no_account';
  end if;
  if v_recipient = v_user then
    raise exception 'cannot_add_self';
  end if;

  begin
    insert into public.friendships (requester_id, recipient_id)
    values (v_user, v_recipient);
  exception when unique_violation then
    select * into v_existing
    from public.friendships f
    where least(f.requester_id, f.recipient_id) = least(v_user, v_recipient)
      and greatest(f.requester_id, f.recipient_id) = greatest(v_user, v_recipient);

    if v_existing.status = 'accepted' then
      raise exception 'already_friends';
    elsif v_existing.requester_id = v_user then
      raise exception 'already_requested';
    else
      raise exception 'they_already_requested';
    end if;
  end;
end;
$$;

-- Only the person who received the request can accept it.
create function public.accept_friend_request(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.friendships
  set status = 'accepted', accepted_at = now()
  where id = p_id and recipient_id = auth.uid() and status = 'pending';

  if not found then
    raise exception 'request_not_found';
  end if;
end;
$$;

-- Only the person who received the request can decline it.
create function public.decline_friend_request(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.friendships
  where id = p_id and recipient_id = auth.uid() and status = 'pending';

  if not found then
    raise exception 'request_not_found';
  end if;
end;
$$;

-- Either friend can end a friendship, which also deletes their messages to each other.
-- A pending request can be cancelled by whoever sent it.
create function public.remove_friendship(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_requester uuid;
  v_recipient uuid;
begin
  delete from public.friendships
  where id = p_id
    and (
      (status = 'accepted' and auth.uid() in (requester_id, recipient_id))
      or (status = 'pending' and requester_id = auth.uid())
    )
  returning requester_id, recipient_id into v_requester, v_recipient;

  if not found then
    raise exception 'request_not_found';
  end if;

  delete from public.messages m
  where (m.sender_id = v_requester and m.receiver_id = v_recipient)
     or (m.sender_id = v_recipient and m.receiver_id = v_requester);
end;
$$;

-- Sends a message to an accepted friend, replacing your last one to them.
-- The sender is always whoever is signed in, so nobody can write as someone else.
create function public.send_message(p_receiver uuid, p_body text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_body text := btrim(coalesce(p_body, ''), E' \t\r\n');
begin
  if char_length(v_body) not between 1 and 140 then
    raise exception 'invalid_message';
  end if;

  -- The lock makes a removal happening at the same moment wait, so no message is left behind.
  perform 1
  from public.friendships f
  where f.status = 'accepted'
    and ((f.requester_id = v_user and f.recipient_id = p_receiver)
      or (f.recipient_id = v_user and f.requester_id = p_receiver))
  for share;

  if not found then
    raise exception 'not_friends';
  end if;

  insert into public.messages (sender_id, receiver_id, body)
  values (v_user, p_receiver, v_body)
  on conflict (sender_id, receiver_id) do update
  set body = excluded.body, plugin = excluded.plugin, updated_at = now();
end;
$$;

-- Functions are callable by everyone by default, so close them and open them to signed-in people.
revoke execute on function
  public.create_profile(text),
  public.update_name(text),
  public.send_friend_request(text),
  public.accept_friend_request(uuid),
  public.decline_friend_request(uuid),
  public.remove_friendship(uuid),
  public.send_message(uuid, text)
from public, anon, authenticated;

grant execute on function
  public.create_profile(text),
  public.update_name(text),
  public.send_friend_request(text),
  public.accept_friend_request(uuid),
  public.decline_friend_request(uuid),
  public.remove_friendship(uuid),
  public.send_message(uuid, text)
to authenticated;

commit;

-- Let the API see the new tables and functions straight away.
notify pgrst, 'reload schema';
