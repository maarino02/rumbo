-- Tests for public.polls and public.poll_options: constraints, one open poll of each
-- kind, Row-Level Security and privileges. The votes are in poll_votes.test.sql.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
--
-- Cast: Ana organizes "Cena", with no date and no place yet, where Luis is an attendee.
-- Bea organizes "Cine" and is not a member of "Cena". Ana also organizes a few events
-- that only serve one test each.
--
-- now() does not move inside a transaction, and the policies do not let anyone create a
-- poll that has already expired. So the expired poll (closes_at in the past, closed_at
-- still NULL: the minute before the job closes it) is created as postgres.

begin;

create extension if not exists pgtap with schema extensions;

select plan(47);

-- Setup (as postgres) ---------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}'),
  ('33333333-3333-3333-3333-333333333333', 'bea@example.com', '{"display_name": "Bea"}');

insert into public.events
  (id, organizer_id, title, starts_at, ends_at, place_name, place_lat, place_lng)
values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Cena',
    null, null, null, null, null),
  ('eeeeeeee-0000-0000-0000-000000000002', '33333333-3333-3333-3333-333333333333', 'Cine',
    null, null, null, null, null),
  ('eeeeeeee-0000-0000-0000-000000000003', '11111111-1111-1111-1111-111111111111', 'Con fecha',
    '2027-01-15 19:00:00+00', '2027-01-15 21:00:00+00', null, null, null),
  ('eeeeeeee-0000-0000-0000-000000000004', '11111111-1111-1111-1111-111111111111', 'Con sitio',
    null, null, 'Casa de Ana', null, null),
  ('eeeeeeee-0000-0000-0000-000000000005', '11111111-1111-1111-1111-111111111111', 'Con punto',
    null, null, null, 40.4155, -3.7074),
  ('eeeeeeee-0000-0000-0000-000000000006', '11111111-1111-1111-1111-111111111111', 'Vencida',
    null, null, null, null, null),
  ('eeeeeeee-0000-0000-0000-000000000007', '11111111-1111-1111-1111-111111111111', 'Repetida',
    null, null, null, null, null);

insert into public.event_members (event_id, user_id) values
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222'),
  ('eeeeeeee-0000-0000-0000-000000000007', '22222222-2222-2222-2222-222222222222');

insert into public.polls (id, event_id, kind, closes_at, closed_at) values
  -- Open date poll of "Cena".
  ('aaaaaaaa-0000-0000-0000-000000000001', 'eeeeeeee-0000-0000-0000-000000000001', 'date',
    now() + interval '2 days', null),
  -- Closed date poll of "Cena".
  ('aaaaaaaa-0000-0000-0000-000000000002', 'eeeeeeee-0000-0000-0000-000000000001', 'date',
    now() - interval '1 day', now() - interval '1 day'),
  -- Expired poll of "Vencida", not closed yet by the job.
  ('aaaaaaaa-0000-0000-0000-000000000003', 'eeeeeeee-0000-0000-0000-000000000006', 'date',
    now() - interval '1 minute', null),
  -- Closed date poll of "Repetida".
  ('aaaaaaaa-0000-0000-0000-000000000004', 'eeeeeeee-0000-0000-0000-000000000007', 'date',
    now() - interval '1 day', now() - interval '1 day');

insert into public.poll_options (id, poll_id, kind, position, starts_at, ends_at) values
  ('bbbbbbbb-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'date', 1,
    '2027-02-01 19:00:00+00', '2027-02-01 21:00:00+00'),
  ('bbbbbbbb-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000001', 'date', 2,
    '2027-02-02 19:00:00+00', '2027-02-02 21:00:00+00'),
  ('bbbbbbbb-0000-0000-0000-000000000003', 'aaaaaaaa-0000-0000-0000-000000000002', 'date', 1,
    '2027-01-20 19:00:00+00', '2027-01-20 21:00:00+00');

insert into public.poll_votes (option_id, user_id) values
  ('bbbbbbbb-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222');

-- Structure and privileges ----------------------------------------------------------------

select is(
  (select relrowsecurity from pg_class where oid = 'public.polls'::regclass),
  true,
  'Row-Level Security is enabled on polls'
);

