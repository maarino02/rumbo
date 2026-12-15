-- Tests for events without an end time: the length the CHECK demands, who can write
-- open_ended, polls with open-ended dates, the invitation and the location window.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
--
-- Cast: Ana organizes every event. Luis is only invited.

begin;

create extension if not exists pgtap with schema extensions;

select plan(24);

-- Setup (as postgres) ---------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}');

insert into public.events (id, organizer_id, title, invite_code, starts_at, ends_at, open_ended)
values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Fiesta', 'fiesta-code-0001',
    '2027-01-15 19:00:00+00', '2027-01-16 03:00:00+00', true),
  ('eeeeeeee-0000-0000-0000-000000000002', '11111111-1111-1111-1111-111111111111', 'Sin fecha', 'sin-fecha-code-1',
    null, null, false),
  -- Started 8 h 59 min ago: the last minute of its location window.
  ('eeeeeeee-0000-0000-0000-000000000003', '11111111-1111-1111-1111-111111111111', 'Casi cerrada', 'casi-code-000001',
    now() - interval '539 minutes', now() - interval '59 minutes', true),
  -- Started 9 h ago: its window has just closed.
  ('eeeeeeee-0000-0000-0000-000000000004', '11111111-1111-1111-1111-111111111111', 'Cerrada', 'cerrada-code-001',
    now() - interval '9 hours', now() - interval '1 hour', true),
  -- 8 hours long with an end time, and a date poll open. The app does not allow both.
  ('eeeeeeee-0000-0000-0000-000000000005', '11111111-1111-1111-1111-111111111111', 'En votación', 'votacion-code-01',
    '2027-01-15 19:00:00+00', '2027-01-16 03:00:00+00', false);

insert into public.events (id, organizer_id, title) values
  ('eeeeeeee-0000-0000-0000-000000000010', '11111111-1111-1111-1111-111111111111', 'Otra sin fecha');

-- Four events, one for each change a poll can make: from an end time or none, to an end
-- time or none.
insert into public.events (id, organizer_id, title, starts_at, ends_at, open_ended) values
  ('eeeeeeee-0000-0000-0000-000000000006', '11111111-1111-1111-1111-111111111111', 'Con a con',
    '2027-01-15 19:00:00+00', '2027-01-15 21:00:00+00', false),
  ('eeeeeeee-0000-0000-0000-000000000007', '11111111-1111-1111-1111-111111111111', 'Con a sin',
    '2027-01-15 19:00:00+00', '2027-01-15 21:00:00+00', false),
  ('eeeeeeee-0000-0000-0000-000000000008', '11111111-1111-1111-1111-111111111111', 'Sin a con',
    '2027-01-15 19:00:00+00', '2027-01-16 03:00:00+00', true),
  ('eeeeeeee-0000-0000-0000-000000000009', '11111111-1111-1111-1111-111111111111', 'Sin a sin',
    '2027-01-15 19:00:00+00', '2027-01-16 03:00:00+00', true);

insert into public.polls (id, event_id, kind, closes_at) values
  ('aaaaaaaa-0000-0000-0000-000000000005', 'eeeeeeee-0000-0000-0000-000000000005', 'date', now() + interval '1 day'),
  ('aaaaaaaa-0000-0000-0000-000000000006', 'eeeeeeee-0000-0000-0000-000000000006', 'date', now() + interval '1 day'),
  ('aaaaaaaa-0000-0000-0000-000000000007', 'eeeeeeee-0000-0000-0000-000000000007', 'date', now() + interval '1 day'),
  ('aaaaaaaa-0000-0000-0000-000000000008', 'eeeeeeee-0000-0000-0000-000000000008', 'date', now() + interval '1 day'),
  ('aaaaaaaa-0000-0000-0000-000000000009', 'eeeeeeee-0000-0000-0000-000000000009', 'date', now() + interval '1 day');

