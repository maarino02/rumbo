-- Tests for the invitation functions: event_preview(), join_event() and
-- regenerate_invite_code().
-- Everything runs in one transaction that is rolled back, so no data is left behind.
--
-- Cast: Ana organizes "Cena" (known code 'cena-code-000001'). Luis is invited and joins.
-- Bea organizes "Cine" and later gets the new link of "Cena".

begin;

create extension if not exists pgtap with schema extensions;

select plan(23);

-- Setup (as postgres) ---------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}'),
  ('33333333-3333-3333-3333-333333333333', 'bea@example.com', '{"display_name": "Bea"}');

-- postgres can choose the code, so the tests know it.
insert into public.events
  (id, organizer_id, title, description, starts_at, ends_at, place_name, invite_code)
values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Cena',
    'Trae postre', '2027-01-15 19:00:00+00', '2027-01-15 21:00:00+00', 'Casa de Ana',
    'cena-code-000001'),
  ('eeeeeeee-0000-0000-0000-000000000002', '33333333-3333-3333-3333-333333333333', 'Cine',
    null, null, null, null, 'cine-code-000002');

-- Function privileges ---------------------------------------------------------------------

select is(
  has_function_privilege('anon', 'public.event_preview(text)', 'execute'),
  false,
  'anon cannot execute event_preview()'
);

select is(
  has_function_privilege('anon', 'public.join_event(text)', 'execute'),
  false,
  'anon cannot execute join_event()'
);

select is(
  has_function_privilege('anon', 'public.regenerate_invite_code(uuid)', 'execute'),
  false,
  'anon cannot execute regenerate_invite_code()'
);

-- As Luis, invited to "Cena" --------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select results_eq(
  $$ select title, starts_at, ends_at, place_name, organizer_name, is_member
     from public.event_preview('cena-code-000001') $$,
  $$ values ('Cena', '2027-01-15 19:00:00+00'::timestamptz,
       '2027-01-15 21:00:00+00'::timestamptz, 'Casa de Ana', 'Ana', false) $$,
  'The preview shows the event and its organizer to a non-member'
);

select is_empty(
  $$ select 1 from public.event_preview('no-such-code-000') $$,
  'The preview of an unknown code is empty'
);

select is_empty(
  $$ select 1 from public.event_preview(null) $$,
  'The preview of a null code is empty'
);

select is_empty(
  $$ select 1 from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  'Before joining, Luis cannot read the event'
);

-- P0002 is no_data_found, the error the app turns into "invalid link".
select throws_ok(
  $$ select public.join_event('no-such-code-000') $$,
  'P0002', 'Invalid invitation code',
  'Joining with an unknown code fails'
);

select is(
  public.join_event('cena-code-000001'),
  'eeeeeeee-0000-0000-0000-000000000001'::uuid,
  'Joining returns the id of the event'
);

select results_eq(
  $$ select role, rsvp from public.event_members
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
       and user_id = '22222222-2222-2222-2222-222222222222' $$,
  $$ values ('attendee', null::text) $$,
  'Luis joins as an attendee who has not answered yet'
);

select isnt_empty(
  $$ select 1 from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  'After joining, Luis can read the event'
);

select is(
  (select is_member from public.event_preview('cena-code-000001')),
  true,
  'The preview tells a member that he already belongs to the event'
);

select is(
  public.join_event('cena-code-000001'),
  'eeeeeeee-0000-0000-0000-000000000001'::uuid,
  'Joining again returns the same id without an error'
);

select is(
  (select count(*)::int from public.event_members
   where event_id = 'eeeeeeee-0000-0000-0000-000000000001'
     and user_id = '22222222-2222-2222-2222-222222222222'),
  1,
  'Joining again does not duplicate the membership'
);

select throws_ok(
  $$ select public.regenerate_invite_code('eeeeeeee-0000-0000-0000-000000000001') $$,
  'P0002', 'Event not found',
  'An attendee cannot regenerate the code'
);

-- As Ana, organizer of "Cena" -------------------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select matches(
  public.regenerate_invite_code('eeeeeeee-0000-0000-0000-000000000001'),
  '^[A-Za-z0-9_-]{16}$',
  'The organizer gets a new random code'
);

select isnt(
  (select invite_code from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001'),
  'cena-code-000001',
  'The new code replaces the old one'
);

select is_empty(
  $$ select 1 from public.event_preview('cena-code-000001') $$,
  'The old code no longer shows the event'
);

-- Same error as an unknown event: it does not reveal that "Cine" exists.
select throws_ok(
  $$ select public.regenerate_invite_code('eeeeeeee-0000-0000-0000-000000000002') $$,
  'P0002', 'Event not found',
  'Ana cannot regenerate the code of an event she does not organize'
);

-- Keep the new code where Bea's part can read it (postgres can always read it).
reset role;
select set_config(
  'test.new_code',
  (select invite_code from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001'),
  true
);

-- As Bea, who gets the new link -----------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "33333333-3333-3333-3333-333333333333", "role": "authenticated"}',
  true
);

select throws_ok(
  $$ select public.join_event('cena-code-000001') $$,
  'P0002', 'Invalid invitation code',
  'The old link no longer works'
);

select is(
  public.join_event(current_setting('test.new_code')),
  'eeeeeeee-0000-0000-0000-000000000001'::uuid,
  'The new link works'
);

-- As an anonymous visitor -----------------------------------------------------------------

reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true);

-- 42501 is insufficient_privilege.
select throws_ok(
  $$ select * from public.event_preview('cine-code-000002') $$,
  '42501', null,
  'anon cannot preview an invitation'
);

select throws_ok(
  $$ select public.join_event('cine-code-000002') $$,
  '42501', null,
  'anon cannot join an event'
);

reset role;

select * from finish();

rollback;
