-- Tests for the alerts about an event: cancelling it and what that blocks, when it can be
-- deleted, who is told about a change, and the reminders.
-- Everything runs in one transaction that is rolled back, so no data is left behind.
--
-- Cast: Ana organizes "Cena". Luis (going) and Carla (not going) are attendees. Bea is not
-- a member.

begin;

create extension if not exists pgtap with schema extensions;

select plan(57);

-- Setup (as postgres) ---------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}'),
  ('33333333-3333-3333-3333-333333333333', 'bea@example.com', '{"display_name": "Bea"}'),
  ('44444444-4444-4444-4444-444444444444', 'carla@example.com', '{"display_name": "Carla"}');

insert into public.events (id, organizer_id, title, invite_code, starts_at, ends_at) values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Cena',
    'test-invite-code', now() + interval '3 days', now() + interval '3 days 2 hours');

insert into public.event_members (event_id, user_id, rsvp) values
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222', 'going'),
  ('eeeeeeee-0000-0000-0000-000000000001', '44444444-4444-4444-4444-444444444444', 'not_going');

create view pg_temp.told as
select p.display_name as who, n.*
from public.notifications n
join public.profiles p on p.id = n.user_id
where n.event_id = 'eeeeeeee-0000-0000-0000-000000000001'
  and n.kind <> 'member_joined';

-- Signs in, until the next "reset role".
create function pg_temp.sign_in(uid text) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  select set_config('role', 'authenticated', true);
$$;
create function pg_temp.ana() returns void language sql as
  $$ select pg_temp.sign_in('11111111-1111-1111-1111-111111111111') $$;
create function pg_temp.luis() returns void language sql as
  $$ select pg_temp.sign_in('22222222-2222-2222-2222-222222222222') $$;
create function pg_temp.bea() returns void language sql as
  $$ select pg_temp.sign_in('33333333-3333-3333-3333-333333333333') $$;

-- A change of date or place ---------------------------------------------------------------

select pg_temp.ana();
update public.events set title = 'Cena de Navidad', description = 'Con regalos'
where id = 'eeeeeeee-0000-0000-0000-000000000001';
reset role;
select is_empty($$ select * from told $$, 'A new title or description tells nobody');

select pg_temp.ana();
-- What the app sends when only the title changes: every column, with the same values.
update public.events set title = 'Cena', starts_at = starts_at, place_name = place_name
where id = 'eeeeeeee-0000-0000-0000-000000000001';
reset role;
select is_empty($$ select * from told $$, 'Nor does saving the same date and place');

select pg_temp.ana();
update public.events set starts_at = starts_at + interval '1 hour'
where id = 'eeeeeeee-0000-0000-0000-000000000001';
reset role;
select results_eq(
  $$ select who, kind, date_changed, place_changed from told order by who $$,
  $$ values ('Carla', 'event_changed', true, false), ('Luis', 'event_changed', true, false) $$,
  'A new date tells everyone but who changed it, also those who were not going'
);

-- As if some time had gone by, and Luis had seen it in the app.
update public.notifications
set created_at = now() - interval '2 hours', seen_at = now()
where event_id = 'eeeeeeee-0000-0000-0000-000000000001' and kind = 'event_changed';

select pg_temp.ana();
update public.events set place_name = 'Bar'
where id = 'eeeeeeee-0000-0000-0000-000000000001';
reset role;
select results_eq(
  $$ select who, date_changed, place_changed, created_at, seen_at from told order by who $$,
  $$ values ('Carla', true, true, now(), null::timestamptz),
            ('Luis', true, true, now(), null::timestamptz) $$,
  'A second change joins the one that is waiting, which is new again'
);

update public.notifications set claimed_at = now() where kind = 'event_changed';
select pg_temp.ana();
update public.events set place_name = 'Parque'
where id = 'eeeeeeee-0000-0000-0000-000000000001';
reset role;
select results_eq(
  $$ select date_changed, place_changed from told
     where who = 'Luis' and claimed_at is null $$,
  $$ values (false, true) $$,
  'Once it is being sent, the next change is another notification'
);

delete from public.notifications;
update public.events
set starts_at = now() - interval '4 hours', ends_at = now() - interval '2 hours'
where id = 'eeeeeeee-0000-0000-0000-000000000001';
select is_empty($$ select * from told $$, 'An event that is over tells nobody');

