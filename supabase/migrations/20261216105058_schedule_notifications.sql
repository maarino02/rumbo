-- The jobs of the notifications (ADR-0005): one calls the Edge Function that sends them,
-- and another deletes what is no longer useful.

-- HTTP requests from SQL. They go to a queue and are sent after the commit, so the job
-- does not wait for the answer.
--
-- Supabase lets every database role read that queue (net.http_request_queue), with the
-- headers in plain text, and a migration cannot revoke it. The Data API does not expose
-- the schema, so users of the app cannot reach it, but nothing valuable should go through
-- it: the secret below can only start a run that the job was going to start anyway.
create extension if not exists pg_net with schema extensions;

-- What the job runs every minute. Calls send-notifications if something is waiting, and
-- returns the id of the request, or NULL if there was nothing to do.
--
-- A notification that has failed and waits for its next try also counts, so some runs may
-- find nothing to take. That is harmless, and the rule of the five minutes stays in one
-- place, claim_notifications(). What is an hour old does not count: it is never sent.
--
-- The address and the secret are different in each environment and are created by hand in
-- Vault (see the README). Without them, as in CI, it only leaves a warning in the log.
create function private.request_notifications_run()
returns bigint
language plpgsql
volatile
set search_path = ''
as $$
declare
  function_url text;
  job_secret text;
begin
  if not exists (
    select 1 from public.notifications
    where sent_at is null and created_at > now() - interval '1 hour'
  ) then
    return null;
  end if;

  select decrypted_secret into function_url
  from vault.decrypted_secrets where name = 'send_notifications_url';
  select decrypted_secret into job_secret
  from vault.decrypted_secrets where name = 'notifications_job_secret';

  if function_url is null or job_secret is null then
    raise warning 'Notifications are waiting, but Vault has no send_notifications_url or notifications_job_secret';
    return null;
  end if;

  -- The default of 5 seconds is short for a run that sends many.
  return net.http_post(
    url := function_url,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-job-secret', job_secret
    ),
    timeout_milliseconds := 30000
  );
end;
$$;

-- Deletes the notifications older than 30 days, sent or not, and the devices that have not
-- registered for 90 days. The app registers every time it starts, so a device that comes
-- back is added again.
create function private.delete_old_notifications()
returns void
language sql
volatile
set search_path = ''
as $$
  delete from public.notifications where created_at < now() - interval '30 days';
  delete from public.push_devices where updated_at < now() - interval '90 days';
$$;

-- Only for the jobs, which run as postgres.
revoke execute on function private.request_notifications_run()
  from public, anon, authenticated;
revoke execute on function private.delete_old_notifications()
  from public, anon, authenticated;

select cron.schedule(
  'send-notifications',
  '* * * * *',
  'select private.request_notifications_run()'
);

-- At 03:30 UTC, after the job that empties the history of pg_cron.
select cron.schedule(
  'delete-old-notifications',
  '30 3 * * *',
  'select private.delete_old_notifications()'
);
