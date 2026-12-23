-- Tests for the jobs of the notifications: when the Edge Function is called and how, what
-- the cleaning job deletes, and who can reach the secret.
-- Everything runs in one transaction that is rolled back: the requests are never sent,
-- because pg_net only sends them after a commit.
--
-- Cast: Ana organizes "Cena", and Luis is an attendee.

begin;

create extension if not exists pgtap with schema extensions;

select plan(18);

-- Setup (as postgres) ---------------------------------------------------------------------

-- This database may have notifications waiting and its own secrets.
delete from public.notifications;
delete from vault.secrets
where name in ('send_notifications_url', 'notifications_job_secret');

insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'ana@example.com', '{"display_name": "Ana"}'),
  ('22222222-2222-2222-2222-222222222222', 'luis@example.com', '{"display_name": "Luis"}');
insert into public.events (id, organizer_id, title) values
  ('eeeeeeee-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Cena');

-- Joining writes a notification for Ana.
insert into public.event_members (event_id, user_id) values
  ('eeeeeeee-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222');

-- Calling the function --------------------------------------------------------------------

select is(
  private.request_notifications_run(), null,
  'Without the secrets in Vault nothing is called, and it is not an error'
);

select lives_ok(
  $$ select vault.create_secret('https://functions.test/send', 'send_notifications_url') $$,
  'The address is stored in Vault'
);

select is(
  private.request_notifications_run(), null,
  'The address alone is not enough'
);

select lives_ok(
  $$ select vault.create_secret('job-secret', 'notifications_job_secret') $$,
  'The secret is stored in Vault'
);

create temporary table request as select private.request_notifications_run() as id;

select results_eq(
  $$ select q.method::text, q.url, q.headers, q.timeout_milliseconds
     from net.http_request_queue q join request r on r.id = q.id $$,
  $$ values ('POST', 'https://functions.test/send',
       '{"Content-Type": "application/json", "x-job-secret": "job-secret"}'::jsonb, 30000) $$,
  'With something waiting, the function is called with the secret'
);

update public.notifications set seen_at = now();

select is(
  private.request_notifications_run(), null,
  'What has been seen inside the app does not call the function'
);

update public.notifications set seen_at = null;
update public.notifications set claimed_at = now();

select isnt(
  private.request_notifications_run(), null,
  'A notification that waits for another try still counts'
);

update public.notifications set created_at = now() - interval '59 minutes 59 seconds';

select isnt(
  private.request_notifications_run(), null,
  'So does one of almost an hour'
);

update public.notifications set created_at = now() - interval '1 hour';

select is(
  private.request_notifications_run(), null,
  'One that is an hour old does not: it would never be sent'
);

update public.notifications set created_at = now(), sent_at = now();

select is(
  private.request_notifications_run(), null,
  'Nor one that has been sent'
);

select is(
  (select count(*)::int from net.http_request_queue
   where url = 'https://functions.test/send'),
  3,
  'There is one request for each run that had something waiting, and no more'
);

-- Cleaning --------------------------------------------------------------------------------

delete from public.notifications;
insert into public.notifications (user_id, event_id, kind, actor_id, created_at, sent_at)
values
  ('11111111-1111-1111-1111-111111111111', 'eeeeeeee-0000-0000-0000-000000000001',
    'member_joined', '22222222-2222-2222-2222-222222222222', now() - interval '30 days', now()),
  ('11111111-1111-1111-1111-111111111111', 'eeeeeeee-0000-0000-0000-000000000001',
    'member_joined', '22222222-2222-2222-2222-222222222222',
    now() - interval '30 days 1 second', now()),
  -- Never sent.
  ('11111111-1111-1111-1111-111111111111', 'eeeeeeee-0000-0000-0000-000000000001',
    'member_joined', '22222222-2222-2222-2222-222222222222',
    now() - interval '30 days 1 second', null);
insert into public.push_devices (installation_id, user_id, platform, updated_at) values
  ('ana-phone', '11111111-1111-1111-1111-111111111111', 'android', now() - interval '90 days'),
  ('ana-old-phone', '11111111-1111-1111-1111-111111111111', 'android',
    now() - interval '90 days 1 second');

select private.delete_old_notifications();

select results_eq(
  $$ select created_at from public.notifications $$,
  $$ values (now() - interval '30 days') $$,
  'Notifications are deleted after 30 days, sent or not'
);

select results_eq(
  $$ select installation_id from public.push_devices
     where user_id = '11111111-1111-1111-1111-111111111111' $$,
  $$ values ('ana-phone') $$,
  'Devices are deleted after 90 days without registering'
);

-- Jobs and privileges ---------------------------------------------------------------------

select results_eq(
  $$ select jobname::text collate "default", schedule collate "default",
       command collate "default", active
     from cron.job where jobname in ('send-notifications', 'delete-old-notifications')
     order by jobname $$,
  $$ values
       ('delete-old-notifications', '30 3 * * *',
         'select private.delete_old_notifications()', true),
       ('send-notifications', '* * * * *',
         'select private.request_notifications_run()', true) $$,
  'Both jobs are scheduled'
);

select function_privs_are(
  'private', 'request_notifications_run', array[]::text[], 'authenticated', array[]::text[],
  'Users cannot start a run'
);

select function_privs_are(
  'private', 'delete_old_notifications', array[]::text[], 'authenticated', array[]::text[],
  'Nor the cleaning'
);

set local role authenticated;

select throws_ok(
  $$ select decrypted_secret from vault.decrypted_secrets $$,
  '42501', null,
  'Users cannot read the secrets in Vault'
);

set local role anon;

select throws_ok(
  $$ select decrypted_secret from vault.decrypted_secrets $$,
  '42501', null,
  'Nor can anyone without a session'
);

reset role;

select * from finish();

rollback;
