-- Tests for public.events and public.event_members: organizer trigger, invitation code,
-- constraints, Row-Level Security and privileges.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
--
-- Users are simulated as the Supabase API does: the role of the request plus the JWT
-- claims that auth.uid() reads.
--
-- Cast: Ana organizes "Cena", where Luis and Carla are attendees. Bea organizes "Cine"
-- and is not a member of "Cena".

begin;

create extension if not exists pgtap with schema extensions;

select plan(47);

-- Setup (as postgres) ---------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}'),
  ('33333333-3333-3333-3333-333333333333', 'bea@example.com', '{"display_name": "Bea"}'),
  ('44444444-4444-4444-4444-444444444444', 'carla@example.com', '{"display_name": "Carla"}');

-- postgres can set the id and the organizer, which the API roles cannot.
insert into public.events (id, organizer_id, title, starts_at, ends_at) values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Cena',
    '2027-01-15 19:00:00+00', '2027-01-15 21:00:00+00'),
  ('eeeeeeee-0000-0000-0000-000000000002', '33333333-3333-3333-3333-333333333333', 'Cine',
    null, null);

-- In phase 3 attendees join with join_event(); here they are inserted directly.
insert into public.event_members (event_id, user_id) values
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222'),
  ('eeeeeeee-0000-0000-0000-000000000001', '44444444-4444-4444-4444-444444444444');

-- Move updated_at to the past, so a later update can show that the trigger sets it.
alter table public.events disable trigger set_updated_at;
update public.events set updated_at = '2000-01-01 00:00:00+00'
where id = 'eeeeeeee-0000-0000-0000-000000000001';
alter table public.events enable trigger set_updated_at;

-- Structure and function privileges -------------------------------------------------------

select is(
  (select relrowsecurity from pg_class where oid = 'public.events'::regclass),
  true,
  'Row-Level Security is enabled on events'
);

select is(
  (select relrowsecurity from pg_class where oid = 'public.event_members'::regclass),
  true,
  'Row-Level Security is enabled on event_members'
);

select is(
  has_function_privilege('authenticated', 'public.add_organizer_as_member()', 'execute'),
  false,
  'authenticated cannot execute add_organizer_as_member()'
);

select is(
  has_function_privilege('anon', 'private.is_event_member(uuid)', 'execute'),
  false,
  'anon cannot execute is_event_member()'
);

select is(
  has_function_privilege('anon', 'public.new_invite_code()', 'execute'),
  false,
  'anon cannot execute new_invite_code()'
);

-- Organizer trigger and invitation code ---------------------------------------------------

select results_eq(
  $$ select user_id, role, rsvp from public.event_members
     where event_id = 'eeeeeeee-0000-0000-0000-000000000002' $$,
  $$ values ('33333333-3333-3333-3333-333333333333'::uuid, 'organizer', 'going') $$,
  'Creating an event adds its organizer as a member who is going'
);