insert into public.poll_options (id, poll_id, kind, position, starts_at, ends_at, open_ended)
values
  ('bbbbbbbb-0000-0000-0000-000000000061', 'aaaaaaaa-0000-0000-0000-000000000006', 'date', 1,
    '2027-02-01 19:00:00+00', '2027-02-01 21:00:00+00', false),
  ('bbbbbbbb-0000-0000-0000-000000000071', 'aaaaaaaa-0000-0000-0000-000000000007', 'date', 1,
    '2027-02-01 19:00:00+00', '2027-02-02 03:00:00+00', true),
  ('bbbbbbbb-0000-0000-0000-000000000081', 'aaaaaaaa-0000-0000-0000-000000000008', 'date', 1,
    '2027-02-01 19:00:00+00', '2027-02-01 21:00:00+00', false),
  ('bbbbbbbb-0000-0000-0000-000000000091', 'aaaaaaaa-0000-0000-0000-000000000009', 'date', 1,
    '2027-02-01 19:00:00+00', '2027-02-02 03:00:00+00', true);

insert into public.poll_votes (option_id, user_id) values
  ('bbbbbbbb-0000-0000-0000-000000000061', '11111111-1111-1111-1111-111111111111'),
  ('bbbbbbbb-0000-0000-0000-000000000071', '11111111-1111-1111-1111-111111111111'),
  ('bbbbbbbb-0000-0000-0000-000000000081', '11111111-1111-1111-1111-111111111111'),
  ('bbbbbbbb-0000-0000-0000-000000000091', '11111111-1111-1111-1111-111111111111');

-- Closing a poll --------------------------------------------------------------------------

select private.close_poll(id) from public.polls where id <> 'aaaaaaaa-0000-0000-0000-000000000005';

select results_eq(
  $$ select title, starts_at, ends_at, open_ended from public.events
     where id in ('eeeeeeee-0000-0000-0000-000000000006', 'eeeeeeee-0000-0000-0000-000000000007',
       'eeeeeeee-0000-0000-0000-000000000008', 'eeeeeeee-0000-0000-0000-000000000009') order by title $$,
  $$ values
    ('Con a con', '2027-02-01 19:00:00+00'::timestamptz, '2027-02-01 21:00:00+00'::timestamptz, false),
    ('Con a sin', '2027-02-01 19:00:00+00'::timestamptz, '2027-02-02 03:00:00+00'::timestamptz, true),
    ('Sin a con', '2027-02-01 19:00:00+00'::timestamptz, '2027-02-01 21:00:00+00'::timestamptz, false),
    ('Sin a sin', '2027-02-01 19:00:00+00'::timestamptz, '2027-02-02 03:00:00+00'::timestamptz, true) $$,
  'The winner decides whether the event has an end time, whatever it had before'
);

-- The location window ---------------------------------------------------------------------

select is(
  private.location_window_open('eeeeeeee-0000-0000-0000-000000000003'),
  true,
  'The window is open until 9 hours after the start'
);

select is(
  private.location_window_open('eeeeeeee-0000-0000-0000-000000000004'),
  false,
  'The window is closed 9 hours after the start'
);

-- As Ana ----------------------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
  true
);

select lives_ok(
  $$ insert into public.events (title, starts_at, ends_at, open_ended)
     values ('Nueva', '2027-03-01 19:00:00+00', '2027-03-02 03:00:00+00', true) $$,
  'Ana can create an event without an end time'
);

select lives_ok(
  $$ insert into public.events (title, starts_at, ends_at)
     values ('De siempre', '2027-03-01 19:00:00+00', '2027-03-01 21:00:00+00') $$,
  'open_ended can be left out, as an app that does not know it does'
);

select is(
  (select open_ended from public.events where title = 'De siempre'),
  false,
  'By default an event has an end time'
);

select throws_ok(
  $$ insert into public.events (title, starts_at, ends_at, open_ended)
     values ('Larga', '2027-03-01 19:00:00+00', '2027-03-02 03:00:01+00', true) $$,
  '23514', null,
  'An event without an end time cannot last longer than 8 hours'
);

select throws_ok(
  $$ insert into public.events (title, starts_at, ends_at, open_ended)
     values ('Corta', '2027-03-01 19:00:00+00', '2027-03-01 21:00:00+00', true) $$,
  '23514', null,
  'Nor less'
);

select throws_ok(
  $$ insert into public.events (title, open_ended) values ('Sin nada', true) $$,
  '23514', null,
  'An event without dates cannot be open ended'
);