select is(
  (select relrowsecurity from pg_class where oid = 'public.poll_options'::regclass),
  true,
  'Row-Level Security is enabled on poll_options'
);

select is(
  (select relrowsecurity from pg_class where oid = 'public.poll_votes'::regclass),
  true,
  'Row-Level Security is enabled on poll_votes'
);

select is(
  has_function_privilege('anon', 'private.can_vote(uuid)', 'execute'),
  false,
  'anon cannot execute can_vote()'
);

select is(
  has_function_privilege('authenticated', 'public.delete_votes_of_former_member()', 'execute'),
  false,
  'authenticated cannot execute delete_votes_of_former_member()'
);

select is(
  has_table_privilege('authenticated', 'public.polls', 'update'),
  false,
  'authenticated cannot update polls'
);

select is(
  has_table_privilege('authenticated', 'public.poll_options', 'update')
    or has_table_privilege('authenticated', 'public.poll_options', 'delete'),
  false,
  'authenticated cannot update or delete single options'
);

select is(
  has_table_privilege('authenticated', 'public.poll_votes', 'update'),
  false,
  'authenticated cannot update votes'
);

select is(
  has_column_privilege('authenticated', 'public.polls', 'closed_at', 'insert')
    or has_column_privilege('authenticated', 'public.polls', 'winning_option_id', 'insert'),
  false,
  'authenticated cannot write closed_at or winning_option_id'
);

-- Constraints (as postgres, which bypasses Row-Level Security) ----------------------------

-- 23514 is check_violation.
select throws_ok(
  $$ insert into public.poll_options (poll_id, kind, position, starts_at)
     values ('aaaaaaaa-0000-0000-0000-000000000001', 'date', 3, '2027-02-03 19:00:00+00') $$,
  '23514', null,
  'A date option needs an end'
);

select throws_ok(
  $$ insert into public.poll_options (poll_id, kind, position, starts_at, ends_at, place_name)
     values ('aaaaaaaa-0000-0000-0000-000000000001', 'date', 3,
       '2027-02-03 19:00:00+00', '2027-02-03 21:00:00+00', 'Casa') $$,
  '23514', null,
  'A date option cannot have a place'
);

select throws_ok(
  $$ insert into public.poll_options (poll_id, kind, position, starts_at, ends_at)
     values ('aaaaaaaa-0000-0000-0000-000000000001', 'date', 3,
       '2027-02-03 21:00:00+00', '2027-02-03 19:00:00+00') $$,
  '23514', null,
  'A date option cannot end before it starts'
);

-- 23503 is foreign_key_violation: there is no place poll with this id.
select throws_ok(
  $$ insert into public.poll_options (poll_id, kind, position, place_name)
     values ('aaaaaaaa-0000-0000-0000-000000000001', 'place', 3, 'Casa') $$,
  '23503', null,
  'A place option cannot go into a date poll'
);

select throws_ok(
  $$ insert into public.poll_options (poll_id, kind, position)
     values ('aaaaaaaa-0000-0000-0000-000000000001', 'date', 3) $$,
  '23514', null,
  'A date option needs its dates'
);

select throws_ok(
  $$ insert into public.poll_options (poll_id, kind, position, starts_at, ends_at)
     values ('aaaaaaaa-0000-0000-0000-000000000001', 'date', 0,
       '2027-02-03 19:00:00+00', '2027-02-03 21:00:00+00') $$,
  '23514', null,
  'Positions start at 1'
);

select throws_ok(
  $$ insert into public.poll_options (poll_id, kind, position, starts_at, ends_at)
     values ('aaaaaaaa-0000-0000-0000-000000000001', 'date', 11,
       '2027-02-03 19:00:00+00', '2027-02-03 21:00:00+00') $$,
  '23514', null,
  'A poll has at most 10 options'
);

-- 23505 is unique_violation.
select throws_ok(
  $$ insert into public.poll_options (poll_id, kind, position, starts_at, ends_at)
     values ('aaaaaaaa-0000-0000-0000-000000000001', 'date', 2,
       '2027-02-03 19:00:00+00', '2027-02-03 21:00:00+00') $$,
  '23505', null,
  'Two options of a poll cannot share a position'
);

