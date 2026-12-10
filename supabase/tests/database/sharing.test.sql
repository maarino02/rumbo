-- Tests for what members of an event can see of each other: profiles and profile photos.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
--
-- Cast: Ana organizes "Cena" with Luis. Bea organizes "Cine" with Carla. Nobody belongs
-- to both events.

begin;

create extension if not exists pgtap with schema extensions;

select plan(16);

-- Setup (as postgres) ---------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}'),
  ('33333333-3333-3333-3333-333333333333', 'bea@example.com', '{"display_name": "Bea"}'),
  ('44444444-4444-4444-4444-444444444444', 'carla@example.com', '{"display_name": "Carla"}');

insert into public.events (id, organizer_id, title) values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Cena'),
  ('eeeeeeee-0000-0000-0000-000000000002', '33333333-3333-3333-3333-333333333333', 'Cine');

insert into public.event_members (event_id, user_id) values
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222'),
  ('eeeeeeee-0000-0000-0000-000000000002', '44444444-4444-4444-4444-444444444444');

-- Luis and Bea have a photo. The last object does not follow the '<uuid>/avatar' format
-- (users cannot upload it, but the Storage API with the secret key could): reading the
-- bucket must not fail on it.
insert into storage.objects (bucket_id, name) values
  ('avatars', '22222222-2222-2222-2222-222222222222/avatar'),
  ('avatars', '33333333-3333-3333-3333-333333333333/avatar'),
  ('avatars', 'not-a-uuid/avatar');

-- Structure -------------------------------------------------------------------------------

select is(
  has_function_privilege('anon', 'private.shares_event_with(uuid)', 'execute'),
  false,
  'anon cannot execute shares_event_with()'
);

select policies_are(
  'public', 'profiles',
  array[
    'Users can read their own and their co-members'' profiles',
    'Users can update their own profile'
  ],
  'profiles has a single read policy'
);

-- As Ana, organizer of "Cena" -------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select is(
  private.shares_event_with('22222222-2222-2222-2222-222222222222'),
  true,
  'Ana shares an event with Luis'
);

select is(
  private.shares_event_with('33333333-3333-3333-3333-333333333333'),
  false,
  'Ana does not share an event with Bea'
);

select set_eq(
  $$ select display_name from public.profiles $$,
  array['Ana', 'Luis'],
  'Ana sees her own profile and the profiles of her event members only'
);

-- Also shows that the object with an unexpected name does not break the query.
select set_eq(
  $$ select name from storage.objects where bucket_id = 'avatars' $$,
  array['22222222-2222-2222-2222-222222222222/avatar'],
  'Ana sees the photos of her event members only'
);

select is_empty(
  $$ update public.profiles set display_name = 'Hacked'
     where id = '22222222-2222-2222-2222-222222222222' returning id $$,
  'Seeing a profile does not allow changing it'
);

select is_empty(
  $$ update storage.objects set metadata = '{}'
     where bucket_id = 'avatars' and name = '22222222-2222-2222-2222-222222222222/avatar'
     returning id $$,
  'Seeing a photo does not allow replacing it'
);

-- As Luis, attendee of "Cena" -------------------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select set_eq(
  $$ select display_name from public.profiles $$,
  array['Ana', 'Luis'],
  'An attendee sees the organizer''s profile'
);

select isnt_empty(
  $$ delete from public.event_members
     where user_id = '22222222-2222-2222-2222-222222222222' returning id $$,
  'Luis leaves "Cena"'
);

select set_eq(
  $$ select display_name from public.profiles $$,
  array['Luis'],
  'After leaving, Luis only sees his own profile'
);

select set_eq(
  $$ select name from storage.objects where bucket_id = 'avatars' $$,
  array['22222222-2222-2222-2222-222222222222/avatar'],
  'After leaving, Luis only sees his own photo'
);

-- As Ana again ----------------------------------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select is_empty(
  $$ select 1 from public.profiles where id = '22222222-2222-2222-2222-222222222222' $$,
  'Once Luis leaves, Ana no longer sees his profile'
);

select is_empty(
  $$ select 1 from storage.objects
     where bucket_id = 'avatars' and name = '22222222-2222-2222-2222-222222222222/avatar' $$,
  'Once Luis leaves, Ana no longer sees his photo'
);

-- As Carla, attendee of "Cine" ------------------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
  true
);

select set_eq(
  $$ select display_name from public.profiles $$,
  array['Bea', 'Carla'],
  'Carla sees the members of her own event only'
);

select set_eq(
  $$ select name from storage.objects where bucket_id = 'avatars' $$,
  array['33333333-3333-3333-3333-333333333333/avatar'],
  'Carla sees the photo of the organizer of her event'
);

reset role;

select * from finish();

rollback;
