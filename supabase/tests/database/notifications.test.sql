-- Tests for public.notifications: who is told about what, what deletes a notification, who
-- can read them and mark them as seen, and the privileges.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
--
-- Cast: Ana organizes "Cena". Luis (going) and Carla (not going) are attendees. Bea is not
-- a member, and joins halfway.

begin;

create extension if not exists pgtap with schema extensions;

select plan(35);

-- Setup (as postgres) ---------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}'),
  ('33333333-3333-3333-3333-333333333333', 'bea@example.com', '{"display_name": "Bea"}'),
  ('44444444-4444-4444-4444-444444444444', 'carla@example.com', '{"display_name": "Carla"}');

insert into public.events (id, organizer_id, title, invite_code) values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Cena',
    'test-invite-code');

-- The notifications of "Cena" with names, to keep the tests short. It runs as whoever asks
-- (security_invoker), so the policies apply to it too.
create view pg_temp.told with (security_invoker = true) as
select
  case n.user_id
    when '11111111-1111-1111-1111-111111111111' then 'Ana'
    when '22222222-2222-2222-2222-222222222222' then 'Luis'
    when '33333333-3333-3333-3333-333333333333' then 'Bea'
    when '44444444-4444-4444-4444-444444444444' then 'Carla'
  end as who,
  n.kind, n.poll_id, n.actor_id, n.created_at, n.sent_at, n.seen_at
from public.notifications n
where n.event_id = 'eeeeeeee-0000-0000-0000-000000000001';
grant select on pg_temp.told to authenticated;

select is_empty(
  $$ select * from told $$,
  'Creating an event tells nobody: its only member is the organizer'
);

insert into public.event_members (event_id, user_id, rsvp) values
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222', 'going'),
  ('eeeeeeee-0000-0000-0000-000000000001', '44444444-4444-4444-4444-444444444444', 'not_going');

-- The people above joined too. Each part starts without notifications.
delete from public.notifications;

-- Joining ---------------------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "33333333-3333-3333-3333-333333333333", "role": "authenticated"}',
  true
);

select lives_ok(
  $$ select public.join_event('test-invite-code') $$,
  'Bea joins with the link'
);

select lives_ok(
  $$ select public.join_event('test-invite-code') $$,
  'And opens the link again'
);

reset role;

select results_eq(
  $$ select who, kind, poll_id, actor_id, created_at, sent_at, seen_at from told $$,
  $$ values ('Ana', 'member_joined', null::uuid,
       '33333333-3333-3333-3333-333333333333'::uuid, now(), null::timestamptz,
       null::timestamptz) $$,
  'Only the organizer is told, once, and it is waiting to be sent'
);

set local role authenticated;

select lives_ok(
  $$ update public.event_members set rsvp = 'maybe'
     where user_id = '33333333-3333-3333-3333-333333333333' $$,
  'Bea answers'
);

reset role;

select is(
  (select count(*)::int from told), 1,
  'An answer tells nobody'
);

-- Opening a poll --------------------------------------------------------------------------

delete from public.notifications;
set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select lives_ok(
  $$ select public.create_poll('eeeeeeee-0000-0000-0000-000000000001', 'place',
       now() + interval '1 day', '[{"place_name": "Bar"}, {"place_name": "Parque"}]') $$,
  'Ana opens a poll'
);

select is_empty(
  $$ select * from told $$,
  'She is not told about her own poll'
);

reset role;

select results_eq(
  $$ select who, kind from told order by who $$,
  $$ values ('Bea', 'poll_opened'), ('Carla', 'poll_opened'), ('Luis', 'poll_opened') $$,
  'The other members are, also the one who is not going'
);

select is(
  (select count(*)::int from told t join public.polls p on p.id = t.poll_id
   where p.kind = 'place'),
  3,
  'The notifications point to the poll'
);

-- The organizer closes it by hand, without votes ------------------------------------------

delete from public.notifications;
set local role authenticated;

select lives_ok(
  $$ select public.close_poll_now(id) from public.polls
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  'Ana closes the poll, which has no votes'
);

reset role;

select is_empty(
  $$ select * from told $$,
  'Nobody is told: there is no result, and the organizer already knows'
);

-- The job closes polls: nobody is signed in -----------------------------------------------

select set_config('request.jwt.claims', '', true);

insert into public.polls (id, event_id, kind, closes_at) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'eeeeeeee-0000-0000-0000-000000000001', 'place',
    now() - interval '1 minute'),
  ('aaaaaaaa-0000-0000-0000-000000000002', 'eeeeeeee-0000-0000-0000-000000000001', 'date',
    now() - interval '1 minute');
insert into public.poll_options (id, poll_id, kind, position, place_name, starts_at, ends_at)
values
  ('bbbbbbbb-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'place', 1,
    'Bar', null, null),
  ('bbbbbbbb-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000002', 'date', 1,
    null, '2027-02-01 19:00:00+00', '2027-02-01 21:00:00+00');
insert into public.poll_votes (option_id, user_id) values
  ('bbbbbbbb-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222');
delete from public.notifications;

select lives_ok(
  $$ select private.close_expired_polls() $$,
  'The job closes a poll with votes and another without them'
);

select results_eq(
  $$ select who, kind from told
     where poll_id = 'aaaaaaaa-0000-0000-0000-000000000001' order by who $$,
  $$ values ('Ana', 'poll_closed'), ('Bea', 'poll_closed'), ('Carla', 'poll_closed'),
       ('Luis', 'poll_closed') $$,
  'Every member is told about the result, the organizer too'
);

