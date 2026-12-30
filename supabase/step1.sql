-- Glance step 1: a read-only table that proves the widget can show Supabase data.
-- Paste into the Supabase SQL editor and run it once.
-- Anyone holding the publishable key can read this table, so keep private text out of it.

begin;

create table public.widget_probe (
  id bigint generated always as identity primary key,
  sender_name text not null,
  body text not null
    constraint widget_probe_body_length
    check (char_length(btrim(body, E' \t\r\n')) between 1 and 140),
  updated_at timestamptz not null default now()
);

alter table public.widget_probe enable row level security;

-- SELECT only. With no insert, update or delete policy, RLS blocks those for anon.
create policy "anon can read widget_probe"
  on public.widget_probe
  for select
  to anon
  using (true);

-- Drop any default table privileges, then give back read access only.
revoke all on table public.widget_probe from anon, authenticated;
grant select on table public.widget_probe to anon;

insert into public.widget_probe (sender_name, body, updated_at) values
  ('Mina', 'Hello from Supabase! This is a live message.', now()),
  ('Theo', 'Tap the arrow on the widget to see me.', now() - interval '10 minutes');

commit;
