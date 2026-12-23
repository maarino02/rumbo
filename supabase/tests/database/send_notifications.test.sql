-- Tests for claim_notifications() and finish_notifications(): what is taken to be sent,
-- with which data, when it can be taken again, and who can call them.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
--
-- Cast: Ana organizes "Cena" and has two devices. Luis is an attendee with one device and
-- Carla is an attendee without any.

begin;

create extension if not exists pgtap with schema extensions;

select plan(21);

-- Setup (as postgres) ---------------------------------------------------------------------

-- Whatever was waiting in this database would also be taken.
delete from public.notifications;

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}'),
  ('44444444-4444-4444-4444-444444444444', 'carla@example.com', '{"display_name": "Carla"}');

insert into public.push_devices (installation_id, user_id, platform) values
  ('ana-phone', '11111111-1111-1111-1111-111111111111', 'android'),
  ('ana-browser', '11111111-1111-1111-1111-111111111111', 'web'),
  ('luis-phone', '22222222-2222-2222-2222-222222222222', 'android');

insert into public.events (id, organizer_id, title) values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Cena');
insert into public.event_members (event_id, user_id) values
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222'),
  ('eeeeeeee-0000-0000-0000-000000000001', '44444444-4444-4444-4444-444444444444');
insert into public.polls (id, event_id, kind, closes_at) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'eeeeeeee-0000-0000-0000-000000000001', 'place',
    now() + interval '1 day'),
  ('aaaaaaaa-0000-0000-0000-000000000002', 'eeeeeeee-0000-0000-0000-000000000001', 'date',
    now() + interval '1 day');
insert into public.poll_options (id, poll_id, kind, position, place_name) values
  ('bbbbbbbb-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'place', 1,
    'Bar');
update public.polls
set closed_at = now(), winning_option_id = 'bbbbbbbb-0000-0000-0000-000000000001'
where id = 'aaaaaaaa-0000-0000-0000-000000000001';

-- The triggers have written their own: these replace them, with known ids and ages.
delete from public.notifications;
insert into public.notifications (id, user_id, event_id, kind, poll_id, actor_id, created_at)
values
  ('cccccccc-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111',
    'eeeeeeee-0000-0000-0000-000000000001', 'member_joined', null,
    '22222222-2222-2222-2222-222222222222', now() - interval '30 minutes'),
  ('cccccccc-0000-0000-0000-000000000002', '22222222-2222-2222-2222-222222222222',
    'eeeeeeee-0000-0000-0000-000000000001', 'poll_closed',
    'aaaaaaaa-0000-0000-0000-000000000001', null, now() - interval '20 minutes'),
  ('cccccccc-0000-0000-0000-000000000003', '44444444-4444-4444-4444-444444444444',
    'eeeeeeee-0000-0000-0000-000000000001', 'poll_opened',
    'aaaaaaaa-0000-0000-0000-000000000002', null, now() - interval '10 minutes'),
  -- An hour old: too late.
  ('cccccccc-0000-0000-0000-000000000004', '11111111-1111-1111-1111-111111111111',
    'eeeeeeee-0000-0000-0000-000000000001', 'poll_opened',
    'aaaaaaaa-0000-0000-0000-000000000002', null, now() - interval '1 hour');

-- Taking them, as the Edge Function -------------------------------------------------------

set local role service_role;

select results_eq(
  $$ select * from public.claim_notifications(1) $$,
  $$ values
       ('cccccccc-0000-0000-0000-000000000001'::uuid,
         'eeeeeeee-0000-0000-0000-000000000001'::uuid, 'Cena', 'member_joined', null::text,
         false, 'Luis', false, false, null::integer, null::uuid, array['ana-browser', 'ana-phone']) $$,
  'The oldest one comes first, with who joined and every device of the recipient'
);

select results_eq(
  $$ select * from public.claim_notifications() $$,
  $$ values
       ('cccccccc-0000-0000-0000-000000000002'::uuid,
         'eeeeeeee-0000-0000-0000-000000000001'::uuid, 'Cena', 'poll_closed', 'place',
         true, null::text, false, false, null::integer, null::uuid, array['luis-phone']),
       ('cccccccc-0000-0000-0000-000000000003'::uuid,
         'eeeeeeee-0000-0000-0000-000000000001'::uuid, 'Cena', 'poll_opened', 'date',
         false, null::text, false, false, null::integer, null, array[]::text[]) $$,
  'Then the rest, without the one already taken or the one that is an hour old'
);

select is_empty(
  $$ select * from public.claim_notifications() $$,
  'Nothing is taken twice in a row'
);

-- Trying again ----------------------------------------------------------------------------

-- now() does not move inside a transaction: the marks are moved to the past instead.
reset role;
update public.notifications set claimed_at = now() - interval '4 minutes 59 seconds'
where claimed_at is not null;
set local role service_role;

select is_empty(
  $$ select * from public.claim_notifications() $$,
  'Not before five minutes'
);

reset role;
update public.notifications set claimed_at = now() - interval '5 minutes'
where claimed_at is not null;
set local role service_role;

select lives_ok(
  $$ select public.finish_notifications(
       array['cccccccc-0000-0000-0000-000000000001']::uuid[], array['ana-browser']) $$,
  'A run saves its result'
);

