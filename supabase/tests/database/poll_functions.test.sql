-- Tests for creating and closing polls: create_poll(), close_poll(),
-- close_expired_polls(), close_poll_now(), the trigger that protects what polls decide,
-- and the pg_cron jobs.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
--
-- Cast: Ana organizes every event except "Cine", which is Bea's. Luis and Carla are
-- attendees of "Cena", and Luis also of "Atómica".
--
-- The closing functions are called directly as postgres, without waiting for the job.
-- now() does not move inside a transaction, so expired polls (closes_at in the past,
-- closed_at still NULL) are created as postgres.

begin;

create extension if not exists pgtap with schema extensions;

select plan(42);

-- Setup (as postgres) ---------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}'),
  ('33333333-3333-3333-3333-333333333333', 'bea@example.com', '{"display_name": "Bea"}'),
  ('44444444-4444-4444-4444-444444444444', 'carla@example.com', '{"display_name": "Carla"}');

insert into public.events (id, organizer_id, title) values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Cena'),
  ('eeeeeeee-0000-0000-0000-000000000002', '33333333-3333-3333-3333-333333333333', 'Cine'),
  ('eeeeeeee-0000-0000-0000-000000000003', '11111111-1111-1111-1111-111111111111', 'Mayoría'),
  ('eeeeeeee-0000-0000-0000-000000000004', '11111111-1111-1111-1111-111111111111', 'Empate de fechas'),
  ('eeeeeeee-0000-0000-0000-000000000005', '11111111-1111-1111-1111-111111111111', 'Empate de sitios'),
  ('eeeeeeee-0000-0000-0000-000000000006', '11111111-1111-1111-1111-111111111111', 'Sin votos'),
  ('eeeeeeee-0000-0000-0000-000000000007', '11111111-1111-1111-1111-111111111111', 'Vencidas'),
  ('eeeeeeee-0000-0000-0000-000000000008', '11111111-1111-1111-1111-111111111111', 'En votación'),
  ('eeeeeeee-0000-0000-0000-000000000009', '11111111-1111-1111-1111-111111111111', 'Atómica');

insert into public.event_members (event_id, user_id) values
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222'),
  ('eeeeeeee-0000-0000-0000-000000000001', '44444444-4444-4444-4444-444444444444'),
  ('eeeeeeee-0000-0000-0000-000000000009', '22222222-2222-2222-2222-222222222222');

insert into public.polls (id, event_id, kind, closes_at) values
  ('aaaaaaaa-0000-0000-0000-000000000003', 'eeeeeeee-0000-0000-0000-000000000003', 'date',
    now() + interval '1 day'),
  ('aaaaaaaa-0000-0000-0000-000000000004', 'eeeeeeee-0000-0000-0000-000000000004', 'date',
    now() + interval '1 day'),
  ('aaaaaaaa-0000-0000-0000-000000000005', 'eeeeeeee-0000-0000-0000-000000000005', 'place',
    now() + interval '1 day'),
  ('aaaaaaaa-0000-0000-0000-000000000006', 'eeeeeeee-0000-0000-0000-000000000006', 'date',
    now() + interval '1 day'),
  -- "Vencidas": an expired date poll and an open place poll.
  ('aaaaaaaa-0000-0000-0000-000000000007', 'eeeeeeee-0000-0000-0000-000000000007', 'date',
    now() - interval '1 minute'),
  ('aaaaaaaa-0000-0000-0000-000000000008', 'eeeeeeee-0000-0000-0000-000000000007', 'place',
    now() + interval '1 day'),
  -- "En votación": an open date poll and an expired place poll.
  ('aaaaaaaa-0000-0000-0000-000000000009', 'eeeeeeee-0000-0000-0000-000000000008', 'date',
    now() + interval '1 day'),
  ('aaaaaaaa-0000-0000-0000-000000000010', 'eeeeeeee-0000-0000-0000-000000000008', 'place',
    now() - interval '1 minute');

