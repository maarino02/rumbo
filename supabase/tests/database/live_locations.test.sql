-- Tests for public.live_locations: who can share, read and delete positions, the
-- share_location() upsert, the triggers that delete the position of someone who leaves
-- or answers "not going", and the privileges. The window limits themselves are covered
-- by location_window.test.sql.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
--
-- Cast: Ana organizes "Cena", whose window is open. Luis (answered "not going"), Carla
-- (no answer) and Dani (answered "maybe") are attendees. Bea is not a member.
-- Ana also organizes "Lejos" (next week) and "Pasada" (ended three hours ago), both with
-- the window closed, where Carla is an attendee.
-- Ana is already sharing in "Cena", and Ana and Carla have a position left in "Pasada"
-- (the minute before the job deletes it). These rows are created as postgres.

begin;

create extension if not exists pgtap with schema extensions;

select plan(34);

-- Setup (as postgres) ---------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}'),
  ('33333333-3333-3333-3333-333333333333', 'bea@example.com', '{"display_name": "Bea"}'),
  ('44444444-4444-4444-4444-444444444444', 'carla@example.com', '{"display_name": "Carla"}'),
  ('55555555-5555-5555-5555-555555555555', 'dani@example.com', '{"display_name": "Dani"}');

insert into public.events (id, organizer_id, title, starts_at, ends_at, place_lat, place_lng)
values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Cena',
    now() + interval '30 minutes', now() + interval '150 minutes', 40.4168, -3.7038),
  ('eeeeeeee-0000-0000-0000-000000000002', '11111111-1111-1111-1111-111111111111', 'Lejos',
    now() + interval '7 days', now() + interval '7 days 2 hours', null, null),
  ('eeeeeeee-0000-0000-0000-000000000003', '11111111-1111-1111-1111-111111111111', 'Pasada',
    now() - interval '5 hours', now() - interval '3 hours', null, null);

insert into public.event_members (event_id, user_id, rsvp) values
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222', 'not_going'),
  ('eeeeeeee-0000-0000-0000-000000000001', '44444444-4444-4444-4444-444444444444', null),
  ('eeeeeeee-0000-0000-0000-000000000001', '55555555-5555-5555-5555-555555555555', 'maybe'),
  ('eeeeeeee-0000-0000-0000-000000000002', '44444444-4444-4444-4444-444444444444', null),
  ('eeeeeeee-0000-0000-0000-000000000003', '44444444-4444-4444-4444-444444444444', null);

insert into public.live_locations (event_id, user_id, lat, lng, accuracy_m, travel_mode) values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111',
    40.4170, -3.7040, 5, 'walking'),
  ('eeeeeeee-0000-0000-0000-000000000003', '11111111-1111-1111-1111-111111111111',
    40.4170, -3.7040, 5, 'walking'),
  ('eeeeeeee-0000-0000-0000-000000000003', '44444444-4444-4444-4444-444444444444',
    40.4000, -3.7000, 5, 'driving');

-- As Carla, attendee of "Cena" without an answer ------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
  true
);

select lives_ok(
  $$ select public.share_location('eeeeeeee-0000-0000-0000-000000000001',
       40.41, -3.70, 10, 'walking', 1500, 1200) $$,
  'Carla can share her location while the window is open'
);

-- Without a route (the route service failed, or the event had no coordinates).
select lives_ok(
  $$ select public.share_location('eeeeeeee-0000-0000-0000-000000000001',
       40.42, -3.71, 5, 'cycling') $$,
  'Carla can share again'
);

select is(
  (select count(*)::int from public.live_locations
   where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
     and user_id = '44444444-4444-4444-4444-444444444444'),
  1,
  'Sharing again overwrites the position: one row per member and event'
);

select results_eq(
  $$ select lat, lng, travel_mode, distance_m, eta_s from public.live_locations
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
       and user_id = '44444444-4444-4444-4444-444444444444' $$,
  $$ values (40.42::float8, -3.71::float8, 'cycling'::text, null::integer, null::integer) $$,
  'The row keeps the last position, mode and route (none this time)'
);

