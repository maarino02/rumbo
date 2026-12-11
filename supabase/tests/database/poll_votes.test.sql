-- Tests for public.poll_votes: voting, reading and taking back votes, the trigger that
-- copies the event of the option to each vote, and the trigger that takes back the votes
-- of someone who leaves an event or is removed from it.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
--
-- Cast: Ana organizes "Cena", where Luis (who answered "not going") and Carla are
-- attendees. Bea organizes "Cine" and is not a member of "Cena".
--
-- "Cena" has three polls: an open date poll, a closed date poll and an expired place poll
-- (closes_at in the past, closed_at still NULL: the minute before the job closes it).
-- now() does not move inside a transaction, so the expired poll is created as postgres.

begin;

create extension if not exists pgtap with schema extensions;

select plan(27);

-- Setup (as postgres) ---------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}'),
  ('33333333-3333-3333-3333-333333333333', 'bea@example.com', '{"display_name": "Bea"}'),
  ('44444444-4444-4444-4444-444444444444', 'carla@example.com', '{"display_name": "Carla"}');

insert into public.events (id, organizer_id, title) values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Cena'),
  ('eeeeeeee-0000-0000-0000-000000000002', '33333333-3333-3333-3333-333333333333', 'Cine');

insert into public.event_members (event_id, user_id, rsvp) values
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222', 'not_going'),
  ('eeeeeeee-0000-0000-0000-000000000001', '44444444-4444-4444-4444-444444444444', null);

insert into public.polls (id, event_id, kind, closes_at, closed_at) values
  -- Open.
  ('aaaaaaaa-0000-0000-0000-000000000001', 'eeeeeeee-0000-0000-0000-000000000001', 'date',
    now() + interval '2 days', null),
  -- Closed.
  ('aaaaaaaa-0000-0000-0000-000000000002', 'eeeeeeee-0000-0000-0000-000000000001', 'date',
    now() - interval '1 day', now() - interval '1 day'),
  -- Expired, not closed yet.
  ('aaaaaaaa-0000-0000-0000-000000000003', 'eeeeeeee-0000-0000-0000-000000000001', 'place',
    now() - interval '1 minute', null);

insert into public.poll_options
  (id, poll_id, kind, position, starts_at, ends_at, place_name)
values
  -- Open poll.
  ('bbbbbbbb-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'date', 1,
    '2027-02-01 19:00:00+00', '2027-02-01 21:00:00+00', null),
  ('bbbbbbbb-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000001', 'date', 2,
    '2027-02-02 19:00:00+00', '2027-02-02 21:00:00+00', null),
  -- Closed poll.
  ('bbbbbbbb-0000-0000-0000-000000000003', 'aaaaaaaa-0000-0000-0000-000000000002', 'date', 1,
    '2027-01-20 19:00:00+00', '2027-01-20 21:00:00+00', null),
  ('bbbbbbbb-0000-0000-0000-000000000004', 'aaaaaaaa-0000-0000-0000-000000000002', 'date', 2,
    '2027-01-21 19:00:00+00', '2027-01-21 21:00:00+00', null),
  -- Expired poll.
  ('bbbbbbbb-0000-0000-0000-000000000005', 'aaaaaaaa-0000-0000-0000-000000000003', 'place', 1,
    null, null, 'Casa de Ana');

-- Carla has voted in the three polls, and Luis in the closed one.
insert into public.poll_votes (option_id, user_id) values
  ('bbbbbbbb-0000-0000-0000-000000000001', '44444444-4444-4444-4444-444444444444'),
  ('bbbbbbbb-0000-0000-0000-000000000003', '44444444-4444-4444-4444-444444444444'),
  ('bbbbbbbb-0000-0000-0000-000000000005', '44444444-4444-4444-4444-444444444444'),
  ('bbbbbbbb-0000-0000-0000-000000000003', '22222222-2222-2222-2222-222222222222');

-- As Luis, attendee of "Cena" who answered "not going" ------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