select results_eq(
  $$ select who, kind from told
     where poll_id = 'aaaaaaaa-0000-0000-0000-000000000002' $$,
  $$ values ('Ana', 'poll_closed') $$,
  'Only the organizer is told that nobody voted'
);

-- A closed poll that changes again is not news.
update public.polls set closed_at = now() + interval '1 second'
where id = 'aaaaaaaa-0000-0000-0000-000000000001';

select is(
  (select count(*)::int from told), 5,
  'A poll is announced as closed only once'
);

-- The organizer closes a poll with votes by hand ------------------------------------------

-- "Cena" already has a place from the poll above, so this one is inserted as postgres.
insert into public.polls (id, event_id, kind, closes_at) values
  ('aaaaaaaa-0000-0000-0000-000000000003', 'eeeeeeee-0000-0000-0000-000000000001', 'place',
    now() + interval '1 day');
insert into public.poll_options (id, poll_id, kind, position, place_name) values
  ('bbbbbbbb-0000-0000-0000-000000000003', 'aaaaaaaa-0000-0000-0000-000000000003', 'place', 1,
    'Parque');
insert into public.poll_votes (option_id, user_id) values
  ('bbbbbbbb-0000-0000-0000-000000000003', '22222222-2222-2222-2222-222222222222');
delete from public.notifications;

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select lives_ok(
  $$ select public.close_poll_now('aaaaaaaa-0000-0000-0000-000000000003') $$,
  'Ana closes a poll with votes'
);

reset role;

select results_eq(
  $$ select who, kind from told order by who $$,
  $$ values ('Bea', 'poll_closed'), ('Carla', 'poll_closed'), ('Luis', 'poll_closed') $$,
  'The others are told about the result, but not Ana, who closed it'
);

-- Reading and marking as seen, as Luis ----------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select results_eq(
  $$ select distinct who from told $$,
  $$ values ('Luis') $$,
  'Luis only sees his own notifications'
);

-- Without a WHERE clause, only the update policy decides which rows change.
select lives_ok(
  $$ update public.notifications set seen_at = now() $$,
  'Luis can mark his notifications as seen'
);

reset role;

select results_eq(
  $$ select who from told where seen_at is not null $$,
  $$ values ('Luis') $$,
  'Only his: the ones of the others are still unseen'
);

set local role authenticated;

-- 42501 is insufficient_privilege.
select throws_ok(
  $$ update public.notifications set sent_at = now() $$,
  '42501', null,
  'Nobody can mark a notification as sent'
);

select throws_ok(
  $$ insert into public.notifications (user_id, event_id, kind, actor_id)
     values ('11111111-1111-1111-1111-111111111111',
       'eeeeeeee-0000-0000-0000-000000000001', 'member_joined',
       '22222222-2222-2222-2222-222222222222') $$,
  '42501', null,
  'Nor make one up for someone else'
);

select throws_ok(
  $$ delete from public.notifications $$,
  '42501', null,
  'Nor delete them'
);

-- What deletes a notification -------------------------------------------------------------

select lives_ok(
  $$ delete from public.event_members
     where user_id = '22222222-2222-2222-2222-222222222222' $$,
  'Luis leaves the event'
);

reset role;

select results_eq(
  $$ select who from told order by who $$,
  $$ values ('Bea'), ('Carla') $$,
  'His notifications go with him, and the others stay'
);

delete from public.polls where id = 'aaaaaaaa-0000-0000-0000-000000000003';

select is_empty(
  $$ select * from told $$,
  'Deleting a poll deletes its notifications'
);

insert into public.event_members (event_id, user_id) values
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222');
delete from auth.users where id = '22222222-2222-2222-2222-222222222222';

select is_empty(
  $$ select * from told $$,
  'Someone who joined and is gone is not announced, here by deleting their account'
);

-- The outbox promise: the notification is saved with the change or not at all.
savepoint before_the_poll;
insert into public.polls (event_id, kind, closes_at) values
  ('eeeeeeee-0000-0000-0000-000000000001', 'date', now() + interval '1 day');
rollback to savepoint before_the_poll;

select is_empty(
  $$ select * from told $$,
  'A change that is undone leaves no notification'
);

insert into public.polls (event_id, kind, closes_at) values
  ('eeeeeeee-0000-0000-0000-000000000001', 'date', now() + interval '1 day');
delete from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001';

select is_empty(
  $$ select * from told $$,
  'Deleting an event deletes its notifications'
);

-- Privileges ------------------------------------------------------------------------------

select table_privs_are(
  'public', 'notifications', 'authenticated', array['SELECT'],
  'Signed-in users can only read the table'
);

select results_eq(
  $$ select column_name::text collate "default" from information_schema.column_privileges
     where table_schema = 'public' and table_name = 'notifications'
       and grantee = 'authenticated' and privilege_type = 'UPDATE' $$,
  $$ values ('seen_at') $$,
  'And update seen_at'
);

select table_privs_are(
  'public', 'notifications', 'anon', array[]::text[],
  'anon has no privileges on the table'
);

select is(
  (select relrowsecurity from pg_class where oid = 'public.notifications'::regclass), true,
  'Row-Level Security is enabled'
);

select is_empty(
  $$ select p.proname from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and p.proname in ('notify_poll_opened', 'notify_poll_closed', 'notify_member_joined')
       and (has_function_privilege('authenticated', p.oid, 'execute')
         or has_function_privilege('anon', p.oid, 'execute')) $$,
  'Nobody can call the trigger functions directly'
);

select * from finish();

rollback;
