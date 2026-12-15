-- Tests for mark_arrived(): who can say they have arrived, from how far, and how sharing
-- again undoes it.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
--
-- Cast: Ana organizes "Cena" (window open) and is sharing 499 m away from it. Luis is
-- sharing 501 m away. Carla is a member who is not sharing. Bea is not a member.
-- Ana also has a position in "Sin sitio" (window open, no place on the map) and next to
-- the place of "Pasada" (window closed, the minute before the job deletes it).

begin;

create extension if not exists pgtap with schema extensions;

select plan(23);

-- Setup (as postgres) ---------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}'),
  ('33333333-3333-3333-3333-333333333333', 'bea@example.com', '{"display_name": "Bea"}'),
  ('44444444-4444-4444-4444-444444444444', 'carla@example.com', '{"display_name": "Carla"}');

insert into public.events (id, organizer_id, title, starts_at, ends_at, place_lat, place_lng)
values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Cena',
    now() + interval '30 minutes', now() + interval '150 minutes', 40.4168, -3.7038),
  ('eeeeeeee-0000-0000-0000-000000000002', '11111111-1111-1111-1111-111111111111', 'Sin sitio',
    now() + interval '30 minutes', now() + interval '150 minutes', null, null),
  ('eeeeeeee-0000-0000-0000-000000000003', '11111111-1111-1111-1111-111111111111', 'Pasada',
    now() - interval '5 hours', now() - interval '3 hours', 40.4168, -3.7038);

insert into public.event_members (event_id, user_id) values
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222'),
  ('eeeeeeee-0000-0000-0000-000000000001', '44444444-4444-4444-4444-444444444444');

-- One degree of latitude is 111194.93 m on the sphere of private.distance_m().
insert into public.live_locations (event_id, user_id, lat, lng, accuracy_m, travel_mode) values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111',
    40.4168 + 499 / 111194.93, -3.7038, 5, 'walking'),
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222',
    40.4168 + 501 / 111194.93, -3.7038, 5, 'walking'),
  ('eeeeeeee-0000-0000-0000-000000000002', '11111111-1111-1111-1111-111111111111',
    40.4168, -3.7038, 5, 'walking'),
  ('eeeeeeee-0000-0000-0000-000000000003', '11111111-1111-1111-1111-111111111111',
    40.4168, -3.7038, 5, 'walking');

-- The distance ----------------------------------------------------------------------------

select is(
  private.distance_m(40.4168, -3.7038, 40.4168, -3.7038), 0::float8,
  'A point is 0 m away from itself'
);

-- One degree of longitude shrinks with the cosine of the latitude: half at 60 degrees.
select is(
  round(private.distance_m(60, 0, 60, 1))::int, 55597,
  'One degree of longitude at 60 degrees north is about 55.6 km'
);

select is(
  round(private.distance_m(0, 0, 0, 180) / 1000)::int, 20015,
  'Opposite points of the Earth are half a circumference away, without an error'
);

select is(
  private.distance_m(40.4168, -3.7038, null, null), null,
  'There is no distance to an event without a place on the map'
);

-- As Ana, 499 m away ----------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select lives_ok(
  $$ select public.mark_arrived('eeeeeeee-0000-0000-0000-000000000001') $$,
  'Ana can say she has arrived from 499 m away'
);

select results_eq(
  $$ select user_id, arrived_at from public.live_locations
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001' order by user_id $$,
  $$ values
       ('11111111-1111-1111-1111-111111111111'::uuid, now()),
       ('22222222-2222-2222-2222-222222222222'::uuid, null::timestamptz) $$,
  'Only her own position is marked, with the server time'
);

select throws_ok(
  $$ select public.mark_arrived('eeeeeeee-0000-0000-0000-000000000002') $$,
  '23514', null,
  'Nobody can arrive at an event without a place on the map'
);

select throws_ok(
  $$ select public.mark_arrived('eeeeeeee-0000-0000-0000-000000000003') $$,
  '42501', null,
  'Ana cannot say she has arrived once the window has closed'
);

-- 42501 is insufficient_privilege: the column is not granted.
select throws_ok(
  $$ update public.live_locations set arrived_at = now()
     where event_id = 'eeeeeeee-0000-0000-0000-000000000002' $$,
  '42501', null,
  'The column cannot be written directly, skipping the distance rule'
);

select throws_ok(
  $$ insert into public.live_locations
       (event_id, lat, lng, accuracy_m, travel_mode, arrived_at)
     values ('eeeeeeee-0000-0000-0000-000000000001', 40.41, -3.70, 5, 'walking', now()) $$,
  '42501', null,
  'Nor when inserting a position'
);

-- Marking again keeps the first time. now() is the same in the whole transaction, so the
-- first mark is moved to the past (as postgres).
reset role;
update public.live_locations set arrived_at = now() - interval '10 minutes'
where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
  and user_id = '11111111-1111-1111-1111-111111111111';
set local role authenticated;

select lives_ok(
  $$ select public.mark_arrived('eeeeeeee-0000-0000-0000-000000000001') $$,
  'Marking twice is not an error'
);

select is(
  (select arrived_at from public.live_locations
   where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
     and user_id = '11111111-1111-1111-1111-111111111111'),
  now() - interval '10 minutes',
  'Marking twice keeps the first time'
);

-- The same position as before: what counts is sharing again, not moving.
select lives_ok(
  $$ select public.share_location('eeeeeeee-0000-0000-0000-000000000001',
       lat, lng, 5, 'walking')
     from public.live_locations
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
       and user_id = '11111111-1111-1111-1111-111111111111' $$,
  'Ana can share again after arriving'
);

select is(
  (select arrived_at from public.live_locations
   where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
     and user_id = '11111111-1111-1111-1111-111111111111'),
  null,
  'Sharing again undoes the arrival'
);

-- As Luis, 501 m away ---------------------------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select throws_ok(
  $$ select public.mark_arrived('eeeeeeee-0000-0000-0000-000000000001') $$,
  '23514', null,
  'Luis cannot say he has arrived from 501 m away'
);

-- As Carla, a member who is not sharing ---------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
  true
);

select throws_ok(
  $$ select public.mark_arrived('eeeeeeee-0000-0000-0000-000000000001') $$,
  'P0002', null,
  'Carla cannot say she has arrived without sharing her location'
);

-- As Bea, not a member --------------------------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "33333333-3333-3333-3333-333333333333", "role": "authenticated"}',
  true
);

select throws_ok(
  $$ select public.mark_arrived('eeeeeeee-0000-0000-0000-000000000001') $$,
  'P0002', null,
  'Bea gets the same answer for an event she is not in'
);

select throws_ok(
  $$ select public.mark_arrived('eeeeeeee-0000-0000-0000-000000000099') $$,
  'P0002', null,
  'And for an event that does not exist'
);

reset role;

select is_empty(
  $$ select 1 from public.live_locations where arrived_at is not null $$,
  'No rejected call has marked anybody'
);

-- Privileges ------------------------------------------------------------------------------

select is(
  has_function_privilege('anon', 'public.mark_arrived(uuid)', 'execute'), false,
  'anon cannot execute mark_arrived()'
);

select is(
  has_function_privilege('authenticated', 'public.clear_arrival()', 'execute'), false,
  'Nobody can call the trigger function directly'
);

select is(
  has_function_privilege('authenticated',
    'private.distance_m(float8, float8, float8, float8)', 'execute'),
  false,
  'distance_m() is only for mark_arrived()'
);

select is(
  has_column_privilege('authenticated', 'public.live_locations', 'arrived_at', 'select'), true,
  'Members can read the mark'
);

select * from finish();

rollback;
