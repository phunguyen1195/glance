-- Optional: checks that step2.sql protects people's data. Run it after step2.sql.
-- It creates four pretend people, tries things that should and shouldn't work, then undoes
-- everything, so your real accounts are untouched. The result says PASSED or lists what failed.

do $check$
declare
  ana uuid := gen_random_uuid();
  ben uuid := gen_random_uuid();
  cat uuid := gen_random_uuid();
  dan uuid := gen_random_uuid();   -- never verified a number
  request uuid;
  n int;
  problems text := '';
  finished boolean := false;
begin
  begin
    insert into auth.users (id, phone, phone_confirmed_at) values
      (ana, '999000000000001', now()),
      (ben, '999000000000002', now()),
      (cat, '999000000000003', now()),
      (dan, '999000000000004', null);

    -- Act as Dan, whose number isn't verified.
    perform set_config('request.jwt.claims', json_build_object('sub', dan, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', dan::text, true);
    set local role authenticated;
    begin
      perform public.create_profile('Dan');
      problems := problems || 'an unverified number could create an account; ';
    exception when raise_exception then
      if sqlerrm <> 'phone_not_verified' then problems := problems || 'Dan: ' || sqlerrm || '; '; end if;
    end;

    -- Ben and Cat sign up.
    perform set_config('request.jwt.claims', json_build_object('sub', ben, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', ben::text, true);
    perform public.create_profile('Ben');
    perform set_config('request.jwt.claims', json_build_object('sub', cat, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', cat::text, true);
    perform public.create_profile('Cat');

    -- Ana signs up and adds Ben.
    perform set_config('request.jwt.claims', json_build_object('sub', ana, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', ana::text, true);
    perform public.create_profile('Ana');

    select count(*) into n from public.profiles;
    if n <> 1 then problems := problems || 'Ana can see strangers'' names; '; end if;

    begin
      perform public.send_friend_request('999000000000001');
      problems := problems || 'Ana could add herself; ';
    exception when raise_exception then
      if sqlerrm <> 'cannot_add_self' then problems := problems || 'self: ' || sqlerrm || '; '; end if;
    end;
    begin
      perform public.send_friend_request('999000000000004');
      problems := problems || 'an unfinished account could be added; ';
    exception when raise_exception then
      if sqlerrm <> 'no_account' then problems := problems || 'unknown: ' || sqlerrm || '; '; end if;
    end;

    perform public.send_friend_request('+999 000 000 000 002');
    select f.id into request from public.friendships f where f.requester_id = ana;
    if request is null then problems := problems || 'Ana can''t see the request she sent; '; end if;

    select count(*) into n from public.profiles;
    if n <> 2 then problems := problems || 'Ana should see her own name and Ben''s only; '; end if;

    begin
      perform public.send_friend_request('999000000000002');
      problems := problems || 'a duplicate request was allowed; ';
    exception when raise_exception then
      if sqlerrm <> 'already_requested' then problems := problems || 'duplicate: ' || sqlerrm || '; '; end if;
    end;
    begin
      perform public.accept_friend_request(request);
      problems := problems || 'Ana could accept her own request; ';
    exception when raise_exception then
      if sqlerrm <> 'request_not_found' then problems := problems || 'own accept: ' || sqlerrm || '; '; end if;
    end;
    begin
      update public.friendships set status = 'accepted' where id = request;
      problems := problems || 'the app could change friendships directly; ';
    exception when insufficient_privilege then null;
    end;
    begin
      insert into public.friendships (requester_id, recipient_id, status) values (cat, ana, 'accepted');
      problems := problems || 'the app could add friendships directly; ';
    exception when insufficient_privilege then null;
    end;
    begin
      select count(*) into n from auth.users;
      problems := problems || 'the app could read phone numbers; ';
    exception when insufficient_privilege then null;
    end;

    -- Ana can rename herself, and can't touch Ben's profile or message him before he accepts.
    perform public.update_name('  Anna  ');
    select count(*) into n from public.profiles p where p.id = ana and p.name = 'Anna';
    if n <> 1 then problems := problems || 'changing your own name did not work; '; end if;
    select count(*) into n from public.profiles p where p.id = ben and p.name = 'Ben';
    if n <> 1 then problems := problems || 'Ana''s rename changed Ben; '; end if;
    begin
      update public.profiles set name = 'Hacked' where id = ben;
      problems := problems || 'the app could edit profiles directly; ';
    exception when insufficient_privilege then null;
    end;
    begin
      perform public.send_message(ben, 'Too soon');
      problems := problems || 'a message was sent before the request was accepted; ';
    exception when raise_exception then
      if sqlerrm <> 'not_friends' then problems := problems || 'not_friends expected, got ' || sqlerrm || '; '; end if;
    end;

    -- Cat isn't involved, so she must not see or touch the request.
    perform set_config('request.jwt.claims', json_build_object('sub', cat, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', cat::text, true);
    select count(*) into n from public.friendships;
    if n <> 0 then problems := problems || 'Cat can see other people''s requests; '; end if;
    begin
      perform public.accept_friend_request(request);
      problems := problems || 'Cat could accept someone else''s request; ';
    exception when raise_exception then null;
    end;
    begin
      perform public.decline_friend_request(request);
      problems := problems || 'Cat could decline someone else''s request; ';
    exception when raise_exception then null;
    end;
    begin
      perform public.remove_friendship(request);
      problems := problems || 'Cat could cancel someone else''s request; ';
    exception when raise_exception then null;
    end;

    -- Ben can't send one back, and can accept.
    perform set_config('request.jwt.claims', json_build_object('sub', ben, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', ben::text, true);
    begin
      perform public.send_friend_request('999000000000001');
      problems := problems || 'a second request the other way was allowed; ';
    exception when raise_exception then
      if sqlerrm <> 'they_already_requested' then problems := problems || 'reverse: ' || sqlerrm || '; '; end if;
    end;
    perform public.accept_friend_request(request);
    select count(*) into n from public.friendships f where f.id = request and f.status = 'accepted';
    if n <> 1 then problems := problems || 'accepting did not work; '; end if;

    -- Messages: Ana writes to Ben twice, and the second replaces the first.
    perform set_config('request.jwt.claims', json_build_object('sub', ana, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', ana::text, true);
    perform public.send_message(ben, 'First');
    perform public.send_message(ben, '  Second  ');
    select count(*) into n from public.messages;
    if n <> 1 then problems := problems || 'a new message did not replace the old one; '; end if;
    select count(*) into n from public.messages m
    where m.sender_id = ana and m.receiver_id = ben and m.body = 'Second' and m.plugin = 'text';
    if n <> 1 then problems := problems || 'Ana''s message was not saved correctly; '; end if;
    perform public.send_message(ben, repeat('x', 140));
    perform public.send_message(ben, 'Second');
    begin
      perform public.send_message(ben, E' \n ');
      problems := problems || 'a blank message was allowed; ';
    exception when raise_exception then
      if sqlerrm <> 'invalid_message' then problems := problems || 'invalid_message expected, got ' || sqlerrm || '; '; end if;
    end;
    begin
      perform public.send_message(ben, repeat('x', 141));
      problems := problems || 'a message over 140 characters was allowed; ';
    exception when raise_exception then
      if sqlerrm <> 'invalid_message' then problems := problems || 'invalid_message expected, got ' || sqlerrm || '; '; end if;
    end;
    begin
      perform public.send_message(ana, 'Me');
      problems := problems || 'Ana could message herself; ';
    exception when raise_exception then
      if sqlerrm <> 'not_friends' then problems := problems || 'not_friends expected, got ' || sqlerrm || '; '; end if;
    end;
    begin
      perform public.send_message(cat, 'Hi');
      problems := problems || 'Ana could message a stranger; ';
    exception when raise_exception then
      if sqlerrm <> 'not_friends' then problems := problems || 'not_friends expected, got ' || sqlerrm || '; '; end if;
    end;
    begin
      update public.messages set receiver_id = cat where sender_id = ana;
      problems := problems || 'a message could be moved to someone else; ';
    exception when insufficient_privilege then null;
    end;

    -- Ben can read it and reply, but can't change it or write as Ana.
    perform set_config('request.jwt.claims', json_build_object('sub', ben, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', ben::text, true);
    select count(*) into n from public.messages m where m.sender_id = ana and m.body = 'Second';
    if n <> 1 then problems := problems || 'Ben can''t read Ana''s message; '; end if;
    perform public.send_message(ana, 'Reply');
    select count(*) into n from public.messages;
    if n <> 2 then problems := problems || 'Ben''s reply should sit beside Ana''s message; '; end if;
    begin
      update public.messages set body = 'Changed' where sender_id = ana;
      problems := problems || 'Ben could change Ana''s message; ';
    exception when insufficient_privilege then null;
    end;
    begin
      insert into public.messages (sender_id, receiver_id, body) values (ana, ben, 'Fake');
      problems := problems || 'Ben could write as Ana; ';
    exception when insufficient_privilege then null;
    end;
    begin
      delete from public.messages where sender_id = ana;
      problems := problems || 'the app could delete messages directly; ';
    exception when insufficient_privilege then null;
    end;

    -- Cat can't read their messages or send one to either of them.
    perform set_config('request.jwt.claims', json_build_object('sub', cat, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', cat::text, true);
    select count(*) into n from public.messages;
    if n <> 0 then problems := problems || 'Cat can read other people''s messages; '; end if;
    begin
      perform public.send_message(ana, 'Hi');
      problems := problems || 'Cat could message someone who isn''t a friend; ';
    exception when raise_exception then
      if sqlerrm <> 'not_friends' then problems := problems || 'not_friends expected, got ' || sqlerrm || '; '; end if;
    end;

    -- Either friend can end it, which also deletes their messages.
    perform set_config('request.jwt.claims', json_build_object('sub', ben, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', ben::text, true);
    perform public.remove_friendship(request);
    select count(*) into n from public.friendships;
    if n <> 0 then problems := problems || 'removing a friend did not work; '; end if;
    select count(*) into n from public.messages;
    if n <> 0 then problems := problems || 'messages were left after removing a friend; '; end if;
    begin
      perform public.send_message(ana, 'Still there?');
      problems := problems || 'Ben could message someone he removed; ';
    exception when raise_exception then
      if sqlerrm <> 'not_friends' then problems := problems || 'not_friends expected, got ' || sqlerrm || '; '; end if;
    end;

    -- Someone who isn't signed in gets nothing.
    reset role;
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    perform set_config('request.jwt.claim.sub', '', true);
    set local role anon;
    begin
      select count(*) into n from public.profiles;
      problems := problems || 'signed-out visitors can read names; ';
    exception when insufficient_privilege then null;
    end;
    begin
      select count(*) into n from public.friendships;
      problems := problems || 'signed-out visitors can read friendships; ';
    exception when insufficient_privilege then null;
    end;
    begin
      select count(*) into n from public.messages;
      problems := problems || 'signed-out visitors can read messages; ';
    exception when insufficient_privilege then null;
    end;
    begin
      perform public.send_message(ana, 'Hi');
      problems := problems || 'signed-out visitors can send messages; ';
    exception when insufficient_privilege then null;
    end;
    begin
      perform public.send_friend_request('999000000000001');
      problems := problems || 'signed-out visitors can send requests; ';
    exception when insufficient_privilege then null;
    end;
    reset role;

    finished := true;
    raise exception 'undo_everything';
  exception when others then
    -- Leaving through here undoes every change made above.
    if not finished then problems := problems || 'stopped early: ' || sqlerrm || '; '; end if;
  end;

  perform set_config('glance.check',
    case when problems = '' then 'PASSED: all access checks worked' else 'FAILED: ' || problems end, false);
end;
$check$;

select current_setting('glance.check') as result;