-- His answer is about the current plan; in a date poll his vote can change it.
select isnt_empty(
  $$ insert into public.poll_votes (option_id)
     values ('bbbbbbbb-0000-0000-0000-000000000001') returning id $$,
  'Luis can vote even though he answered "not going"'
);

select is(
  (select user_id from public.poll_votes
   where option_id = 'bbbbbbbb-0000-0000-0000-000000000001'
     and user_id = '22222222-2222-2222-2222-222222222222'),
  '22222222-2222-2222-2222-222222222222'::uuid,
  'A vote belongs to the user who casts it'
);

select is(
  (select event_id from public.poll_votes
   where option_id = 'bbbbbbbb-0000-0000-0000-000000000001'
     and user_id = '22222222-2222-2222-2222-222222222222'),
  'eeeeeeee-0000-0000-0000-000000000001'::uuid,
  'A vote gets the event of its option'
);

select throws_ok(
  $$ insert into public.poll_votes (option_id, event_id)
     values ('bbbbbbbb-0000-0000-0000-000000000002', 'eeeeeeee-0000-0000-0000-000000000002') $$,
  '42501', null,
  'Luis cannot choose the event of his vote'
);

select lives_ok(
  $$ insert into public.poll_votes (option_id) values ('bbbbbbbb-0000-0000-0000-000000000002') $$,
  'Luis can vote for several options of the same poll'
);

-- 23505 is unique_violation.
select throws_ok(
  $$ insert into public.poll_votes (option_id) values ('bbbbbbbb-0000-0000-0000-000000000001') $$,
  '23505', null,
  'Luis cannot vote twice for the same option'
);

-- 42501 is insufficient_privilege: user_id is not granted, or a policy rejects the row.
select throws_ok(
  $$ insert into public.poll_votes (option_id, user_id)
     values ('bbbbbbbb-0000-0000-0000-000000000002', '44444444-4444-4444-4444-444444444444') $$,
  '42501', null,
  'Luis cannot vote in the name of someone else'
);

select throws_ok(
  $$ insert into public.poll_votes (option_id) values ('bbbbbbbb-0000-0000-0000-000000000004') $$,
  '42501', null,
  'Luis cannot vote in a closed poll'
);

select throws_ok(
  $$ insert into public.poll_votes (option_id) values ('bbbbbbbb-0000-0000-0000-000000000005') $$,
  '42501', null,
  'Luis cannot vote in an expired poll the job has not closed yet'
);

select set_eq(
  $$ select user_id from public.poll_votes
     where option_id = 'bbbbbbbb-0000-0000-0000-000000000001' $$,
  array[
    '22222222-2222-2222-2222-222222222222',
    '44444444-4444-4444-4444-444444444444'
  ]::uuid[],
  'Luis sees who voted for each option'
);

select isnt_empty(
  $$ delete from public.poll_votes
     where option_id = 'bbbbbbbb-0000-0000-0000-000000000002'
       and user_id = '22222222-2222-2222-2222-222222222222'
     returning id $$,
  'Luis can take back his vote'
);

select is_empty(
  $$ delete from public.poll_votes
     where user_id = '44444444-4444-4444-4444-444444444444' returning id $$,
  'Luis cannot take back the votes of someone else'
);

select is_empty(
  $$ delete from public.poll_votes
     where option_id = 'bbbbbbbb-0000-0000-0000-000000000003'
       and user_id = '22222222-2222-2222-2222-222222222222'
     returning id $$,
  'Luis cannot take back his vote in a closed poll'
);

select throws_ok(
  $$ update public.poll_votes set option_id = 'bbbbbbbb-0000-0000-0000-000000000002'
     where user_id = '22222222-2222-2222-2222-222222222222' $$,
  '42501', null,
  'A vote cannot be moved to another option'
);

-- As Ana, organizer of "Cena" -------------------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select is_empty(
  $$ delete from public.poll_votes
     where user_id = '44444444-4444-4444-4444-444444444444' returning id $$,
  'Not even the organizer can take back the votes of someone else'
);

