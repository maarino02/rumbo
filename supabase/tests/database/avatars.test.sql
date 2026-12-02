-- Tests for the avatars bucket: its settings, the policies on storage.objects and the
-- avatar_path constraint of profiles. Runs in one transaction that is rolled back.
--
-- Objects are inserted into storage.objects directly, as the Storage API does after
-- checking the file: the policies are the same. The size and type limits of the bucket
-- are applied by the Storage API itself, so they are not testable here.

begin;

create extension if not exists pgtap with schema extensions;

select plan(22);

-- Setup (as postgres) ---------------------------------------------------------------------

-- Storage blocks DELETE on its tables unless this setting is on, which is what the Storage
-- API does when it deletes a file. Set here for the whole transaction, as the API would;
-- the policies still decide which rows each user can delete.
select set_config('storage.allow_delete_query', 'true', true);

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}');

-- Luis already has a photo.
insert into storage.objects (bucket_id, name)
values ('avatars', '22222222-2222-2222-2222-222222222222/avatar');

-- Bucket ----------------------------------------------------------------------------------

select is(
  (select public from storage.buckets where id = 'avatars'),
  false,
  'The avatars bucket is private'
);

select is(
  (select file_size_limit from storage.buckets where id = 'avatars'),
  1048576::bigint,
  'Photos are limited to 1 MiB'
);

select is(
  (select allowed_mime_types from storage.buckets where id = 'avatars'),
  array['image/jpeg', 'image/png', 'image/webp'],
  'Only JPEG, PNG and WebP images are accepted'
);

select policies_are(
  'storage', 'objects',
  array[
    'Users can read their own and their co-members'' avatars',
    'Users can upload their own avatar',
    'Users can replace their own avatar',
    'Users can delete their own avatar'
  ],
  'storage.objects has exactly the avatar policies'
);

-- As Ana ----------------------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select lives_ok(
  $$ insert into storage.objects (bucket_id, name)
     values ('avatars', '11111111-1111-1111-1111-111111111111/avatar') $$,
  'Ana can upload her avatar'
);

select isnt_empty(
  $$ select 1 from storage.objects
     where bucket_id = 'avatars' and name = '11111111-1111-1111-1111-111111111111/avatar' $$,
  'Ana can read her avatar'
);

select throws_ok(
  $$ insert into storage.objects (bucket_id, name)
     values ('avatars', '22222222-2222-2222-2222-222222222222/avatar') $$,
  '42501', null,
  'Ana cannot upload an avatar for Luis'
);

select throws_ok(
  $$ insert into storage.objects (bucket_id, name)
     values ('avatars', '11111111-1111-1111-1111-111111111111/other.png') $$,
  '42501', null,
  'Ana cannot store other files in her folder'
);

select is_empty(
  $$ select 1 from storage.objects
     where name = '22222222-2222-2222-2222-222222222222/avatar' $$,
  'Ana cannot see the avatar of Luis'
);

select lives_ok(
  $$ update storage.objects set metadata = '{"size": 1}'
     where name = '11111111-1111-1111-1111-111111111111/avatar' $$,
  'Ana can replace her avatar'
);

select throws_ok(
  $$ update storage.objects set name = '22222222-2222-2222-2222-222222222222/avatar'
     where name = '11111111-1111-1111-1111-111111111111/avatar' $$,
  '42501', null,
  'Ana cannot move her avatar to the path of Luis'
);

-- Policies hide the rows of others: the statements run but change nothing.
update storage.objects set metadata = '{"hacked": true}'
where name = '22222222-2222-2222-2222-222222222222/avatar';
delete from storage.objects
where name = '22222222-2222-2222-2222-222222222222/avatar';

-- profiles.avatar_path

select lives_ok(
  $$ update public.profiles
     set avatar_path = '11111111-1111-1111-1111-111111111111/avatar'
     where id = '11111111-1111-1111-1111-111111111111' $$,
  'Ana can point her profile to her avatar'
);

select throws_ok(
  $$ update public.profiles
     set avatar_path = '22222222-2222-2222-2222-222222222222/avatar'
     where id = '11111111-1111-1111-1111-111111111111' $$,
  '23514', null,
  'Ana cannot point her profile to the avatar of Luis'
);

select throws_ok(
  $$ update public.profiles
     set avatar_path = 'https://example.com/photo.jpg'
     where id = '11111111-1111-1111-1111-111111111111' $$,
  '23514', null,
  'avatar_path cannot be an arbitrary value'
);

select lives_ok(
  $$ update public.profiles set avatar_path = null
     where id = '11111111-1111-1111-1111-111111111111' $$,
  'Ana can remove the photo from her profile'
);

select lives_ok(
  $$ delete from storage.objects
     where name = '11111111-1111-1111-1111-111111111111/avatar' $$,
  'Ana can delete her avatar'
);

select is_empty(
  $$ select 1 from storage.objects
     where name = '11111111-1111-1111-1111-111111111111/avatar' $$,
  'The avatar of Ana is gone'
);

-- As anon ---------------------------------------------------------------------------------

set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true);

select is_empty(
  $$ select 1 from storage.objects where bucket_id = 'avatars' $$,
  'anon cannot see any avatar'
);

select throws_ok(
  $$ insert into storage.objects (bucket_id, name)
     values ('avatars', '11111111-1111-1111-1111-111111111111/avatar') $$,
  '42501', null,
  'anon cannot upload avatars'
);

-- Back as postgres ------------------------------------------------------------------------

reset role;

select isnt_empty(
  $$ select 1 from storage.objects
     where name = '22222222-2222-2222-2222-222222222222/avatar' $$,
  'Ana could not delete the avatar of Luis'
);

select is(
  (select metadata from storage.objects
   where name = '22222222-2222-2222-2222-222222222222/avatar'),
  null,
  'Ana could not change the avatar of Luis'
);

delete from auth.users where id = '22222222-2222-2222-2222-222222222222';

select is_empty(
  $$ select 1 from public.profiles where id = '22222222-2222-2222-2222-222222222222' $$,
  'Deleting an account still deletes its profile with the new constraint'
);

select * from finish();

rollback;