select throws_ok(
  $$ update public.events set starts_at = '2027-01-15 20:00:00+00'
     where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  '23514', null,
  'Moving only the start of an event without an end time is rejected'
);

select lives_ok(
  $$ update public.events
     set starts_at = '2027-01-15 20:00:00+00', ends_at = '2027-01-16 04:00:00+00'
     where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  'Both dates can move together'
);

select lives_ok(
  $$ update public.events set ends_at = '2027-01-15 23:00:00+00', open_ended = false
     where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  'Ana can give the event an end time'
);

select lives_ok(
  $$ update public.events set ends_at = '2027-01-16 04:00:00+00', open_ended = true
     where id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  'And take it away again'
);

-- The dates stay the same: only open_ended changes.
select throws_ok(
  $$ update public.events set open_ended = true
     where id = 'eeeeeeee-0000-0000-0000-000000000005' $$,
  '23514', 'The date of this event is being decided by a poll',
  'open_ended cannot change while a date poll is open'
);

-- Polls.
select lives_ok(
  $$ select public.create_poll('eeeeeeee-0000-0000-0000-000000000002', 'date',
       now() + interval '1 day', '[
         {"starts_at": "2027-02-01T19:00:00Z", "ends_at": "2027-02-02T03:00:00Z", "open_ended": true},
         {"starts_at": "2027-02-02T19:00:00Z", "ends_at": "2027-02-02T21:00:00Z", "open_ended": false},
         {"starts_at": "2027-02-03T19:00:00Z", "ends_at": "2027-02-03T21:00:00Z"}
       ]') $$,
  'A poll can mix dates with and without an end time'
);

select results_eq(
  $$ select o.position::int, o.open_ended from public.poll_options o
     join public.polls p on p.id = o.poll_id
     where p.event_id = 'eeeeeeee-0000-0000-0000-000000000002' order by o.position $$,
  $$ values (1, true), (2, false), (3, false) $$,
  'Each option keeps its own, and without it there is an end time'
);

select lives_ok(
  $$ select public.create_poll('eeeeeeee-0000-0000-0000-000000000002', 'place',
       now() + interval '1 day', '[{"place_name": "Bar A"}, {"place_name": "Bar B"}]') $$,
  'Place polls are created as before'
);

select throws_ok(
  $$ select public.create_poll('eeeeeeee-0000-0000-0000-000000000010', 'date',
       now() + interval '1 day', '[
         {"starts_at": "2027-02-01T19:00:00Z", "ends_at": "2027-02-02T09:00:00Z", "open_ended": true},
         {"starts_at": "2027-02-02T19:00:00Z", "ends_at": "2027-02-02T21:00:00Z"}
       ]') $$,
  '23514', null,
  'A poll cannot offer a longer open-ended date'
);

-- As Luis, invited ------------------------------------------------------------------------

select set_config(
  'request.jwt.claims',
  '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
  true
);

select is(
  (select open_ended from public.event_preview('fiesta-code-0001')),
  true,
  'The invitation says that there is no end time'
);

select is(
  (select open_ended from public.event_preview('sin-fecha-code-1')),
  false,
  'And nothing about it without a date'
);

select is_empty(
  $$ update public.events set open_ended = false
     where id = 'eeeeeeee-0000-0000-0000-000000000001' returning 1 $$,
  'Luis cannot change it'
);

reset role;

-- The rest --------------------------------------------------------------------------------

select is(
  has_function_privilege('anon', 'public.event_preview(text)', 'execute'),
  false,
  'anon still cannot execute event_preview()'
);

select is(
  has_column_privilege('authenticated', 'public.poll_options', 'open_ended', 'update'),
  false,
  'The options of a poll still cannot change'
);

select throws_ok(
  $$ insert into public.poll_options (poll_id, kind, position, starts_at, ends_at, open_ended)
     values ('aaaaaaaa-0000-0000-0000-000000000005', 'date', 1,
       '2027-02-01 19:00:00+00', '2027-02-02 09:00:00+00', true) $$,
  '23514', null,
  'An option without an end time lasts 8 hours too'
);

select * from finish();
rollback;
