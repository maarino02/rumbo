-- Tests for what each member has read of a chat: the grouped notifications, the unread
-- counts, muting, and who can see and change what.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
-- now() does not move inside a transaction: older messages are created with their time.
--
-- Cast: Ana organizes "Cena". Luis and Carla joined it a day ago; Eva joins later. Bea is
-- not a member.

begin;

create extension if not exists pgtap with schema extensions;

select plan(31);

-- Setup (as postgres) ---------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}'),
  ('33333333-3333-3333-3333-333333333333', 'bea@example.com', '{"display_name": "Bea"}'),
  ('44444444-4444-4444-4444-444444444444', 'carla@example.com', '{"display_name": "Carla"}'),
  ('55555555-5555-5555-5555-555555555555', 'eva@example.com', '{"display_name": "Eva"}');

insert into public.events (id, organizer_id, title, starts_at, ends_at) values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Cena',
    now() + interval '1 day', now() + interval '1 day 2 hours');

insert into public.event_members (event_id, user_id, rsvp, joined_at) values
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222', 'going',
    now() - interval '1 day'),
  ('eeeeeeee-0000-0000-0000-000000000001', '44444444-4444-4444-4444-444444444444', 'going',
    now() - interval '1 day');

-- The chat notifications of the event, by recipient.
create view pg_temp.chat as
select p.display_name as who, n.seen_at is not null as seen
from public.notifications n
join public.profiles p on p.id = n.user_id
where n.event_id = 'eeeeeeee-0000-0000-0000-000000000001'
  and n.kind = 'chat_message';

-- The newest message of the event. A function and not a view: the views of postgres are
-- not visible to authenticated.
create function pg_temp.newest() returns bigint language sql as $$
  select max(id) from public.messages
  where event_id = 'eeeeeeee-0000-0000-0000-000000000001';
$$;

-- Signs in, until the next "reset role".
create function pg_temp.sign_in(uid text) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  select set_config('role', 'authenticated', true);
$$;
create function pg_temp.ana() returns void language sql as
  $$ select pg_temp.sign_in('11111111-1111-1111-1111-111111111111') $$;
create function pg_temp.luis() returns void language sql as
  $$ select pg_temp.sign_in('22222222-2222-2222-2222-222222222222') $$;
create function pg_temp.bea() returns void language sql as
  $$ select pg_temp.sign_in('33333333-3333-3333-3333-333333333333') $$;
create function pg_temp.carla() returns void language sql as
  $$ select pg_temp.sign_in('44444444-4444-4444-4444-444444444444') $$;
create function pg_temp.eva() returns void language sql as
  $$ select pg_temp.sign_in('55555555-5555-5555-5555-555555555555') $$;

-- Writes a message as whoever is signed in.
create function pg_temp.say(body text) returns void language sql as $$
  insert into public.messages (event_id, body)
  values ('eeeeeeee-0000-0000-0000-000000000001', body);
$$;

-- One notification until the chat is opened ------------------------------------------------

select pg_temp.luis();
select pg_temp.say('Hola');
reset role;
select results_eq(
  $$ select who, seen from chat order by who $$,
  $$ values ('Ana', false), ('Carla', false) $$,
  'A message tells the other members, not its author'
);

select pg_temp.luis();
select pg_temp.say('Mensaje ' || i) from generate_series(1, 9) i;
reset role;
select results_eq(
  $$ select who, seen from chat order by who $$,
  $$ values ('Ana', false), ('Carla', false) $$,
  'Ten messages are a single notification for each member'
);

update public.notifications set sent_at = now() where kind = 'chat_message';
select pg_temp.luis();
select pg_temp.say('¿Hay alguien?');
reset role;
select results_eq(
  $$ select who, seen from chat order by who $$,
  $$ values ('Ana', false), ('Carla', false) $$,
  'A notification already sent is not repeated until the chat is opened'
);

select pg_temp.carla();
select results_eq(
  $$ select unread, muted from chat_unread_counts() $$,
  $$ values (11, false) $$,
  'Counts the unread messages of each event'
);

select lives_ok(
  $$ select mark_chat_read('eeeeeeee-0000-0000-0000-000000000001', pg_temp.newest()) $$,
  'A member marks the chat as read'
);

select results_eq(
  $$ select unread from chat_unread_counts() $$,
  array[0],
  'Nothing is unread after reading it'
);
reset role;

select results_eq(
  $$ select who, seen from chat order by who, seen $$,
  $$ values ('Ana', false), ('Carla', true) $$,
  'Opening the chat marks its notification as seen'
);

select pg_temp.luis();
select pg_temp.say('Una más');
reset role;
select results_eq(
  $$ select who, seen from chat order by who, seen $$,
  $$ values ('Ana', false), ('Carla', false), ('Carla', true) $$,
  'After opening the chat, the next message tells again'
);

-- Unread counts ----------------------------------------------------------------------------

select pg_temp.carla();
select pg_temp.say('Voy');
reset role;

select pg_temp.luis();
select results_eq(
  $$ select unread from chat_unread_counts() $$,
  array[1],
  'Only the messages of others are unread'
);
reset role;

select pg_temp.carla();
select results_eq(
  $$ select unread from chat_unread_counts() $$,
  array[1],
  'One''s own message is not unread, not even after the last read'
);

select mark_chat_read('eeeeeeee-0000-0000-0000-000000000001', pg_temp.newest());
select mark_chat_read('eeeeeeee-0000-0000-0000-000000000001', 1);
reset role;
select is(
  (select last_read_id from public.chat_reads
   where user_id = '44444444-4444-4444-4444-444444444444'),
  pg_temp.newest(),
  'What has been read never goes backwards'
);