-- As Bea, who is not a member of "Cena" ---------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "33333333-3333-3333-3333-333333333333", "role": "authenticated"}',
  true
);

select throws_ok(
  $$ insert into public.poll_votes (option_id) values ('bbbbbbbb-0000-0000-0000-000000000001') $$,
  '42501', null,
  'Bea cannot vote in an event she does not belong to'
);

select is_empty(
  $$ select 1 from public.poll_votes $$,
  'Bea cannot see the votes of an event she does not belong to'
);

-- Leaving an event takes back the votes in its polls that are not closed ------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select isnt_empty(
  $$ delete from public.event_members
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
       and user_id = '44444444-4444-4444-4444-444444444444'
     returning id $$,
  'Ana removes Carla from "Cena"'
);

reset role;

select is_empty(
  $$ select 1 from public.poll_votes
     where option_id = 'bbbbbbbb-0000-0000-0000-000000000001'
       and user_id = '44444444-4444-4444-4444-444444444444' $$,
  'Removing Carla takes back her vote in the open poll'
);

select is_empty(
  $$ select 1 from public.poll_votes
     where option_id = 'bbbbbbbb-0000-0000-0000-000000000005'
       and user_id = '44444444-4444-4444-4444-444444444444' $$,
  'Removing Carla takes back her vote in the expired poll the job has not closed yet'
);

select isnt_empty(
  $$ select 1 from public.poll_votes
     where option_id = 'bbbbbbbb-0000-0000-0000-000000000003'
       and user_id = '44444444-4444-4444-4444-444444444444' $$,
  'Removing Carla keeps her vote in the closed poll, whose result is already applied'
);

select set_eq(
  $$ select option_id from public.poll_votes
     where user_id = '22222222-2222-2222-2222-222222222222' $$,
  array[
    'bbbbbbbb-0000-0000-0000-000000000001',
    'bbbbbbbb-0000-0000-0000-000000000003'
  ]::uuid[],
  'Removing Carla does not touch the votes of Luis'
);

-- Luis leaves on his own.
set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select isnt_empty(
  $$ delete from public.event_members
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
       and user_id = '22222222-2222-2222-2222-222222222222'
     returning id $$,
  'Luis leaves "Cena"'
);

reset role;

select is_empty(
  $$ select 1 from public.poll_votes
     where option_id = 'bbbbbbbb-0000-0000-0000-000000000001'
       and user_id = '22222222-2222-2222-2222-222222222222' $$,
  'Leaving takes back his vote in the open poll'
);

select isnt_empty(
  $$ select 1 from public.poll_votes
     where option_id = 'bbbbbbbb-0000-0000-0000-000000000003'
       and user_id = '22222222-2222-2222-2222-222222222222' $$,
  'Leaving keeps his vote in the closed poll'
);

-- The event of a vote, as postgres (no grants or policies) ---------------------------------

insert into public.poll_votes (option_id, user_id, event_id) values
  ('bbbbbbbb-0000-0000-0000-000000000002', '11111111-1111-1111-1111-111111111111',
    'eeeeeeee-0000-0000-0000-000000000002');

select is(
  (select event_id from public.poll_votes
   where option_id = 'bbbbbbbb-0000-0000-0000-000000000002'
     and user_id = '11111111-1111-1111-1111-111111111111'),
  'eeeeeeee-0000-0000-0000-000000000001'::uuid,
  'The event of a vote is always the event of its option, whatever the insert says'
);

-- 23503 is foreign_key_violation.
select throws_ok(
  $$ insert into public.poll_votes (option_id, user_id)
     values ('bbbbbbbb-0000-0000-0000-00000000ffff', '11111111-1111-1111-1111-111111111111') $$,
  '23503', null,
  'A vote for an option that does not exist fails as a missing reference'
);

select * from finish();

rollback;
