-- Tests for deleting an account (ADR-0011): the events it organized go to the member who
-- has been there longest, the ones nobody else was in are deleted, and the rest of its data
-- goes with the cascade.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
--
-- Cast: Ana organizes "Cena", where Luis joined before Carla; "Paseo", where Carla and Luis
-- joined at the same time; and "Solo", with nobody else. Bea organizes "Cine", with Ana and
-- Luis. Ana deletes her account.

begin;

create extension if not exists pgtap with schema extensions;

select plan(14);

-- Setup (as postgres) ---------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}'),
  ('33333333-3333-3333-3333-333333333333', 'bea@example.com', '{"display_name": "Bea"}'),
  ('44444444-4444-4444-4444-444444444444', 'carla@example.com', '{"display_name": "Carla"}');

insert into public.events (id, organizer_id, title) values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Cena'),
  ('eeeeeeee-0000-0000-0000-000000000002', '11111111-1111-1111-1111-111111111111', 'Paseo'),
  ('eeeeeeee-0000-0000-0000-000000000003', '11111111-1111-1111-1111-111111111111', 'Solo'),
  ('eeeeeeee-0000-0000-0000-000000000004', '33333333-3333-3333-3333-333333333333', 'Cine');

-- now() is the same during the whole transaction, so the order of joining is written by
-- hand. In "Paseo", Carla is inserted first: the tie is broken by the id, not by the order.
insert into public.event_members (event_id, user_id, joined_at) values
  ('eeeeeeee-0000-0000-0000-000000000001', '44444444-4444-4444-4444-444444444444',
    now() - interval '1 day'),
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222',
    now() - interval '2 days'),
  ('eeeeeeee-0000-0000-0000-000000000002', '44444444-4444-4444-4444-444444444444',
    now() - interval '1 day'),
  ('eeeeeeee-0000-0000-0000-000000000002', '22222222-2222-2222-2222-222222222222',
    now() - interval '1 day'),
  ('eeeeeeee-0000-0000-0000-000000000004', '11111111-1111-1111-1111-111111111111',
    now() - interval '1 day'),
  ('eeeeeeee-0000-0000-0000-000000000004', '22222222-2222-2222-2222-222222222222',
    now() - interval '1 day');

insert into public.messages (event_id, user_id, body) values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Hola'),
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222', 'Voy');

create view pg_temp.members as
select e.title, p.display_name as who, m.role
from public.event_members m
join public.events e on e.id = m.event_id
join public.profiles p on p.id = m.user_id;

create function pg_temp.organizer_of(event_title text) returns text language sql as $$
  select p.display_name
  from public.events e
  join public.profiles p on p.id = e.organizer_id
  where e.title = event_title;
$$;

-- Ana deletes her account, as the Auth admin API does ------------------------------------

select lives_ok(
  $$ delete from auth.users where id = '11111111-1111-1111-1111-111111111111' $$,
  'An account that organizes events can be deleted'
);

select is(
  (select count(*)::int from public.profiles
   where id = '11111111-1111-1111-1111-111111111111'),
  0,
  'Its profile is deleted'
);

-- Hand-over -------------------------------------------------------------------------------

select is(pg_temp.organizer_of('Cena'), 'Luis', 'The member who joined first organizes it');

select results_eq(
  $$ select who, role from pg_temp.members where title = 'Cena' order by who $$,
  $$ values ('Carla', 'attendee'), ('Luis', 'organizer') $$,
  'The new organizer gets the role, and the others keep theirs'
);

select is(
  pg_temp.organizer_of('Paseo'),
  'Luis',
  'Between members who joined at the same time, the lowest id organizes it'
);

select is(
  (select role from pg_temp.members where title = 'Paseo' and who = 'Carla'),
  'attendee',
  'The member who loses the tie stays an attendee'
);

select is(
  (select count(*)::int from public.events where title = 'Solo'),
  0,
  'An event with no other member is deleted'
);

select is(pg_temp.organizer_of('Cine'), 'Bea', 'An event of someone else keeps its organizer');

select results_eq(
  $$ select who from pg_temp.members where title = 'Cine' order by who $$,
  $$ values ('Bea'), ('Luis') $$,
  'The account leaves the events of others'
);

select is(
  (select count(*)::int from public.events e
   where (select count(*) from public.event_members m
          where m.event_id = e.id and m.role = 'organizer') <> 1
      or not exists (select 1 from public.event_members m
                     where m.event_id = e.id and m.user_id = e.organizer_id
                       and m.role = 'organizer')),
  0,
  'Every event has exactly one organizer, who is a member with that role'
);

-- The rest of its data --------------------------------------------------------------------

select results_eq(
  $$ select body from public.messages
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001' order by id $$,
  $$ values ('Voy') $$,
  'Its messages are deleted, and the others stay'
);

-- The new organizer -----------------------------------------------------------------------

select set_config('request.jwt.claims',
  json_build_object('sub', '22222222-2222-2222-2222-222222222222', 'role', 'authenticated')::text,
  true);
set local role authenticated;

update public.events set title = 'Cena del viernes'
where id = 'eeeeeeee-0000-0000-0000-000000000001';

reset role;

select is(
  (select title from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001'),
  'Cena del viernes',
  'The new organizer can edit the event'
);

-- Structure --------------------------------------------------------------------------------

select is(
  has_function_privilege('authenticated', 'public.hand_over_events()', 'execute'),
  false,
  'Nobody can call the trigger function directly'
);

select is(
  has_function_privilege('anon', 'public.hand_over_events()', 'execute'),
  false,
  'Not even signed out'
);

select * from finish();

rollback;