select throws_ok(
  $$ update public.polls set winning_option_id = 'bbbbbbbb-0000-0000-0000-000000000001'
     where id = 'aaaaaaaa-0000-0000-0000-000000000001' $$,
  '23514', null,
  'An open poll has no winner'
);

select throws_ok(
  $$ update public.polls set winning_option_id = 'bbbbbbbb-0000-0000-0000-000000000001'
     where id = 'aaaaaaaa-0000-0000-0000-000000000002' $$,
  '23503', null,
  'The winner of a poll must be one of its own options'
);

select lives_ok(
  $$ update public.polls set winning_option_id = 'bbbbbbbb-0000-0000-0000-000000000003'
     where id = 'aaaaaaaa-0000-0000-0000-000000000002' $$,
  'A closed poll can have one of its options as the winner'
);

select throws_ok(
  $$ insert into public.polls (event_id, kind, closes_at)
     values ('eeeeeeee-0000-0000-0000-000000000001', 'date', now() + interval '1 day') $$,
  '23505', null,
  'An event cannot have two open polls of the same kind'
);

-- As Ana, organizer of "Cena" -------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

-- "Repetida" only has a closed date poll.
select lives_ok(
  $$ insert into public.polls (event_id, kind, closes_at)
     values ('eeeeeeee-0000-0000-0000-000000000007', 'date', now() + interval '1 day') $$,
  'A closed poll does not stop a new one of the same kind'
);

-- What the app does to get the id of the new poll: insert ... returning.
select isnt_empty(
  $$ insert into public.polls (event_id, kind, closes_at)
     values ('eeeeeeee-0000-0000-0000-000000000001', 'place', now() + interval '1 day')
     returning id $$,
  'Ana can open a place poll while a date poll is open'
);

select isnt_empty(
  $$ insert into public.poll_options (poll_id, kind, position, place_name, place_lat, place_lng)
     values (
       (select id from public.polls
        where event_id = 'eeeeeeee-0000-0000-0000-000000000001' and kind = 'place'),
       'place', 1,
       'Plaza Mayor', 40.4155, -3.7074)
     returning id $$,
  'Ana can add a place option to her open poll'
);

select throws_ok(
  $$ insert into public.poll_options (poll_id, kind, position)
     values (
       (select id from public.polls
        where event_id = 'eeeeeeee-0000-0000-0000-000000000001' and kind = 'place'),
       'place', 2) $$,
  '23514', null,
  'A place option needs a name or a point'
);

select throws_ok(
  $$ insert into public.poll_options (poll_id, kind, position, place_lat)
     values (
       (select id from public.polls
        where event_id = 'eeeeeeee-0000-0000-0000-000000000001' and kind = 'place'),
       'place', 2, 40.4) $$,
  '23514', null,
  'A place option needs both coordinates'
);

select throws_ok(
  $$ insert into public.poll_options (poll_id, kind, position, place_name)
     values (
       (select id from public.polls
        where event_id = 'eeeeeeee-0000-0000-0000-000000000001' and kind = 'place'),
       'place', 2, repeat('a', 201)) $$,
  '23514', null,
  'A place name longer than 200 characters is rejected'
);

-- 42501 is insufficient_privilege: a policy or a missing grant.
select throws_ok(
  $$ insert into public.polls (event_id, kind, closes_at)
     values ('eeeeeeee-0000-0000-0000-000000000006', 'place', now() - interval '1 second') $$,
  '42501', null,
  'A poll cannot close in the past'
);

select throws_ok(
  $$ insert into public.polls (event_id, kind, closes_at)
     values ('eeeeeeee-0000-0000-0000-000000000003', 'date', now() + interval '1 day') $$,
  '42501', null,
  'An event that has a date cannot open a date poll'
);

select throws_ok(
  $$ insert into public.polls (event_id, kind, closes_at)
     values ('eeeeeeee-0000-0000-0000-000000000004', 'place', now() + interval '1 day') $$,
  '42501', null,
  'An event that has a place name cannot open a place poll'
);

select throws_ok(
  $$ insert into public.polls (event_id, kind, closes_at)
     values ('eeeeeeee-0000-0000-0000-000000000005', 'place', now() + interval '1 day') $$,
  '42501', null,
  'An event that has a point on the map cannot open a place poll'
);

