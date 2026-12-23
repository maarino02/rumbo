-- A notification that the recipient has already seen inside the app is not sent. The most
-- common case is the chat (ADR-0009): whoever is reading it when a message arrives marks
-- its notification as seen at once, before the job runs.
--
-- Same arguments and columns as before, so the function is replaced and keeps its
-- privileges.
create or replace function public.claim_notifications(max_rows integer default 100)
returns table (
  id uuid,
  event_id uuid,
  event_title text,
  kind text,
  poll_kind text,
  has_winner boolean,
  actor_name text,
  date_changed boolean,
  place_changed boolean,
  -- Seconds until the start of the event for a reminder, and NULL for the rest. Computed
  -- here, so that only one clock counts.
  expires_in_s integer,
  devices text[]
)
language sql
volatile
security definer
set search_path = ''
as $$
  with waiting as (
    select n.id
    from public.notifications n
    where n.sent_at is null
      and n.created_at > now() - interval '1 hour'
      and (n.claimed_at is null or n.claimed_at <= now() - interval '5 minutes')
      and (n.event_starts_at is null or n.event_starts_at > now())
      -- Seen inside the app already, for example while reading the chat.
      and n.seen_at is null
    order by n.created_at
    limit max_rows
    for update skip locked
  ),
  claimed as (
    update public.notifications n
    set claimed_at = now()
    from waiting w
    where n.id = w.id
    returning n.*
  )
  select
    c.id,
    c.event_id,
    e.title,
    c.kind,
    p.kind,
    p.winning_option_id is not null,
    a.display_name,
    c.date_changed,
    c.place_changed,
    floor(extract(epoch from c.event_starts_at - now()))::integer,
    array(
      select d.installation_id from public.push_devices d
      where d.user_id = c.user_id
      order by d.installation_id
    )
  from claimed c
  join public.events e on e.id = c.event_id
  left join public.polls p on p.id = c.poll_id
  left join public.profiles a on a.id = c.actor_id
  order by c.created_at, c.id;
$$;

-- The job asks the same: what has been seen does not make it call the Edge Function.
create or replace function private.request_notifications_run()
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
    where sent_at is null and seen_at is null and created_at > now() - interval '1 hour'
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
