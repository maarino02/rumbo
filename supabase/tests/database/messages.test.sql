-- Tests for public.messages: who can read, write and delete messages, what happens to
-- those of someone who leaves, the limit of messages per minute, and the privileges.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
-- now() does not move inside a transaction: older messages are created with their time.
--
-- Cast: Ana organizes "Cena", with Luis (answered "not going"), Carla and Eva. Dani wrote
-- in it and was removed. Bea is not a member. Ana also organizes "Pasada", which ended two
-- days ago, with Carla.

begin;

create extension if not exists pgtap with schema extensions;

select plan(29);

-- Setup (as postgres) ---------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}'),
  ('33333333-3333-3333-3333-333333333333', 'bea@example.com', '{"display_name": "Bea"}'),
  ('44444444-4444-4444-4444-444444444444', 'carla@example.com', '{"display_name": "Carla"}'),
  ('55555555-5555-5555-5555-555555555555', 'dani@example.com', '{"display_name": "Dani"}'),
  ('66666666-6666-6666-6666-666666666666', 'eva@example.com', '{"display_name": "Eva"}');

insert into public.events (id, organizer_id, title, starts_at, ends_at) values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Cena',
    now() + interval '1 day', now() + interval '1 day 2 hours'),
  ('eeeeeeee-0000-0000-0000-000000000002', '11111111-1111-1111-1111-111111111111', 'Pasada',
    now() - interval '2 days 2 hours', now() - interval '2 days');

insert into public.event_members (event_id, user_id, rsvp) values
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222', 'not_going'),
  ('eeeeeeee-0000-0000-0000-000000000001', '44444444-4444-4444-4444-444444444444', 'going'),
  ('eeeeeeee-0000-0000-0000-000000000001', '55555555-5555-5555-5555-555555555555', 'going'),
  ('eeeeeeee-0000-0000-0000-000000000001', '66666666-6666-6666-6666-666666666666', null),
  ('eeeeeeee-0000-0000-0000-000000000002', '44444444-4444-4444-4444-444444444444', 'going'),
  ('eeeeeeee-0000-0000-0000-000000000002', '66666666-6666-6666-6666-666666666666', 'going');

insert into public.messages (event_id, user_id, body, created_at) values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Hola', now() - interval '1 hour'),
  ('eeeeeeee-0000-0000-0000-000000000001', '55555555-5555-5555-5555-555555555555', 'Llevo postre', now() - interval '50 minutes');

delete from public.event_members
where event_id = 'eeeeeeee-0000-0000-0000-000000000001' and user_id = '55555555-5555-5555-5555-555555555555';

-- As Carla, attendee ----------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
  true
);

select lives_ok(
  $$ insert into public.messages (event_id, body) values ('eeeeeeee-0000-0000-0000-000000000001', 'Llego tarde') $$,
  'A member can write'
);

select results_eq(
  $$ select user_id, created_at from public.messages where body = 'Llego tarde' $$,
  $$ values ('44444444-4444-4444-4444-444444444444'::uuid, now()) $$,
  'The server sets the author and the time'
);

select results_eq(
  $$ select body from public.messages
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001' order by id $$,
  array['Hola', 'Llevo postre', 'Llego tarde'],
  'A member reads the whole chat in order, also what someone who left wrote'
);

select lives_ok(
  $$ insert into public.messages (event_id, body) values ('eeeeeeee-0000-0000-0000-000000000002', 'Os paso las fotos') $$,
  'A member can write after the event has ended'
);

-- 42501 is insufficient_privilege: a policy rejects the row, or a column is not granted.
select throws_ok(
  $$ insert into public.messages (event_id, user_id, body)
     values ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Pago yo') $$,
  '42501',
  null,
  'Nobody can write as someone else'
);

select throws_ok(
  $$ insert into public.messages (event_id, body, created_at)
     values ('eeeeeeee-0000-0000-0000-000000000001', 'Ayer', now() - interval '1 day') $$,
  '42501',
  null,
  'The time of a message cannot be chosen'
);

-- 23514 is check_violation.
select throws_ok(
  $$ insert into public.messages (event_id, body) values ('eeeeeeee-0000-0000-0000-000000000001', '') $$, '23514', null, 'An empty message is rejected'
);

select throws_ok(
  $$ insert into public.messages (event_id, body) values ('eeeeeeee-0000-0000-0000-000000000001', E' \n\t ') $$, '23514', null, 'A blank message is rejected'
);

select throws_ok(
  $$ insert into public.messages (event_id, body) values ('eeeeeeee-0000-0000-0000-000000000001', repeat('a', 1001)) $$, '23514', null, 'A message of 1001 characters is rejected'
);

select lives_ok(
  $$ insert into public.messages (event_id, body) values ('eeeeeeee-0000-0000-0000-000000000001', repeat('ñ', 1000)) $$, 'A message of 1000 characters is accepted'
);

select throws_ok(
  $$ update public.messages set body = 'Llego pronto' where body = 'Llego tarde' $$,
  '42501',
  null,
  'Messages cannot be edited, not even by their author'
);