insert into public.poll_options
  (id, poll_id, kind, position, starts_at, ends_at, place_name, place_lat, place_lng)
values
  -- "Mayoría".
  ('bbbbbbbb-0000-0000-0000-000000000031', 'aaaaaaaa-0000-0000-0000-000000000003', 'date', 1,
    '2027-02-01 19:00:00+00', '2027-02-01 21:00:00+00', null, null, null),
  ('bbbbbbbb-0000-0000-0000-000000000032', 'aaaaaaaa-0000-0000-0000-000000000003', 'date', 2,
    '2027-02-02 19:00:00+00', '2027-02-02 21:00:00+00', null, null, null),
  -- "Empate de fechas": the earlier date is the second option.
  ('bbbbbbbb-0000-0000-0000-000000000041', 'aaaaaaaa-0000-0000-0000-000000000004', 'date', 1,
    '2027-02-10 19:00:00+00', '2027-02-10 21:00:00+00', null, null, null),
  ('bbbbbbbb-0000-0000-0000-000000000042', 'aaaaaaaa-0000-0000-0000-000000000004', 'date', 2,
    '2027-02-05 19:00:00+00', '2027-02-05 21:00:00+00', null, null, null),
  -- "Empate de sitios".
  ('bbbbbbbb-0000-0000-0000-000000000051', 'aaaaaaaa-0000-0000-0000-000000000005', 'place', 1,
    null, null, 'Bar A', 40.4155, -3.7074),
  ('bbbbbbbb-0000-0000-0000-000000000052', 'aaaaaaaa-0000-0000-0000-000000000005', 'place', 2,
    null, null, 'Bar B', 40.4200, -3.7000),
  -- "Sin votos".
  ('bbbbbbbb-0000-0000-0000-000000000061', 'aaaaaaaa-0000-0000-0000-000000000006', 'date', 1,
    '2027-02-01 19:00:00+00', '2027-02-01 21:00:00+00', null, null, null),
  ('bbbbbbbb-0000-0000-0000-000000000062', 'aaaaaaaa-0000-0000-0000-000000000006', 'date', 2,
    '2027-02-02 19:00:00+00', '2027-02-02 21:00:00+00', null, null, null);

-- As postgres, votes do not go through the policies: who votes does not matter here.
insert into public.poll_votes (option_id, user_id) values
  ('bbbbbbbb-0000-0000-0000-000000000031', '11111111-1111-1111-1111-111111111111'),
  ('bbbbbbbb-0000-0000-0000-000000000032', '22222222-2222-2222-2222-222222222222'),
  ('bbbbbbbb-0000-0000-0000-000000000032', '44444444-4444-4444-4444-444444444444'),
  ('bbbbbbbb-0000-0000-0000-000000000041', '22222222-2222-2222-2222-222222222222'),
  ('bbbbbbbb-0000-0000-0000-000000000042', '44444444-4444-4444-4444-444444444444'),
  ('bbbbbbbb-0000-0000-0000-000000000051', '22222222-2222-2222-2222-222222222222'),
  ('bbbbbbbb-0000-0000-0000-000000000052', '44444444-4444-4444-4444-444444444444');

-- Privileges and jobs ---------------------------------------------------------------------

select is(
  has_function_privilege('authenticated', 'public.create_poll(uuid, text, timestamptz, jsonb)',
    'execute'),
  true,
  'authenticated can execute create_poll()'
);

select is(
  has_function_privilege('anon', 'public.create_poll(uuid, text, timestamptz, jsonb)',
    'execute')
    or has_function_privilege('anon', 'public.close_poll_now(uuid)', 'execute'),
  false,
  'anon cannot execute create_poll() or close_poll_now()'
);

select is(
  has_function_privilege('authenticated', 'private.close_poll(uuid)', 'execute'),
  false,
  'authenticated cannot execute close_poll()'
);

select is(
  has_function_privilege('authenticated', 'private.close_expired_polls()', 'execute'),
  false,
  'authenticated cannot execute close_expired_polls()'
);