select matches(
  (select invite_code from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001'),
  '^[A-Za-z0-9_-]{16}$',
  'The invitation code is 16 base64url characters'
);

select isnt(
  (select invite_code from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001'),
  (select invite_code from public.events where id = 'eeeeeeee-0000-0000-0000-000000000002'),
  'Each event gets its own invitation code'
);

-- As Ana, organizer of "Cena" -------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

-- What the app does to get the id of the new event: insert ... returning. It only works
-- because the read policy also lets the organizer through (see the migration).
select isnt_empty(
  $$ insert into public.events (title) values ('Cumpleaños') returning id $$,
  'Ana can create an event and get it back'
);

select is(
  (select organizer_id from public.events where title = 'Cumpleaños'),
  '11111111-1111-1111-1111-111111111111'::uuid,
  'The organizer of a new event is the user who creates it'
);

-- 42501 is insufficient_privilege: these columns are not granted.
select throws_ok(
  $$ insert into public.events (title, organizer_id)
     values ('Fake', '33333333-3333-3333-3333-333333333333') $$,
  '42501', null,
  'Ana cannot create an event in the name of another user'
);

select throws_ok(
  $$ insert into public.events (title, invite_code) values ('Fake', 'my-own-code') $$,
  '42501', null,
  'Ana cannot choose the invitation code'
);

select set_eq(
  $$ select title from public.events $$,
  array['Cena', 'Cumpleaños'],
  'Ana only sees the events she belongs to'
);

select set_eq(
  $$ select user_id from public.event_members
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  array[
    '11111111-1111-1111-1111-111111111111',
    '22222222-2222-2222-2222-222222222222',
    '44444444-4444-4444-4444-444444444444'
  ]::uuid[],
  'Ana sees every member of her event'
);

select is_empty(
  $$ select 1 from public.event_members
     where event_id = 'eeeeeeee-0000-0000-0000-000000000002' $$,
  'Ana cannot see the members of an event she does not belong to'
);

select isnt_empty(
  $$ update public.events set title = 'Cena de Navidad'
     where id = 'eeeeeeee-0000-0000-0000-000000000001' returning id $$,
  'Ana can update her event'
);

-- now() is the start time of the transaction, so this only passes if the trigger ran.
select is(
  (select updated_at from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001'),
  now(),
  'The trigger sets updated_at on every update'
);

select throws_ok(
  $$ update public.events set invite_code = 'my-own-code'
     where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  '42501', null,
  'Ana cannot change the invitation code directly'
);

select throws_ok(
  $$ update public.events set organizer_id = '22222222-2222-2222-2222-222222222222'
     where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  '42501', null,
  'Ana cannot hand her event over to another user'
);

-- 23514 is check_violation.
select throws_ok(
  $$ update public.events set title = ' Cena'
     where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  '23514', null,
  'A title starting with a space is rejected'
);

select throws_ok(
  $$ update public.events set title = repeat('a', 101)
     where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  '23514', null,
  'A title longer than 100 characters is rejected'
);

select throws_ok(
  $$ update public.events set description = ''
     where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  '23514', null,
  'An empty description is rejected (no description is NULL)'
);

select throws_ok(
  $$ update public.events set ends_at = null
     where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  '23514', null,
  'An event cannot have a start without an end'
);

select throws_ok(
  $$ update public.events set ends_at = starts_at
     where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  '23514', null,
  'An event must end after it starts'
);

select throws_ok(
  $$ update public.events set place_lat = 40.4
     where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  '23514', null,
  'A latitude without a longitude is rejected'
);

select throws_ok(
  $$ update public.events set place_lat = 91, place_lng = 0
     where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  '23514', null,
  'A latitude out of range is rejected'
);

select is_empty(
  $$ delete from public.event_members
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
       and user_id = '11111111-1111-1111-1111-111111111111'
     returning id $$,
  'The organizer cannot leave her own event'
);

select throws_ok(
  $$ update public.event_members set role = 'attendee'
     where user_id = '11111111-1111-1111-1111-111111111111' $$,
  '42501', null,
  'A member cannot change her role'
);

select throws_ok(
  $$ insert into public.event_members (event_id, user_id)
     values ('eeeeeeee-0000-0000-0000-000000000002', '11111111-1111-1111-1111-111111111111') $$,
  '42501', null,
  'Members cannot be added directly'
);

-- As Luis, attendee of "Cena" -------------------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select set_eq(
  $$ select title from public.events $$,
  array['Cena de Navidad'],
  'An attendee sees the events he belongs to'
);

select isnt_empty(
  $$ update public.event_members set rsvp = 'maybe'
     where user_id = '22222222-2222-2222-2222-222222222222' returning id $$,
  'An attendee can answer whether he is going'
);

select throws_ok(
  $$ update public.event_members set rsvp = 'yes'
     where user_id = '22222222-2222-2222-2222-222222222222' $$,
  '23514', null,
  'An unknown answer is rejected'
);

select is_empty(
  $$ update public.event_members set rsvp = 'not_going'
     where user_id = '44444444-4444-4444-4444-444444444444' returning id $$,
  'An attendee cannot answer for another member'
);

select is_empty(
  $$ update public.events set title = 'Hacked'
     where id = 'eeeeeeee-0000-0000-0000-000000000001' returning id $$,
  'An attendee cannot update the event'
);

select is_empty(
  $$ delete from public.events
     where id = 'eeeeeeee-0000-0000-0000-000000000001' returning id $$,
  'An attendee cannot delete the event'
);

select is_empty(
  $$ delete from public.event_members
     where user_id = '44444444-4444-4444-4444-444444444444' returning id $$,
  'An attendee cannot remove another attendee'
);

select isnt_empty(
  $$ delete from public.event_members
     where user_id = '22222222-2222-2222-2222-222222222222' returning id $$,
  'An attendee can leave the event'
);

select is_empty(
  $$ select 1 from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  'After leaving, the attendee no longer sees the event'
);

-- As Bea, who does not belong to "Cena" ---------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "33333333-3333-3333-3333-333333333333", "role": "authenticated"}',
  true
);

select is_empty(
  $$ select 1 from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  'A non-member cannot see the event'
);

select is_empty(
  $$ update public.events set title = 'Hacked'
     where id = 'eeeeeeee-0000-0000-0000-000000000001' returning id $$,
  'A non-member cannot update the event'
);

select is_empty(
  $$ delete from public.events
     where id = 'eeeeeeee-0000-0000-0000-000000000001' returning id $$,
  'A non-member cannot delete the event'
);

-- As Ana again ----------------------------------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select isnt_empty(
  $$ delete from public.event_members
     where user_id = '44444444-4444-4444-4444-444444444444' returning id $$,
  'The organizer can remove an attendee'
);

select isnt_empty(
  $$ delete from public.events
     where id = 'eeeeeeee-0000-0000-0000-000000000001' returning id $$,
  'The organizer can delete her event'
);

-- As an anonymous visitor -----------------------------------------------------------------

reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true);

select throws_ok(
  $$ select * from public.events $$,
  '42501', null,
  'anon cannot read events'
);

select throws_ok(
  $$ select * from public.event_members $$,
  '42501', null,
  'anon cannot read event_members'
);

-- Back as postgres ------------------------------------------------------------------------

reset role;

select is_empty(
  $$ select 1 from public.event_members
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  'Deleting an event deletes its members'
);

delete from auth.users where id = '33333333-3333-3333-3333-333333333333';

select is_empty(
  $$ select 1 from public.events where id = 'eeeeeeee-0000-0000-0000-000000000002' $$,
  'Deleting the account of an organizer deletes her events'
);

select * from finish();

rollback;
