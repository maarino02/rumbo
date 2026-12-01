-- Tests for public.profiles: sign-up trigger, constraints, Row-Level Security and privileges.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
--
-- Users are simulated the same way the Supabase API does it on every request: switch to
-- the database role of the request (anon or authenticated) and set the JWT claims that
-- auth.uid() reads.

begin;

create extension if not exists pgtap with schema extensions;

select plan(29);

-- Setup (as postgres) ---------------------------------------------------------------------

-- Inserting into auth.users is what Supabase Auth does on sign-up, so it fires the trigger.
insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com',
    '{"display_name": "  Ana  "}'),
  ('22222222-2222-2222-2222-222222222222', 'luis.perez@example.com',
    '{}'),
  ('33333333-3333-3333-3333-333333333333', 'bea@example.com',
    jsonb_build_object('display_name', E'\t Bea \n')),
  ('44444444-4444-4444-4444-444444444444', 'carla@example.com',
    '{"display_name": "   "}'),
  ('55555555-5555-5555-5555-555555555555', 'long@example.com',
    jsonb_build_object('display_name', repeat('a', 49) || ' b'));

-- Structure -------------------------------------------------------------------------------

select has_table('public', 'profiles', 'profiles exists');

select is(
  (select relrowsecurity from pg_class where oid = 'public.profiles'::regclass),
  true,
  'Row-Level Security is enabled on profiles'
);

-- Sign-up trigger -------------------------------------------------------------------------

select is(
  (select display_name from public.profiles where id = '11111111-1111-1111-1111-111111111111'),
  'Ana',
  'The trigger creates the profile with the name trimmed'
);

select is(
  (select display_name from public.profiles where id = '22222222-2222-2222-2222-222222222222'),
  'luis.perez',
  'Without a name, the part of the email before the @ is used'
);

select is(
  (select display_name from public.profiles where id = '33333333-3333-3333-3333-333333333333'),
  'Bea',
  'Tabs, line breaks and non-breaking spaces are trimmed'
);

select is(
  (select display_name from public.profiles where id = '44444444-4444-4444-4444-444444444444'),
  'carla',
  'A name made only of spaces falls back to the email'
);

select is(
  (select display_name from public.profiles where id = '55555555-5555-5555-5555-555555555555'),
  repeat('a', 49),
  'Long names are cut to 50 characters without a space at the end'
);

-- The trigger functions cannot be called through the API ---------------------------------

select is(
  has_function_privilege('authenticated', 'public.handle_new_user()', 'execute'),
  false,
  'authenticated cannot execute handle_new_user()'
);

select is(
  has_function_privilege('anon', 'public.handle_new_user()', 'execute'),
  false,
  'anon cannot execute handle_new_user()'
);

select is(
  has_function_privilege('authenticated', 'public.set_updated_at()', 'execute'),
  false,
  'authenticated cannot execute set_updated_at()'
);

-- Move updated_at to the past, so the update below can show that the trigger sets it. The
-- trigger is disabled for this update, or it would set updated_at back to now().
alter table public.profiles disable trigger set_updated_at;
update public.profiles
set updated_at = '2000-01-01 00:00:00+00'
where id = '11111111-1111-1111-1111-111111111111';
alter table public.profiles enable trigger set_updated_at;

-- As Ana (authenticated) ------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select is(
  (select array_agg(id) from public.profiles),
  array['11111111-1111-1111-1111-111111111111'::uuid],
  'Ana only sees her own profile'
);

select lives_ok(
  $$ update public.profiles set display_name = 'Ana G.'
     where id = '11111111-1111-1111-1111-111111111111' $$,
  'Ana can change her display name'
);

select is(
  (select display_name from public.profiles where id = '11111111-1111-1111-1111-111111111111'),
  'Ana G.',
  'The new display name is saved'
);

-- now() is the start time of the transaction, so this only passes if the trigger ran.
select is(
  (select updated_at from public.profiles where id = '11111111-1111-1111-1111-111111111111'),
  now(),
  'The trigger sets updated_at on every update'
);

-- RLS does not raise an error for rows you cannot see: the update matches no rows.
select is_empty(
  $$ update public.profiles set display_name = 'Hacked'
     where id = '22222222-2222-2222-2222-222222222222'
     returning id $$,
  'Ana cannot update the profile of another user'
);

-- 23514 is check_violation.
select throws_ok(
  $$ update public.profiles set display_name = '   '
     where id = '11111111-1111-1111-1111-111111111111' $$,
  '23514', null,
  'A name made only of spaces is rejected'
);

select throws_ok(
  $$ update public.profiles set display_name = ' Ana'
     where id = '11111111-1111-1111-1111-111111111111' $$,
  '23514', null,
  'A name starting with a space is rejected'
);

select throws_ok(
  $$ update public.profiles set display_name = E'Ana\n'
     where id = '11111111-1111-1111-1111-111111111111' $$,
  '23514', null,
  'A name ending with a line break is rejected'
);

select throws_ok(
  $$ update public.profiles set display_name = ''
     where id = '11111111-1111-1111-1111-111111111111' $$,
  '23514', null,
  'An empty name is rejected'
);

select throws_ok(
  $$ update public.profiles set display_name = repeat('a', 51)
     where id = '11111111-1111-1111-1111-111111111111' $$,
  '23514', null,
  'A name longer than 50 characters is rejected'
);

-- 42501 is insufficient_privilege: these columns and operations are not granted.
select throws_ok(
  $$ update public.profiles set id = gen_random_uuid()
     where id = '11111111-1111-1111-1111-111111111111' $$,
  '42501', null,
  'Ana cannot change her id'
);

select throws_ok(
  $$ update public.profiles set created_at = now()
     where id = '11111111-1111-1111-1111-111111111111' $$,
  '42501', null,
  'Ana cannot change created_at'
);

select throws_ok(
  $$ update public.profiles set updated_at = now()
     where id = '11111111-1111-1111-1111-111111111111' $$,
  '42501', null,
  'Ana cannot change updated_at'
);

select throws_ok(
  $$ insert into public.profiles (id, display_name)
     values ('11111111-1111-1111-1111-111111111111', 'Ana') $$,
  '42501', null,
  'Ana cannot insert profiles'
);

select throws_ok(
  $$ delete from public.profiles where id = '11111111-1111-1111-1111-111111111111' $$,
  '42501', null,
  'Ana cannot delete profiles'
);

-- As an anonymous visitor -----------------------------------------------------------------

reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true);

select throws_ok(
  $$ select * from public.profiles $$,
  '42501', null,
  'anon cannot read profiles'
);

select throws_ok(
  $$ update public.profiles set display_name = 'Hacked' $$,
  '42501', null,
  'anon cannot update profiles'
);

-- Back as postgres ------------------------------------------------------------------------

reset role;

select is(
  (select display_name from public.profiles where id = '22222222-2222-2222-2222-222222222222'),
  'luis.perez',
  'The profile of another user was not changed'
);

delete from auth.users where id = '22222222-2222-2222-2222-222222222222';

select is_empty(
  $$ select 1 from public.profiles where id = '22222222-2222-2222-2222-222222222222' $$,
  'Deleting the account deletes its profile'
);

select * from finish();

rollback;