select set_eq(
  $$ select user_id from public.live_locations
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  array[
    '11111111-1111-1111-1111-111111111111',
    '44444444-4444-4444-4444-444444444444'
  ]::uuid[],
  'Carla sees the positions of the members of "Cena"'
);

select set_eq(
  $$ select user_id from public.live_locations
     where event_id = 'eeeeeeee-0000-0000-0000-000000000003' $$,
  array['44444444-4444-4444-4444-444444444444']::uuid[],
  'After the window, Carla only sees her own position, not the one of Ana'
);

-- 42501 is insufficient_privilege: a policy rejects the row, or a column is not granted.
select throws_ok(
  $$ select public.share_location('eeeeeeee-0000-0000-0000-000000000002',
       40.41, -3.70, 10, 'walking') $$,
  '42501', null,
  'Carla cannot share before the window opens'
);

-- Without share_location(): the policies hold on their own.
select throws_ok(
  $$ insert into public.live_locations (event_id, lat, lng, accuracy_m, travel_mode)
     values ('eeeeeeee-0000-0000-0000-000000000002', 40.41, -3.70, 10, 'walking') $$,
  '42501', null,
  'Carla cannot insert a position outside the window either'
);

select throws_ok(
  $$ insert into public.live_locations (event_id, user_id, lat, lng, accuracy_m, travel_mode)
     values ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111',
       40.41, -3.70, 10, 'walking') $$,
  '42501', null,
  'Carla cannot share a position in the name of someone else'
);

select is_empty(
  $$ update public.live_locations set lat = 0
     where user_id = '11111111-1111-1111-1111-111111111111' returning id $$,
  'Carla cannot change the position of someone else'
);

select throws_ok(
  $$ update public.live_locations set event_id = 'eeeeeeee-0000-0000-0000-000000000002'
     where user_id = '44444444-4444-4444-4444-444444444444' $$,
  '42501', null,
  'A position cannot be moved to another event'
);

select is_empty(
  $$ delete from public.live_locations
     where user_id = '11111111-1111-1111-1111-111111111111' returning id $$,
  'Carla cannot delete the position of someone else'
);

select isnt_empty(
  $$ delete from public.live_locations
     where event_id = 'eeeeeeee-0000-0000-0000-000000000003' returning id $$,
  'Carla can delete her own position after the window has closed'
);

-- As Luis, attendee of "Cena" who answered "not going" ------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select throws_ok(
  $$ select public.share_location('eeeeeeee-0000-0000-0000-000000000001',
       40.41, -3.70, 10, 'walking') $$,
  '42501', null,
  'Luis cannot share: he answered "not going"'
);

select throws_ok(
  $$ insert into public.live_locations (event_id, lat, lng, accuracy_m, travel_mode)
     values ('eeeeeeee-0000-0000-0000-000000000001', 40.41, -3.70, 10, 'walking') $$,
  '42501', null,
  'Luis cannot insert a position directly either'
);

select set_eq(
  $$ select user_id from public.live_locations
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  array[
    '11111111-1111-1111-1111-111111111111',
    '44444444-4444-4444-4444-444444444444'
  ]::uuid[],
  'Luis is still a member: he sees who is on the way'
);

-- As Bea, who is not a member of "Cena" ---------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "33333333-3333-3333-3333-333333333333", "role": "authenticated"}',
  true
);

select is_empty(
  $$ select id from public.live_locations $$,
  'Bea sees no position'
);

select throws_ok(
  $$ select public.share_location('eeeeeeee-0000-0000-0000-000000000001',
       40.41, -3.70, 10, 'walking') $$,
  '42501', null,
  'Bea cannot share in an event she does not belong to'
);

select is_empty(
  $$ delete from public.live_locations returning id $$,
  'Bea cannot delete any position'
);

