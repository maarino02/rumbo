-- Tests for repeating an event: who can, who is told, how they join, and what happens to
-- the notification when the new event is cancelled or deleted.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
--
-- Cast: Ana organized "Cena", last week, with Luis (going) and Carla (not going). Bea is not
-- a member.

begin;

create extension if not exists pgtap with schema extensions;

select plan(20);

-- Setup (as postgres) ---------------------------------------------------------------------

-- Whatever was waiting in this database would also be taken.
delete from public.notifications;

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}'),
  ('33333333-3333-3333-3333-333333333333', 'bea@example.com', '{"display_name": "Bea"}'),
  ('44444444-4444-4444-4444-444444444444', 'carla@example.com', '{"display_name": "Carla"}');

insert into public.events (id, organizer_id, title, starts_at, ends_at) values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Cena',
    now() - interval '7 days', now() - interval '7 days' + interval '2 hours');

insert into public.event_members (event_id, user_id, rsvp) values
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222', 'going'),
  ('eeeeeeee-0000-0000-0000-000000000001', '44444444-4444-4444-4444-444444444444', 'not_going');

-- Joining tells Ana: only the repetitions matter here.
delete from public.notifications;

create view pg_temp.told as
select p.display_name as who, n.event_id, n.repeat_id
from public.notifications n
join public.profiles p on p.id = n.user_id
where n.kind = 'event_repeated';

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

-- Repeats "Cena" as whoever is signed in, with a known id.
create function pg_temp.repeat(new_id text) returns void language sql as $$
  insert into public.events (id, title, starts_at, ends_at, repeated_from) values
    (new_id::uuid, 'Cena', now() + interval '7 days', now() + interval '7 days 2 hours',
      'eeeeeeee-0000-0000-0000-000000000001');
$$;

-- Repeating --------------------------------------------------------------------------------

-- The tests choose the ids of the new events. authenticated cannot send them, so it may
-- only inside this transaction, which is rolled back.
grant insert (id) on table public.events to authenticated;
select pg_temp.ana();

select lives_ok(
  $$ select pg_temp.repeat('eeeeeeee-0000-0000-0000-000000000002') $$,
  'The organizer repeats an event that is over'
);
reset role;

select results_eq(
  $$ select who, event_id, repeat_id from told order by who $$,
  $$ values
       ('Carla', 'eeeeeeee-0000-0000-0000-000000000001'::uuid,
         'eeeeeeee-0000-0000-0000-000000000002'::uuid),
       ('Luis', 'eeeeeeee-0000-0000-0000-000000000001'::uuid,
         'eeeeeeee-0000-0000-0000-000000000002'::uuid) $$,
  'Every member of the old event is told, also who was not going, but not the organizer'
);

select is_empty(
  $$ select 1 from public.event_members
     where event_id = 'eeeeeeee-0000-0000-0000-000000000002'
       and user_id <> '11111111-1111-1111-1111-111111111111' $$,
  'Nobody joins the new event without wanting to'
);

select pg_temp.ana();
insert into public.events (title) values ('Bolos');
reset role;
select is(
  (select count(*)::integer from told), 2,
  'A new event that repeats nothing tells nobody'
);

-- 42501 is insufficient_privilege: a policy rejects the row, or a column is not granted.
select pg_temp.luis();
select throws_ok(
  $$ select pg_temp.repeat('eeeeeeee-0000-0000-0000-000000000003') $$,
  '42501',
  null,
  'A member who does not organize it cannot repeat it'
);
reset role;

select pg_temp.bea();
select throws_ok(
  $$ select pg_temp.repeat('eeeeeeee-0000-0000-0000-000000000003') $$,
  '42501',
  null,
  'Nor can someone who is not a member'
);
reset role;

select pg_temp.ana();
select throws_ok(
  $$ update public.events set repeated_from = null
     where id = 'eeeeeeee-0000-0000-0000-000000000002' $$,
  '42501',
  null,
  'What an event repeats cannot be changed'
);
reset role;

-- Joining ----------------------------------------------------------------------------------