select throws_ok(
  $$ insert into public.polls (event_id, kind, closes_at)
     values ('eeeeeeee-0000-0000-0000-000000000002', 'place', now() + interval '1 day') $$,
  '42501', null,
  'Ana cannot open a poll in an event she does not organize'
);

select throws_ok(
  $$ insert into public.polls (event_id, kind, closes_at, closed_at)
     values ('eeeeeeee-0000-0000-0000-000000000006', 'place', now() + interval '1 day', now()) $$,
  '42501', null,
  'Ana cannot open a poll that is already closed'
);

select throws_ok(
  $$ insert into public.poll_options (poll_id, kind, position, starts_at, ends_at)
     values ('aaaaaaaa-0000-0000-0000-000000000002', 'date', 2,
       '2027-01-21 19:00:00+00', '2027-01-21 21:00:00+00') $$,
  '42501', null,
  'Ana cannot add options to a closed poll'
);

select throws_ok(
  $$ insert into public.poll_options (poll_id, kind, position, starts_at, ends_at)
     values ('aaaaaaaa-0000-0000-0000-000000000003', 'date', 1,
       '2027-01-21 19:00:00+00', '2027-01-21 21:00:00+00') $$,
  '42501', null,
  'Ana cannot add options to an expired poll the job has not closed yet'
);

select throws_ok(
  $$ update public.polls set closes_at = now() + interval '5 days'
     where id = 'aaaaaaaa-0000-0000-0000-000000000001' $$,
  '42501', null,
  'Ana cannot change a poll: closing is done by a function'
);

-- As Luis, attendee of "Cena" -------------------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select set_eq(
  $$ select id from public.polls where event_id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  array[
    'aaaaaaaa-0000-0000-0000-000000000001',
    'aaaaaaaa-0000-0000-0000-000000000002',
    (select id from public.polls
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001' and kind = 'place')
  ]::uuid[],
  'Luis sees every poll of his event, open or closed'
);

select set_eq(
  $$ select id from public.poll_options
     where poll_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$,
  array[
    'bbbbbbbb-0000-0000-0000-000000000001',
    'bbbbbbbb-0000-0000-0000-000000000002'
  ]::uuid[],
  'Luis sees the options of the polls of his event'
);

select is_empty(
  $$ select 1 from public.polls where event_id = 'eeeeeeee-0000-0000-0000-000000000006' $$,
  'Luis cannot see the polls of an event he does not belong to'
);

-- "Repetida" has an open date poll now, but no place poll.
select throws_ok(
  $$ insert into public.polls (event_id, kind, closes_at)
     values ('eeeeeeee-0000-0000-0000-000000000007', 'place', now() + interval '1 day') $$,
  '42501', null,
  'Luis cannot open a poll: he is not the organizer'
);

select throws_ok(
  $$ insert into public.poll_options (poll_id, kind, position, starts_at, ends_at)
     values ('aaaaaaaa-0000-0000-0000-000000000001', 'date', 3,
       '2027-02-03 19:00:00+00', '2027-02-03 21:00:00+00') $$,
  '42501', null,
  'Luis cannot add options'
);

select is_empty(
  $$ delete from public.polls where id = 'aaaaaaaa-0000-0000-0000-000000000001' returning id $$,
  'Luis cannot delete a poll'
);

-- As Bea, who is not a member of "Cena" ---------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "33333333-3333-3333-3333-333333333333", "role": "authenticated"}',
  true
);

select is_empty(
  $$ select 1 from public.polls where event_id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  'Bea cannot see the polls of an event she does not belong to'
);

select is_empty(
  $$ select 1 from public.poll_options
     where poll_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$,
  'Bea cannot see their options'
);

-- As Ana again: deleting a poll -----------------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select isnt_empty(
  $$ delete from public.polls where id = 'aaaaaaaa-0000-0000-0000-000000000001' returning id $$,
  'Ana can delete a poll of her event'
);

reset role;

select is_empty(
  $$ select 1 from public.poll_options
     where poll_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$,
  'Deleting a poll deletes its options'
);

select is_empty(
  $$ select 1 from public.poll_votes where option_id = 'bbbbbbbb-0000-0000-0000-000000000001' $$,
  'Deleting a poll deletes the votes for its options'
);

select * from finish();

rollback;