-- As when a job makes the change.
select set_config('request.jwt.claims', '', true);
update public.events set starts_at = null, ends_at = null, place_name = null
where id = 'eeeeeeee-0000-0000-0000-000000000001';
select is(
  (select count(*)::int from told where date_changed), 3,
  'Losing the date is a change too, and without a user everyone is told'
);

-- A poll that closes ----------------------------------------------------------------------

delete from public.notifications;
insert into public.polls (id, event_id, kind, closes_at) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'eeeeeeee-0000-0000-0000-000000000001', 'place',
    now() + interval '1 day');
insert into public.poll_options (id, poll_id, kind, position, place_name) values
  ('bbbbbbbb-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'place',
    1, 'Museo');
insert into public.poll_votes (option_id, user_id) values
  ('bbbbbbbb-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222');
delete from public.notifications;

select pg_temp.ana();
select lives_ok(
  $$ select public.close_poll_now('aaaaaaaa-0000-0000-0000-000000000001') $$,
  'Ana closes a poll'
);
reset role;
select is(
  (select place_name from public.events
   where id = 'eeeeeeee-0000-0000-0000-000000000001'),
  'Museo', 'The event gets its place'
);
select results_eq(
  $$ select who, kind from told order by who $$,
  $$ values ('Carla', 'poll_closed'), ('Luis', 'poll_closed') $$,
  'And the result is told once, not also as a change'
);

update public.events set place_name = 'Bar'
where id = 'eeeeeeee-0000-0000-0000-000000000001';
select isnt_empty(
  $$ select * from told where kind = 'event_changed' $$,
  'A later change in the same transaction is told'
);

-- Reminders -------------------------------------------------------------------------------

delete from public.notifications;
update public.events
set starts_at = now() + interval '61 minutes', ends_at = now() + interval '3 hours'
where id = 'eeeeeeee-0000-0000-0000-000000000001';
delete from public.notifications;

-- The local database may have events of its own: only "Cena" is looked at.
select lives_ok($$ select private.remind_upcoming_events() $$, 'The job runs');
select is_empty($$ select * from told $$, 'Nobody is reminded with more than an hour left');

update public.events set starts_at = now() + interval '1 hour'
where id = 'eeeeeeee-0000-0000-0000-000000000001';
delete from public.notifications;
select is(private.remind_upcoming_events() >= 2, true, 'With an hour left, it reminds');
select results_eq(
  $$ select who, kind, event_starts_at from told order by who $$,
  $$ values ('Ana', 'event_reminder', now() + interval '1 hour'),
            ('Luis', 'event_reminder', now() + interval '1 hour') $$,
  'The organizer and who is going, but not who said no'
);

update public.notifications set sent_at = now();
select is(private.remind_upcoming_events(), 0, 'Running again reminds nobody twice');

update public.event_members set rsvp = null
where user_id = '44444444-4444-4444-4444-444444444444';
select private.remind_upcoming_events();
select is(
  (select count(*)::int from told where who = 'Carla'), 1,
  'Who has not answered is reminded'
);

update public.events set place_name = 'Parque'
where id = 'eeeeeeee-0000-0000-0000-000000000001';
select is(
  (select count(*)::int from told where kind = 'event_reminder'), 3,
  'A new place leaves the reminders alone'
);

update public.events set starts_at = now() + interval '55 minutes'
where id = 'eeeeeeee-0000-0000-0000-000000000001';
select is_empty(
  $$ select * from told where kind = 'event_reminder' $$,
  'A new date deletes the reminders of the old one'
);
select private.remind_upcoming_events();
select is(
  (select count(*)::int from told where kind = 'event_reminder'), 3,
  'And the new one has its own, also if the job is some minutes late'
);

update public.events set starts_at = now() + interval '50 minutes'
where id = 'eeeeeeee-0000-0000-0000-000000000001';
select private.remind_upcoming_events();
select is_empty(
  $$ select * from told where kind = 'event_reminder' $$,
  'With 50 minutes left it is too late for a reminder'
);

select results_eq(
  $$ select schedule, command from cron.job where jobname = 'remind-upcoming-events' $$,
  $$ values ('* * * * *', 'select private.remind_upcoming_events()') $$,
  'The job is scheduled every minute'
);