-- Read as postgres: Luis cannot see the new event yet.
select set_config('test.new_code', invite_code, true)
from public.events where id = 'eeeeeeee-0000-0000-0000-000000000002';

select pg_temp.luis();
select is(
  event_repeat_code('eeeeeeee-0000-0000-0000-000000000002'),
  current_setting('test.new_code'),
  'A member of the old event gets the invitation of the new one'
);

select is_empty(
  $$ select 1 from public.events where id = 'eeeeeeee-0000-0000-0000-000000000002' $$,
  'But cannot see the new event until joining'
);

select lives_ok(
  $$ select join_event(event_repeat_code('eeeeeeee-0000-0000-0000-000000000002')) $$,
  'And joins it with the usual invitation'
);

select isnt_empty(
  $$ select 1 from public.events where id = 'eeeeeeee-0000-0000-0000-000000000002' $$,
  'Then sees it'
);
reset role;

select pg_temp.bea();
select is(
  event_repeat_code('eeeeeeee-0000-0000-0000-000000000002'), null,
  'Someone who was not in the old event gets nothing'
);
reset role;

select pg_temp.ana();
select is(
  event_repeat_code('eeeeeeee-0000-0000-0000-000000000001'), null,
  'An event that repeats nothing has no such code'
);
reset role;

-- Sending ----------------------------------------------------------------------------------

update public.events set title = 'Cena de enero'
where id = 'eeeeeeee-0000-0000-0000-000000000002';

-- A second repetition, cancelled before it is told.
select pg_temp.ana();
select pg_temp.repeat('eeeeeeee-0000-0000-0000-000000000004');
select cancel_event('eeeeeeee-0000-0000-0000-000000000004');
reset role;

select pg_temp.luis();
select is(
  event_repeat_code('eeeeeeee-0000-0000-0000-000000000004'), null,
  'A cancelled repetition gives no invitation'
);
reset role;

set local role service_role;
select results_eq(
  $$ select event_title, repeat_id from public.claim_notifications()
     where kind = 'event_repeated' order by event_title $$,
  $$ values ('Cena de enero', 'eeeeeeee-0000-0000-0000-000000000002'::uuid),
       ('Cena de enero', 'eeeeeeee-0000-0000-0000-000000000002'::uuid) $$,
  'The function gets the new event, with its title, and nothing about a cancelled one'
);
reset role;

-- Deleting ---------------------------------------------------------------------------------

delete from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001';
select results_eq(
  $$ select repeated_from from public.events
     where id = 'eeeeeeee-0000-0000-0000-000000000002' $$,
  $$ values (null::uuid) $$,
  'Deleting the old event leaves the new one'
);

-- The notifications went with the memberships of the old event: these are new ones.
insert into public.notifications (user_id, event_id, kind, repeat_id) values
  ('22222222-2222-2222-2222-222222222222', 'eeeeeeee-0000-0000-0000-000000000002',
    'event_repeated', 'eeeeeeee-0000-0000-0000-000000000004');
delete from public.events where id = 'eeeeeeee-0000-0000-0000-000000000004';
select is_empty(
  $$ select 1 from public.notifications
     where repeat_id = 'eeeeeeee-0000-0000-0000-000000000004' $$,
  'Deleting the new event deletes its notifications'
);

-- 23514 is check_violation.
select throws_ok(
  $$ insert into public.notifications (user_id, event_id, kind) values
       ('22222222-2222-2222-2222-222222222222', 'eeeeeeee-0000-0000-0000-000000000002',
         'event_repeated') $$,
  '23514',
  null,
  'A repetition always says which event is new'
);

-- Structure --------------------------------------------------------------------------------

select is(
  has_function_privilege('authenticated', 'public.notify_event_repeated()', 'execute'),
  false,
  'Nobody can call the trigger function directly'
);

select is(
  has_function_privilege('anon', 'public.event_repeat_code(uuid)', 'execute'),
  false,
  'Signed-out users cannot ask for an invitation'
);

select * from finish();

rollback;