select pg_temp.carla();
select mark_chat_read('eeeeeeee-0000-0000-0000-000000000001', 9223372036854775807);
reset role;
select is(
  (select last_read_id from public.chat_reads
   where user_id = '44444444-4444-4444-4444-444444444444'),
  pg_temp.newest(),
  'What has been read never goes past the newest message'
);

-- Everything so far was written before Eva joins.
update public.messages set created_at = created_at - interval '1 hour';
insert into public.event_members (event_id, user_id, rsvp) values
  ('eeeeeeee-0000-0000-0000-000000000001', '55555555-5555-5555-5555-555555555555', 'going');

select pg_temp.eva();
select results_eq(
  $$ select unread from chat_unread_counts() $$,
  array[0],
  'Whoever joins late has nothing unread from before'
);
reset role;

select pg_temp.luis();
select pg_temp.say('Bienvenida, Eva');
reset role;
select pg_temp.eva();
select results_eq(
  $$ select unread from chat_unread_counts() $$,
  array[1],
  'Whoever joins late counts what is written after'
);
reset role;

-- Two minutes ago, so that the limit of messages per minute does not count them.
insert into public.messages (event_id, user_id, body, created_at)
select 'eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111',
  'Spam ' || i, now() - interval '2 minutes'
from generate_series(1, 150) i;

select pg_temp.carla();
select results_eq(
  $$ select unread from chat_unread_counts() $$,
  array[100],
  'It stops counting at 100'
);

-- Muting -----------------------------------------------------------------------------------

select lives_ok(
  $$ select set_chat_muted('eeeeeeee-0000-0000-0000-000000000001', true) $$,
  'A member mutes the chat'
);

select results_eq(
  $$ select unread, muted from chat_unread_counts() $$,
  $$ values (100, true) $$,
  'Muting keeps what has been read'
);

select mark_chat_read('eeeeeeee-0000-0000-0000-000000000001', pg_temp.newest());
reset role;

select pg_temp.luis();
select pg_temp.say('¿Quién lleva el vino?');
reset role;
select is_empty(
  $$ select 1 from chat where who = 'Carla' and not seen $$,
  'Whoever muted the chat is not told about it'
);

select pg_temp.ana();
update public.events set place_name = 'Bar Pepe'
where id = 'eeeeeeee-0000-0000-0000-000000000001';
reset role;
select is(
  (select count(*)::integer from public.notifications
   where user_id = '44444444-4444-4444-4444-444444444444' and kind = 'event_changed'),
  1,
  'Whoever muted the chat is still told about the event'
);

select pg_temp.carla();
select set_chat_muted('eeeeeeee-0000-0000-0000-000000000001', false);
reset role;
select pg_temp.luis();
select pg_temp.say('Yo llevo el vino');
reset role;
select results_eq(
  $$ select count(*)::integer from chat where who = 'Carla' and not seen $$,
  array[1],
  'Unmuting the chat tells again'
);

-- Who can see and change what --------------------------------------------------------------

select pg_temp.bea();

-- 42501 is insufficient_privilege: a policy rejects the row, or a column is not granted.
select throws_ok(
  $$ select mark_chat_read('eeeeeeee-0000-0000-0000-000000000001', 1) $$,
  '42501',
  null,
  'Whoever is not a member cannot mark the chat as read'
);

select throws_ok(
  $$ select set_chat_muted('eeeeeeee-0000-0000-0000-000000000001', true) $$,
  '42501',
  null,
  'Whoever is not a member cannot mute the chat'
);

select is_empty(
  $$ select * from chat_unread_counts() $$,
  'Whoever is not a member counts nothing'
);
reset role;

create temp table carla_before as
select last_read_id, muted from public.chat_reads
where user_id = '44444444-4444-4444-4444-444444444444';

select pg_temp.luis();
select mark_chat_read('eeeeeeee-0000-0000-0000-000000000001', 1);

select is_empty(
  $$ select 1 from public.chat_reads
     where user_id <> '22222222-2222-2222-2222-222222222222' $$,
  'A member only sees what they have read'
);

update public.chat_reads set last_read_id = 0, muted = true;
reset role;
select results_eq(
  $$ select last_read_id, muted from public.chat_reads
     where user_id = '44444444-4444-4444-4444-444444444444' $$,
  $$ select * from carla_before $$,
  'A member cannot change what others have read'
);

select pg_temp.luis();
select throws_ok(
  $$ insert into public.chat_reads (event_id, user_id)
     values ('eeeeeeee-0000-0000-0000-000000000001', '33333333-3333-3333-3333-333333333333') $$,
  '42501',
  null,
  'Nobody can write a row for someone else'
);
reset role;

delete from public.event_members
where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
  and user_id = '44444444-4444-4444-4444-444444444444';
select is_empty(
  $$ select 1 from public.chat_reads
     where user_id = '44444444-4444-4444-4444-444444444444' $$,
  'Leaving the event deletes what was read'
);

-- Structure --------------------------------------------------------------------------------

select is(
  (select relrowsecurity from pg_class where oid = 'public.chat_reads'::regclass), true,
  'Row-Level Security is enabled'
);

select is_empty(
  $$ select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and tablename = 'chat_reads' $$,
  'What each member has read is not published in real time'
);

select is(
  has_function_privilege('authenticated', 'public.notify_chat_message()', 'execute'),
  false,
  'Nobody can call the trigger function directly'
);

select is_empty(
  $$ select p.proname from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and p.proname in ('mark_chat_read', 'set_chat_muted', 'chat_unread_counts')
       and has_function_privilege('anon', p.oid, 'execute') $$,
  'Signed-out users cannot call the functions'
);

select * from finish();

rollback;