select is(
  has_function_privilege('authenticated', 'public.protect_what_polls_decide()', 'execute'),
  false,
  'authenticated cannot execute protect_what_polls_decide()'
);

select results_eq(
  $$ select schedule, command, active from cron.job where jobname = 'close-expired-polls' $$,
  $$ values ('* * * * *'::text, 'select private.close_expired_polls()'::text, true) $$,
  'A job closes expired polls every minute'
);

select results_eq(
  $$ select schedule, active from cron.job where jobname = 'purge-cron-history' $$,
  $$ values ('0 3 * * *'::text, true) $$,
  'A job purges the history of the jobs every day'
);

-- create_poll(), as Ana -------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

-- The first option is the later date: positions follow the array, not the dates.
select isnt_empty(
  $$ select public.create_poll(
       'eeeeeeee-0000-0000-0000-000000000001', 'date', now() + interval '1 day',
       '[{"starts_at": "2027-03-02T19:00:00Z", "ends_at": "2027-03-02T21:00:00Z"},
         {"starts_at": "2027-03-01T19:00:00Z", "ends_at": "2027-03-01T21:00:00Z"}]'
     ) $$,
  'Ana can create a date poll with its options and get its id back'
);

select results_eq(
  $$ select o.position, o.kind, o.starts_at
     from public.poll_options o join public.polls p on p.id = o.poll_id
     where p.event_id = 'eeeeeeee-0000-0000-0000-000000000001' and p.kind = 'date'
     order by o.position $$,
  $$ values
       (1::smallint, 'date'::text, '2027-03-02 19:00:00+00'::timestamptz),
       (2::smallint, 'date'::text, '2027-03-01 19:00:00+00'::timestamptz) $$,
  'The options keep the order of the array and the kind of their poll'
);

select lives_ok(
  $$ select public.create_poll(
       'eeeeeeee-0000-0000-0000-000000000001', 'place', now() + interval '1 day',
       '[{"place_name": "Plaza Mayor", "place_lat": 40.4155, "place_lng": -3.7074},
         {"place_name": "Casa de Ana"}]'
     ) $$,
  'Ana can create a place poll with a point and a name alone'
);

-- 22023 is invalid_parameter_value.
select throws_ok(
  $$ select public.create_poll(
       'eeeeeeee-0000-0000-0000-000000000009', 'place', now() + interval '1 day',
       '[{"place_name": "Bar"}]'
     ) $$,
  '22023', null,
  'A poll needs at least 2 options'
);

select throws_ok(
  $$ select public.create_poll(
       'eeeeeeee-0000-0000-0000-000000000009', 'place', now() + interval '1 day',
       (select jsonb_agg(jsonb_build_object('place_name', 'Bar ' || i))
        from generate_series(1, 11) as i)
     ) $$,
  '22023', null,
  'A poll has at most 10 options'
);

select throws_ok(
  $$ select public.create_poll(
       'eeeeeeee-0000-0000-0000-000000000009', 'place', now() + interval '1 day',
       '{"place_name": "Bar"}'
     ) $$,
  '22023', null,
  'The options must be an array'
);

-- 23514 is check_violation: the second option has no end.
select throws_ok(
  $$ select public.create_poll(
       'eeeeeeee-0000-0000-0000-000000000009', 'date', now() + interval '1 day',
       '[{"starts_at": "2027-03-01T19:00:00Z", "ends_at": "2027-03-01T21:00:00Z"},
         {"starts_at": "2027-03-02T19:00:00Z"}]'
     ) $$,
  '23514', null,
  'An invalid option makes the whole poll fail'
);

-- 42501 is insufficient_privilege: the policy on poll_options rejects the second option.
select throws_ok(
  $$ select public.create_poll(
       'eeeeeeee-0000-0000-0000-000000000009', 'date', now() + interval '2 days',
       '[{"starts_at": "2027-03-01T19:00:00Z", "ends_at": "2027-03-01T21:00:00Z"},
         {"starts_at": "2000-01-01T19:00:00Z", "ends_at": "2000-01-01T21:00:00Z"}]'
     ) $$,
  '42501', null,
  'A date option cannot start before its poll closes'
);

