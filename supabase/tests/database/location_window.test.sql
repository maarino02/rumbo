-- Tests for private.location_window_open(): the location window of an event is
-- [start - 1 hour, end + 1 hour) by the server clock (ADR-0002). Also for the job that
-- deletes the positions outside the window, on the same limits: reading and deleting
-- never disagree about an instant.
-- now() does not move inside a transaction, so each event has dates relative to now()
-- that put it exactly on, just before or just after a limit. timestamptz has microsecond
-- precision: 1 microsecond is the smallest step on either side.
-- Everything runs in one transaction that is rolled back, so no data is left behind.

begin;

create extension if not exists pgtap with schema extensions;

select plan(16);

-- Setup (as postgres) ---------------------------------------------------------------------

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}');

insert into public.events (id, organizer_id, title, starts_at, ends_at) values
  -- The window opens exactly now.
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111',
    'Opens now', now() + interval '1 hour', now() + interval '3 hours'),
  -- The window opens in 1 microsecond.
  ('eeeeeeee-0000-0000-0000-000000000002', '11111111-1111-1111-1111-111111111111',
    'Opens soon', now() + interval '1 hour 1 microsecond',
    now() + interval '3 hours 1 microsecond'),
  -- The window closed exactly now.
  ('eeeeeeee-0000-0000-0000-000000000003', '11111111-1111-1111-1111-111111111111',
    'Just closed', now() - interval '3 hours', now() - interval '1 hour'),
  -- The window closes in 1 microsecond.
  ('eeeeeeee-0000-0000-0000-000000000004', '11111111-1111-1111-1111-111111111111',
    'Closes soon', now() - interval '3 hours' + interval '1 microsecond',
    now() - interval '1 hour' + interval '1 microsecond'),
  -- Started 30 minutes ago.
  ('eeeeeeee-0000-0000-0000-000000000005', '11111111-1111-1111-1111-111111111111',
    'Ongoing', now() - interval '30 minutes', now() + interval '90 minutes'),
  -- Next week and last week.
  ('eeeeeeee-0000-0000-0000-000000000006', '11111111-1111-1111-1111-111111111111',
    'Next week', now() + interval '7 days', now() + interval '7 days 2 hours'),
  ('eeeeeeee-0000-0000-0000-000000000007', '11111111-1111-1111-1111-111111111111',
    'Last week', now() - interval '7 days', now() - interval '7 days' + interval '2 hours');

-- The date is still being voted.
insert into public.events (id, organizer_id, title) values
  ('eeeeeeee-0000-0000-0000-000000000008', '11111111-1111-1111-1111-111111111111', 'No date');

-- Limits ----------------------------------------------------------------------------------

select is(
  private.location_window_open('eeeeeeee-0000-0000-0000-000000000001'), true,
  'The window is open exactly one hour before the start'
);

select is(
  private.location_window_open('eeeeeeee-0000-0000-0000-000000000002'), false,
  'The window is closed one microsecond before that'
);

select is(
  private.location_window_open('eeeeeeee-0000-0000-0000-000000000003'), false,
  'The window is closed exactly one hour after the end'
);

select is(
  private.location_window_open('eeeeeeee-0000-0000-0000-000000000004'), true,
  'The window is open one microsecond before that'
);

select is(
  private.location_window_open('eeeeeeee-0000-0000-0000-000000000005'), true,
  'The window is open while the event is on'
);

select is(
  private.location_window_open('eeeeeeee-0000-0000-0000-000000000006'), false,
  'The window is closed for an event next week'
);

select is(
  private.location_window_open('eeeeeeee-0000-0000-0000-000000000007'), false,
  'The window is closed for an event that ended last week'
);

-- Events without a window -----------------------------------------------------------------

select is(
  private.location_window_open('eeeeeeee-0000-0000-0000-000000000008'), false,
  'An event without dates has no window (false, not NULL)'
);

select is(
  private.location_window_open('eeeeeeee-0000-0000-0000-000000000099'), false,
  'An event that does not exist has no window (false, not NULL)'
);

-- Privileges ------------------------------------------------------------------------------

select is(
  has_function_privilege('anon', 'private.location_window_open(uuid)', 'execute'),
  false,
  'anon cannot execute location_window_open()'
);

select hasnt_function('public', 'location_window_open', array['uuid'],
  'location_window_open() is not in public, where the Data API would offer it');

-- The job that deletes expired positions --------------------------------------------------

-- One position of Ana in each event (as postgres: the policies would reject most).
insert into public.live_locations (event_id, user_id, lat, lng, accuracy_m, travel_mode)
select id, '11111111-1111-1111-1111-111111111111', 40.4, -3.7, 5, 'walking'
from public.events
where organizer_id = '11111111-1111-1111-1111-111111111111';

select is(
  private.delete_expired_locations(), 5,
  'The job deletes the positions of the five events whose window is closed'
);

select set_eq(
  $$ select event_id from public.live_locations $$,
  array[
    'eeeeeeee-0000-0000-0000-000000000001',
    'eeeeeeee-0000-0000-0000-000000000004',
    'eeeeeeee-0000-0000-0000-000000000005'
  ]::uuid[],
  'It keeps exactly the positions of the events whose window is open'
);

select is(
  private.delete_expired_locations(), 0,
  'Running it again deletes nothing'
);

select results_eq(
  $$ select schedule, command, active from cron.job where jobname = 'delete-expired-locations' $$,
  $$ values ('* * * * *'::text, 'select private.delete_expired_locations()'::text, true) $$,
  'A job deletes expired positions every minute'
);

select is(
  has_function_privilege('authenticated', 'private.delete_expired_locations()', 'execute'),
  false,
  'authenticated cannot execute delete_expired_locations()'
);

select * from finish();

rollback;