delete from public.messages where body in ('Hola', 'Llevo postre');

select is(
  (select count(*)::int from public.messages where body in ('Hola', 'Llevo postre')),
  2,
  'Nobody can delete the messages of others'
);

delete from public.messages where body like 'ñ%';

select is_empty(
  $$ select 1 from public.messages where body like 'ñ%' $$,
  'A member can delete their own message'
);

-- As Ana, organizer -----------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

delete from public.messages where body = 'Llego tarde';

select isnt_empty(
  $$ select 1 from public.messages where body = 'Llego tarde' $$,
  'Not even the organizer can delete the messages of others'
);

-- As Luis, who is not going ---------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select lives_ok(
  $$ insert into public.messages (event_id, body) values ('eeeeeeee-0000-0000-0000-000000000001', 'Pasadlo bien') $$,
  'A member who is not going can write'
);

select is_empty(
  $$ select 1 from public.messages where event_id = 'eeeeeeee-0000-0000-0000-000000000002' $$,
  'A member of one event does not read the chat of another'
);

-- As Bea, not a member --------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "33333333-3333-3333-3333-333333333333", "role": "authenticated"}',
  true
);

select is_empty(
  $$ select 1 from public.messages $$,
  'Someone who is not a member reads nothing'
);

select throws_ok(
  $$ insert into public.messages (event_id, body) values ('eeeeeeee-0000-0000-0000-000000000001', 'Hola') $$,
  '42501',
  null,
  'Someone who is not a member cannot write'
);

-- As Dani, who was removed ----------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "55555555-5555-5555-5555-555555555555", "role": "authenticated"}',
  true
);

select is_empty(
  $$ select 1 from public.messages $$,
  'Someone who left reads nothing, not even their own messages'
);

select throws_ok(
  $$ insert into public.messages (event_id, body) values ('eeeeeeee-0000-0000-0000-000000000001', 'Sigo aquí') $$,
  '42501',
  null,
  'Someone who left cannot write'
);

-- Without WHERE or RETURNING, only the delete policy decides, not the read one.
delete from public.messages;

reset role;

select isnt_empty(
  $$ select 1 from public.messages where body = 'Llevo postre' $$,
  'Someone who left cannot delete their messages'
);

-- The limit of messages per minute --------------------------------------------------------

-- Eva wrote 19 messages in the last minute, 10 of them in "Pasada", which she then left,
-- and 5 more exactly a minute ago, which no longer count.
insert into public.messages (event_id, user_id, body, created_at)
select
  case when n <= 10 then 'eeeeeeee-0000-0000-0000-000000000002'::uuid
    else 'eeeeeeee-0000-0000-0000-000000000001'::uuid end,
  '66666666-6666-6666-6666-666666666666',
  'Mensaje ' || n,
  now() - case when n <= 19 then interval '59 seconds' else interval '1 minute' end
from generate_series(24, 1, -1) n;

delete from public.event_members
where event_id = 'eeeeeeee-0000-0000-0000-000000000002' and user_id = '66666666-6666-6666-6666-666666666666';

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "66666666-6666-6666-6666-666666666666", "role": "authenticated"}',
  true
);

select lives_ok(
  $$ insert into public.messages (event_id, body) values ('eeeeeeee-0000-0000-0000-000000000001', 'El 20') $$,
  'The message number 20 in a minute is accepted'
);

select throws_ok(
  $$ insert into public.messages (event_id, body) values ('eeeeeeee-0000-0000-0000-000000000001', 'El 21') $$,
  'PT429',
  'Too many messages in the last minute',
  'The number 21 is rejected, counting also those in events they have left'
);

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select throws_ok(
  $$ insert into public.messages (event_id, body)
     select 'eeeeeeee-0000-0000-0000-000000000001', 'Lote ' || n from generate_series(1, 20) n $$,
  'PT429',
  null,
  'Many messages in one request do not skip the limit'
);

select lives_ok(
  $$ insert into public.messages (event_id, body)
     select 'eeeeeeee-0000-0000-0000-000000000001', 'Lote ' || n from generate_series(1, 19) n $$,
  'The limit of one user does not depend on what others write'
);

-- Privileges and cascades -----------------------------------------------------------------

set local role anon;
select throws_ok(
  $$ select 1 from public.messages $$,
  '42501',
  null,
  'Without signing in, there is no access'
);

reset role;

select is(
  (
    select string_agg(a.attname, ', ' order by a.attnum)
    from pg_catalog.pg_attribute a
    where a.attrelid = 'public.messages'::regclass and a.attnum > 0
      and has_column_privilege('authenticated', a.attrelid, a.attnum, 'INSERT')
  ),
  'event_id, body',
  'Only the event and the text can be written'
);

delete from auth.users where id = '55555555-5555-5555-5555-555555555555';

select is_empty(
  $$ select 1 from public.messages where body = 'Llevo postre' $$,
  'Deleting an account deletes its messages'
);

delete from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001';

select is_empty(
  $$ select 1 from public.messages where event_id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  'Deleting an event deletes its chat'
);

select * from finish();

rollback;