select is_empty(
  $$ select 1 from public.polls where event_id = 'eeeeeeee-0000-0000-0000-000000000009' $$,
  'A poll that fails leaves nothing behind, not even the poll'
);

-- As Luis, attendee of "Atómica".
select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select throws_ok(
  $$ select public.create_poll(
       'eeeeeeee-0000-0000-0000-000000000009', 'place', now() + interval '1 day',
       '[{"place_name": "Bar A"}, {"place_name": "Bar B"}]'
     ) $$,
  '42501', null,
  'Luis cannot create a poll: he is not the organizer'
);

-- close_poll(), as postgres ---------------------------------------------------------------

reset role;

select lives_ok(
  $$ select private.close_poll('aaaaaaaa-0000-0000-0000-000000000003') $$,
  'Closing a poll works'
);

select results_eq(
  $$ select closed_at is not null, winning_option_id from public.polls
     where id = 'aaaaaaaa-0000-0000-0000-000000000003' $$,
  $$ values (true, 'bbbbbbbb-0000-0000-0000-000000000032'::uuid) $$,
  'The option with the most votes wins'
);

select results_eq(
  $$ select starts_at, ends_at from public.events
     where id = 'eeeeeeee-0000-0000-0000-000000000003' $$,
  $$ values ('2027-02-02 19:00:00+00'::timestamptz, '2027-02-02 21:00:00+00'::timestamptz) $$,
  'The winning date is copied to the event'
);

select private.close_poll('aaaaaaaa-0000-0000-0000-000000000004');

select is(
  (select winning_option_id from public.polls where id = 'aaaaaaaa-0000-0000-0000-000000000004'),
  'bbbbbbbb-0000-0000-0000-000000000042'::uuid,
  'On a tie in a date poll, the earliest date wins, whatever its position'
);

select is(
  (select starts_at from public.events where id = 'eeeeeeee-0000-0000-0000-000000000004'),
  '2027-02-05 19:00:00+00'::timestamptz,
  'The event gets the earliest of the tied dates'
);

select private.close_poll('aaaaaaaa-0000-0000-0000-000000000005');

select is(
  (select winning_option_id from public.polls where id = 'aaaaaaaa-0000-0000-0000-000000000005'),
  'bbbbbbbb-0000-0000-0000-000000000051'::uuid,
  'On a tie in a place poll, the first option wins'
);

select results_eq(
  $$ select place_name, place_lat, place_lng from public.events
     where id = 'eeeeeeee-0000-0000-0000-000000000005' $$,
  $$ values ('Bar A'::text, 40.4155::float8, -3.7074::float8) $$,
  'The winning place, name and point, is copied to the event'
);

select private.close_poll('aaaaaaaa-0000-0000-0000-000000000006');

select results_eq(
  $$ select closed_at is not null, winning_option_id from public.polls
     where id = 'aaaaaaaa-0000-0000-0000-000000000006' $$,
  $$ values (true, null::uuid) $$,
  'A poll without votes closes without a winner'
);

select is(
  (select starts_at from public.events where id = 'eeeeeeee-0000-0000-0000-000000000006'),
  null,
  'A poll without votes leaves the event as it was'
);

-- Three new votes for the option that lost, then close again.
insert into public.poll_votes (option_id, user_id) values
  ('bbbbbbbb-0000-0000-0000-000000000031', '22222222-2222-2222-2222-222222222222'),
  ('bbbbbbbb-0000-0000-0000-000000000031', '33333333-3333-3333-3333-333333333333'),
  ('bbbbbbbb-0000-0000-0000-000000000031', '44444444-4444-4444-4444-444444444444');

select private.close_poll('aaaaaaaa-0000-0000-0000-000000000003');