-- What a member can no longer do once it is cancelled: first, that they could -------------

update public.events set starts_at = now() + interval '55 minutes', place_name = null
where id = 'eeeeeeee-0000-0000-0000-000000000001';
select private.remind_upcoming_events();
insert into public.polls (id, event_id, kind, closes_at) values
  ('aaaaaaaa-0000-0000-0000-000000000002', 'eeeeeeee-0000-0000-0000-000000000001', 'place',
    now() + interval '30 minutes');

select pg_temp.luis();
select lives_ok(
  $$ select public.share_location('eeeeeeee-0000-0000-0000-000000000001', 40, -3, 5,
       'walking') $$,
  'Luis shares his location'
);
select throws_ok(
  $$ select public.cancel_event('eeeeeeee-0000-0000-0000-000000000001') $$,
  'P0002', 'Event not found', 'An attendee cannot cancel the event'
);
select throws_ok(
  $$ update public.events set cancelled_at = now() $$,
  '42501', null, 'Nobody can write cancelled_at'
);

select pg_temp.bea();
select throws_ok(
  $$ select public.cancel_event('eeeeeeee-0000-0000-0000-000000000001') $$,
  'P0002', 'Event not found', 'Someone else gets the same error'
);
select throws_ok(
  $$ select public.cancel_event('eeeeeeee-0000-0000-0000-00000000000f') $$,
  'P0002', 'Event not found', 'As with an event that does not exist'
);

select pg_temp.ana();
select is_empty(
  $$ delete from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001'
     returning id $$,
  'The organizer cannot delete a coming event with other members'
);

-- Cancelling ------------------------------------------------------------------------------

select lives_ok(
  $$ select public.cancel_event('eeeeeeee-0000-0000-0000-000000000001') $$,
  'The organizer cancels it'
);
reset role;

select is(
  (select cancelled_at from public.events
   where id = 'eeeeeeee-0000-0000-0000-000000000001'),
  now(), 'With the time of the server'
);
select results_eq(
  $$ select who, kind from told where kind <> 'poll_closed' order by who $$,
  $$ values ('Carla', 'event_cancelled'), ('Luis', 'event_cancelled') $$,
  'The members are told, and older changes and reminders go away'
);
select is_empty(
  $$ select 1 from public.live_locations
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  'The positions are deleted at once'
);
select results_eq(
  $$ select id from public.polls
     where event_id = 'eeeeeeee-0000-0000-0000-000000000001' $$,
  $$ values ('aaaaaaaa-0000-0000-0000-000000000001'::uuid) $$,
  'The open poll is deleted, and the closed one stays'
);

update public.notifications set sent_at = now();
select pg_temp.ana();
select lives_ok(
  $$ select public.cancel_event('eeeeeeee-0000-0000-0000-000000000001') $$,
  'Cancelling again is not an error'
);
reset role;
select is(
  (select count(*)::int from told where kind = 'event_cancelled'), 2,
  'And tells nobody again'
);

delete from public.notifications;
select private.remind_upcoming_events();
select is_empty($$ select * from told $$, 'A cancelled event has no reminder');

select pg_temp.ana();
select is_empty(
  $$ update public.events set title = 'Otra'
     where id = 'eeeeeeee-0000-0000-0000-000000000001' returning id $$,
  'It cannot be edited'
);
select throws_ok(
  $$ insert into public.polls (event_id, kind, closes_at) values
       ('eeeeeeee-0000-0000-0000-000000000001', 'place', now() + interval '1 day') $$,
  '42501', null, 'Nor have a new poll'
);
select is_empty(
  $$ delete from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001'
     returning id $$,
  'Nor be deleted at once'
);

select pg_temp.luis();
select isnt_empty(
  $$ select 1 from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001'
     and cancelled_at is not null $$,
  'A member still sees it'
);
select throws_ok(
  $$ select public.share_location('eeeeeeee-0000-0000-0000-000000000001', 40, -3, 5,
       'walking') $$,
  '42501', null, 'But cannot share a location'
);
select lives_ok(
  $$ insert into public.messages (event_id, body) values
       ('eeeeeeee-0000-0000-0000-000000000001', '¿Lo dejamos para el lunes?') $$,
  'The chat stays open'
);
select isnt_empty(
  $$ select * from public.event_preview('test-invite-code') $$,
  'The link still works for a member'
);
select is(
  public.join_event('test-invite-code'), 'eeeeeeee-0000-0000-0000-000000000001'::uuid,
  'And takes them to the event'
);