select results_eq(
  $$ select id from public.claim_notifications() $$,
  $$ values ('cccccccc-0000-0000-0000-000000000002'::uuid),
       ('cccccccc-0000-0000-0000-000000000003'::uuid) $$,
  'After five minutes, what was not marked as sent is taken again'
);

reset role;

select results_eq(
  $$ select id from public.notifications where sent_at = now() $$,
  $$ values ('cccccccc-0000-0000-0000-000000000001'::uuid) $$,
  'Only the notification that was done is marked as sent'
);

select results_eq(
  $$ select installation_id from public.push_devices
     where installation_id in ('ana-phone', 'ana-browser', 'luis-phone')
     order by installation_id $$,
  $$ values ('ana-phone'), ('luis-phone') $$,
  'Only the device that is gone is deleted'
);

-- Finishing twice: the first time counts.
update public.notifications set sent_at = now() - interval '1 minute'
where id = 'cccccccc-0000-0000-0000-000000000001';
set local role service_role;

select lives_ok(
  $$ select public.finish_notifications(
       array['cccccccc-0000-0000-0000-000000000001']::uuid[], array[]::text[]) $$,
  'A run can have no devices to delete'
);

reset role;

select is(
  (select sent_at from public.notifications where id = 'cccccccc-0000-0000-0000-000000000001'),
  now() - interval '1 minute',
  'Marking as sent twice keeps the first time'
);

select is(
  (select count(*)::int from public.push_devices
   where installation_id in ('ana-phone', 'luis-phone')),
  2,
  'And deletes no device'
);

-- Alerts about the event ------------------------------------------------------------------

delete from public.notifications;
insert into public.notifications
  (id, user_id, event_id, kind, date_changed, place_changed, event_starts_at, created_at)
values
  ('cccccccc-0000-0000-0000-000000000005', '22222222-2222-2222-2222-222222222222',
    'eeeeeeee-0000-0000-0000-000000000001', 'event_changed', true, false, null,
    now() - interval '4 minutes'),
  ('cccccccc-0000-0000-0000-000000000006', '44444444-4444-4444-4444-444444444444',
    'eeeeeeee-0000-0000-0000-000000000001', 'event_changed', false, true, null,
    now() - interval '3 minutes'),
  ('cccccccc-0000-0000-0000-000000000007', '22222222-2222-2222-2222-222222222222',
    'eeeeeeee-0000-0000-0000-000000000001', 'event_reminder', false, false,
    now() + interval '30.5 seconds', now() - interval '2 minutes'),
  -- The event has just started.
  ('cccccccc-0000-0000-0000-000000000008', '44444444-4444-4444-4444-444444444444',
    'eeeeeeee-0000-0000-0000-000000000001', 'event_reminder', false, false,
    now(), now() - interval '1 minute');
set local role service_role;

select results_eq(
  $$ select id, kind, date_changed, place_changed, expires_in_s
     from public.claim_notifications() $$,
  $$ values
       ('cccccccc-0000-0000-0000-000000000005'::uuid, 'event_changed', true, false,
         null::integer),
       ('cccccccc-0000-0000-0000-000000000006'::uuid, 'event_changed', false, true, null),
       ('cccccccc-0000-0000-0000-000000000007'::uuid, 'event_reminder', false, false, 30) $$,
  'It says what changed and how long a reminder is useful'
);

reset role;

select is(
  (select claimed_at from public.notifications
   where id = 'cccccccc-0000-0000-0000-000000000008'),
  null, 'A reminder of an event that has started is not taken'
);

-- Seen before it was sent -----------------------------------------------------------------

delete from public.notifications;
-- Luis was reading the chat when Carla wrote, so the app marked it as seen at once.
insert into public.notifications (id, user_id, event_id, kind, created_at, seen_at) values
  ('cccccccc-0000-0000-0000-000000000009', '22222222-2222-2222-2222-222222222222',
    'eeeeeeee-0000-0000-0000-000000000001', 'chat_message', now() - interval '1 minute',
    now());
set local role service_role;

select is_empty(
  $$ select * from public.claim_notifications() $$,
  'What the recipient has already seen inside the app is not sent'
);

reset role;

-- Privileges ------------------------------------------------------------------------------

select function_privs_are(
  'public', 'claim_notifications', array['integer'], 'service_role', array['EXECUTE'],
  'The Edge Function can take notifications'
);

select function_privs_are(
  'public', 'claim_notifications', array['integer'], 'authenticated', array[]::text[],
  'Signed-in users cannot: they would see the devices of everyone'
);

select function_privs_are(
  'public', 'claim_notifications', array['integer'], 'anon', array[]::text[],
  'Nor can anyone without a session'
);

select function_privs_are(
  'public', 'finish_notifications', array['uuid[]', 'text[]'], 'service_role', array['EXECUTE'],
  'The Edge Function can save its result'
);

select function_privs_are(
  'public', 'finish_notifications', array['uuid[]', 'text[]'], 'authenticated', array[]::text[],
  'Signed-in users cannot'
);

select function_privs_are(
  'public', 'finish_notifications', array['uuid[]', 'text[]'], 'anon', array[]::text[],
  'Nor can anyone without a session'
);

select ok(
  not has_table_privilege('service_role', 'public.notifications', 'select')
    and not has_table_privilege('service_role', 'public.push_devices', 'select'),
  'service_role reaches the tables only through the two functions'
);

select * from finish();

rollback;