-- As Dani, attendee of "Cena" who answered "maybe" ----------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "55555555-5555-5555-5555-555555555555", "role": "authenticated"}',
  true
);

select lives_ok(
  $$ select public.share_location('eeeeeeee-0000-0000-0000-000000000001',
       40.43, -3.69, 20, 'driving', 3000, 600) $$,
  'Dani can share: "maybe" is not "not going"'
);

-- Triggers --------------------------------------------------------------------------------

select lives_ok(
  $$ delete from public.event_members
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
       and user_id = '55555555-5555-5555-5555-555555555555' $$,
  'Dani leaves "Cena"'
);

-- Her own row would still be readable to her, so is_empty proves it is gone.
select is_empty(
  $$ select id from public.live_locations
     where user_id = '55555555-5555-5555-5555-555555555555' $$,
  'Leaving the event deletes her position'
);

select set_config(
  'request.jwt.claims',
  '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
  true
);

update public.event_members set rsvp = 'maybe'
where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
  and user_id = '44444444-4444-4444-4444-444444444444';

select isnt_empty(
  $$ select id from public.live_locations
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
       and user_id = '44444444-4444-4444-4444-444444444444' $$,
  'Answering "maybe" keeps her position'
);

update public.event_members set rsvp = 'not_going'
where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
  and user_id = '44444444-4444-4444-4444-444444444444';

select is_empty(
  $$ select id from public.live_locations
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
       and user_id = '44444444-4444-4444-4444-444444444444' $$,
  'Answering "not going" deletes her position'
);

update public.event_members set rsvp = 'going'
where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
  and user_id = '44444444-4444-4444-4444-444444444444';

select lives_ok(
  $$ select public.share_location('eeeeeeee-0000-0000-0000-000000000001',
       40.42, -3.71, 5, 'walking') $$,
  'Carla can share again after changing her answer to "going"'
);

-- As Ana, organizer of "Cena".
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select is_empty(
  $$ delete from public.live_locations
     where user_id = '44444444-4444-4444-4444-444444444444' returning id $$,
  'Not even the organizer can delete the position of someone else'
);

delete from public.event_members
where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
  and user_id = '44444444-4444-4444-4444-444444444444';

reset role;

select is(
  (select count(*)::int from public.live_locations
   where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
     and user_id = '44444444-4444-4444-4444-444444444444'),
  0,
  'When the organizer removes Carla, her position is deleted'
);

select is(
  (select count(*)::int from public.live_locations
   where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
     and user_id = '11111111-1111-1111-1111-111111111111'),
  1,
  'The position of the organizer is untouched'
);

-- Privileges (as postgres) ----------------------------------------------------------------

select is(
  has_column_privilege('authenticated', 'public.live_locations', 'event_id', 'update'),
  false,
  'authenticated cannot update event_id'
);

select is(
  has_column_privilege('authenticated', 'public.live_locations', 'user_id', 'insert')
    or has_column_privilege('authenticated', 'public.live_locations', 'user_id', 'update'),
  false,
  'authenticated cannot write user_id: it comes from auth.uid()'
);

select is(
  has_column_privilege('authenticated', 'public.live_locations', 'id', 'insert')
    or has_column_privilege('authenticated', 'public.live_locations', 'id', 'update')
    or has_column_privilege('authenticated', 'public.live_locations', 'updated_at', 'insert')
    or has_column_privilege('authenticated', 'public.live_locations', 'updated_at', 'update'),
  false,
  'authenticated cannot write id or updated_at'
);

select is(
  has_table_privilege('anon', 'public.live_locations', 'select, insert, update, delete'),
  false,
  'anon has no privilege on live_locations'
);

select is(
  has_function_privilege('anon',
    'public.share_location(uuid, float8, float8, real, text, integer, integer)', 'execute'),
  false,
  'anon cannot execute share_location()'
);

select is(
  has_function_privilege('authenticated',
    'public.delete_location_of_former_sharer()', 'execute'),
  false,
  'Nobody can call the trigger function directly'
);

select * from finish();

rollback;
