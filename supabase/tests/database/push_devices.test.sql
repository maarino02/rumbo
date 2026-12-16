-- Tests for public.push_devices: registering a device, a device that changes hands, who
-- can read and delete devices, and the privileges.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
--
-- Cast: Ana has a phone and a browser registered since yesterday. Bea has a browser.

begin;

create extension if not exists pgtap with schema extensions;

select plan(25);

-- Setup (as postgres) ---------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('33333333-3333-3333-3333-333333333333', 'bea@example.com', '{"display_name": "Bea"}');

insert into public.push_devices (installation_id, user_id, platform, updated_at) values
  ('ana-phone', '11111111-1111-1111-1111-111111111111', 'android', now() - interval '1 day'),
  ('ana-browser', '11111111-1111-1111-1111-111111111111', 'web', now() - interval '1 day'),
  ('bea-browser', '33333333-3333-3333-3333-333333333333', 'web', now() - interval '1 day');

-- As Ana ----------------------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select results_eq(
  $$ select installation_id from public.push_devices order by installation_id $$,
  $$ values ('ana-browser'), ('ana-phone') $$,
  'Ana only sees her own devices'
);

select lives_ok(
  $$ select public.register_device('ana-tablet', 'android') $$,
  'Ana can register a new device'
);

select results_eq(
  $$ select user_id, platform from public.push_devices where installation_id = 'ana-tablet' $$,
  $$ values ('11111111-1111-1111-1111-111111111111'::uuid, 'android') $$,
  'The new device belongs to her'
);

select lives_ok(
  $$ select public.register_device('ana-phone', 'android') $$,
  'Registering the same device again is not an error'
);

select results_eq(
  $$ select updated_at from public.push_devices where installation_id = 'ana-phone' $$,
  $$ values (now()) $$,
  'It keeps one row and refreshes its date'
);

select throws_ok(
  $$ select public.register_device('ana-iphone', 'ios') $$,
  '23514', null,
  'iOS devices are rejected: they have no push'
);

select throws_ok(
  $$ select public.register_device('', 'web') $$,
  '23514', null,
  'An empty installation id is rejected'
);

select throws_ok(
  $$ select public.register_device(repeat('x', 201), 'web') $$,
  '23514', null,
  'An installation id that is too long is rejected'
);

-- 23502 is not_null_violation.
select throws_ok(
  $$ select public.register_device(null, 'web') $$,
  '23502', null,
  'A device without an installation id is rejected'
);

-- 42501 is insufficient_privilege.
select throws_ok(
  $$ insert into public.push_devices (installation_id, user_id, platform)
     values ('fake', '33333333-3333-3333-3333-333333333333', 'web') $$,
  '42501', null,
  'Nobody can insert devices directly, for example to send a push to someone else'
);

select throws_ok(
  $$ update public.push_devices set user_id = '33333333-3333-3333-3333-333333333333'
     where installation_id = 'ana-phone' $$,
  '42501', null,
  'Nor update them, not even their own'
);

-- A WHERE clause that names the row of Bea: the policy filters it out, without an error.
select is_empty(
  $$ delete from public.push_devices where installation_id = 'bea-browser' returning 1 $$,
  'Ana cannot delete the device of Bea'
);

select results_eq(
  $$ delete from public.push_devices where installation_id = 'ana-browser'
     returning installation_id $$,
  $$ values ('ana-browser') $$,
  'Ana can delete her own device, as signing out does'
);

-- As Bea, on the phone where Ana signed out without a connection --------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "33333333-3333-3333-3333-333333333333", "role": "authenticated"}',
  true
);

select results_eq(
  $$ select installation_id from public.push_devices $$,
  $$ values ('bea-browser') $$,
  'Bea still has her device, and sees no other'
);

select lives_ok(
  $$ select public.register_device('ana-phone', 'android') $$,
  'Bea can register a phone that Ana had registered'
);

select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select is_empty(
  $$ select 1 from public.push_devices where installation_id = 'ana-phone' $$,
  'The phone is no longer a device of Ana'
);

-- Without a WHERE clause only the delete policy applies: with one, the read policy would
-- already hide the devices of Bea, even if the delete policy let them through.
select lives_ok(
  $$ delete from public.push_devices $$,
  'Ana can delete all her devices at once'
);

reset role;

select results_eq(
  $$ select installation_id, user_id from public.push_devices
     where installation_id like 'ana-%' or installation_id like 'bea-%'
     order by installation_id $$,
  $$ values
       ('ana-phone', '33333333-3333-3333-3333-333333333333'::uuid),
       ('bea-browser', '33333333-3333-3333-3333-333333333333'::uuid) $$,
  'Only hers: Bea keeps her browser and the phone, which has changed hands'
);

-- Deleting an account ---------------------------------------------------------------------

insert into public.push_devices (installation_id, user_id, platform)
values ('ana-tablet', '11111111-1111-1111-1111-111111111111', 'android');

delete from auth.users where id = '33333333-3333-3333-3333-333333333333';

select results_eq(
  $$ select installation_id from public.push_devices
     where user_id in ('11111111-1111-1111-1111-111111111111',
       '33333333-3333-3333-3333-333333333333') $$,
  $$ values ('ana-tablet') $$,
  'Deleting an account deletes its devices and no others'
);

-- Privileges ------------------------------------------------------------------------------

set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true);

select throws_ok(
  $$ select 1 from public.push_devices $$,
  '42501', null,
  'Without a session nobody can read devices'
);

select throws_ok(
  $$ select public.register_device('anon-phone', 'android') $$,
  '42501', null,
  'Nor register one'
);

reset role;

select table_privs_are(
  'public', 'push_devices', 'authenticated', array['SELECT', 'DELETE'],
  'Signed-in users can only read and delete'
);

select table_privs_are(
  'public', 'push_devices', 'anon', array[]::text[],
  'anon has no privileges on the table'
);

select policies_are(
  'public', 'push_devices',
  array['Users can read their own devices', 'Users can delete their own devices'],
  'There are no other policies'
);

select is(
  (select relrowsecurity from pg_class where oid = 'public.push_devices'::regclass), true,
  'Row-Level Security is enabled'
);

select * from finish();

rollback;