select pg_temp.bea();
select is_empty(
  $$ select * from public.event_preview('test-invite-code') $$,
  'For someone else the link shows nothing'
);
select throws_ok(
  $$ select public.join_event('test-invite-code') $$,
  'P0002', 'Invalid invitation code', 'And nobody else can join'
);
reset role;

-- Deleting --------------------------------------------------------------------------------

update public.events set cancelled_at = now() - interval '23 hours 59 minutes'
where id = 'eeeeeeee-0000-0000-0000-000000000001';
select pg_temp.ana();
select is_empty(
  $$ delete from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001'
     returning id $$,
  'It cannot be deleted before a day'
);
reset role;

update public.events set cancelled_at = now() - interval '24 hours'
where id = 'eeeeeeee-0000-0000-0000-000000000001';
select pg_temp.luis();
select is_empty(
  $$ delete from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001'
     returning id $$,
  'An attendee cannot delete it after a day either'
);
select pg_temp.ana();
select isnt_empty(
  $$ delete from public.events where id = 'eeeeeeee-0000-0000-0000-000000000001'
     returning id $$,
  'The organizer can delete it after a day'
);
reset role;

insert into public.events (id, organizer_id, title, starts_at, ends_at) values
  ('eeeeeeee-0000-0000-0000-000000000002', '11111111-1111-1111-1111-111111111111',
    'Pasada', now() - interval '2 hours', now()),
  ('eeeeeeee-0000-0000-0000-000000000003', '11111111-1111-1111-1111-111111111111',
    'En marcha', now() - interval '2 hours', now() + interval '1 minute'),
  ('eeeeeeee-0000-0000-0000-000000000004', '11111111-1111-1111-1111-111111111111',
    'Sin fecha', null, null),
  ('eeeeeeee-0000-0000-0000-000000000005', '11111111-1111-1111-1111-111111111111',
    'Sola', now() + interval '1 day', now() + interval '2 days');
insert into public.event_members (event_id, user_id)
select id, '22222222-2222-2222-2222-222222222222' from public.events
where title in ('Pasada', 'En marcha', 'Sin fecha')
  and organizer_id = '11111111-1111-1111-1111-111111111111';

select pg_temp.ana();
select throws_ok(
  $$ select public.cancel_event('eeeeeeee-0000-0000-0000-000000000002') $$,
  '23514', 'The event is over', 'An event that is over cannot be cancelled'
);
select results_eq(
  $$ with deleted as (delete from public.events returning title)
     select title from deleted order by title $$,
  $$ values ('Pasada'), ('Sola') $$,
  'Without cancelling, only an event that is over or without other members is deleted'
);
select lives_ok(
  $$ select public.cancel_event('eeeeeeee-0000-0000-0000-000000000004') $$,
  'An event without a date can be cancelled'
);
reset role;

-- Privileges and constraints --------------------------------------------------------------

select function_privs_are(
  'public', 'cancel_event', array['uuid'], 'anon', array[]::text[],
  'Visitors cannot cancel'
);
select function_privs_are(
  'private', 'remind_upcoming_events', array[]::text[], 'authenticated', array[]::text[],
  'Only the job writes reminders'
);
select function_privs_are(
  'public', 'notify_event_changed', array[]::text[], 'authenticated', array[]::text[],
  'Nobody calls the triggers'
);

select throws_ok(
  $$ insert into public.notifications (user_id, event_id, kind) values
       ('22222222-2222-2222-2222-222222222222', 'eeeeeeee-0000-0000-0000-000000000003',
        'event_changed') $$,
  '23514', null, 'A change says what changed'
);
select throws_ok(
  $$ insert into public.notifications (user_id, event_id, kind) values
       ('22222222-2222-2222-2222-222222222222', 'eeeeeeee-0000-0000-0000-000000000003',
        'event_reminder') $$,
  '23514', null, 'A reminder says of which start'
);

select * from finish();
rollback;