select is(
  (select winning_option_id from public.polls where id = 'aaaaaaaa-0000-0000-0000-000000000003'),
  'bbbbbbbb-0000-0000-0000-000000000032'::uuid,
  'Closing a closed poll again does not change its winner'
);

select is(
  (select starts_at from public.events where id = 'eeeeeeee-0000-0000-0000-000000000003'),
  '2027-02-02 19:00:00+00'::timestamptz,
  'Closing a closed poll again does not change the event'
);

-- The trigger, as Ana ---------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select throws_ok(
  $$ update public.events
     set starts_at = '2027-04-01 19:00:00+00', ends_at = '2027-04-01 21:00:00+00'
     where id = 'eeeeeeee-0000-0000-0000-000000000008' $$,
  '23514', null,
  'The date of an event cannot be set by hand while a date poll is open'
);

select throws_ok(
  $$ update public.events set place_name = 'Bar'
     where id = 'eeeeeeee-0000-0000-0000-000000000008' $$,
  '23514', null,
  'The place cannot be set by hand while an expired place poll waits for the job'
);

select lives_ok(
  $$ update public.events set title = 'En votación, con título nuevo'
     where id = 'eeeeeeee-0000-0000-0000-000000000008' $$,
  'Other columns can still be changed'
);

-- What the app does when it saves an event: it sends every editable column.
select lives_ok(
  $$ update public.events
     set starts_at = null, ends_at = null, place_name = null, place_lat = null,
       place_lng = null
     where id = 'eeeeeeee-0000-0000-0000-000000000008' $$,
  'Saving the same date and place passes'
);

-- close_poll_now() ------------------------------------------------------------------------

-- P0002 is no_data_found.
select throws_ok(
  $$ select public.close_poll_now('aaaaaaaa-0000-0000-0000-999999999999') $$,
  'P0002', null,
  'Closing a poll that does not exist fails'
);

select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select throws_ok(
  $$ select public.close_poll_now('aaaaaaaa-0000-0000-0000-000000000009') $$,
  'P0002', null,
  'Luis cannot close a poll: he is not the organizer'
);

select set_config(
  'request.jwt.claims',
  '{"sub": "33333333-3333-3333-3333-333333333333", "role": "authenticated"}',
  true
);

select throws_ok(
  $$ select public.close_poll_now('aaaaaaaa-0000-0000-0000-000000000009') $$,
  'P0002', null,
  'Bea cannot close a poll of an event she does not belong to'
);

select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select lives_ok(
  $$ select public.close_poll_now('aaaaaaaa-0000-0000-0000-000000000009') $$,
  'Ana can close a poll of her event before its time'
);

select isnt(
  (select closed_at from public.polls where id = 'aaaaaaaa-0000-0000-0000-000000000009'),
  null,
  'The poll is closed'
);

select lives_ok(
  $$ select public.close_poll_now('aaaaaaaa-0000-0000-0000-000000000009') $$,
  'Closing it again is not an error'
);

select lives_ok(
  $$ update public.events
     set starts_at = '2027-04-01 19:00:00+00', ends_at = '2027-04-01 21:00:00+00'
     where id = 'eeeeeeee-0000-0000-0000-000000000008' $$,
  'Once the date poll is closed, the date can be set by hand'
);

-- close_expired_polls(), as postgres ------------------------------------------------------

reset role;

-- The function closes every expired poll in the database, so the expected number is
-- counted first: in this transaction, "Vencidas" and "En votación" have one each.
create temporary table expected_closed as
select count(*)::integer as n from public.polls
where closed_at is null and closes_at <= now();

select is(
  private.close_expired_polls(),
  (select n from expected_closed),
  'The job function closes every expired poll and says how many'
);

select isnt(
  (select closed_at from public.polls where id = 'aaaaaaaa-0000-0000-0000-000000000007'),
  null,
  'An expired poll is closed'
);

select is(
  (select closed_at from public.polls where id = 'aaaaaaaa-0000-0000-0000-000000000008'),
  null,
  'A poll whose time is not up stays open'
);

select * from finish();

rollback;
