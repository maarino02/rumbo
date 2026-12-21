-- What the Edge Function needs to write and send the alerts about an event (ADR-0008).

-- Same as before, plus what changed and, for a reminder, how long it is useful. The columns
-- a function returns cannot be replaced: it is dropped and created again, and its
-- privileges with it.
drop function public.claim_notifications(integer);

-- Takes up to max_rows notifications, oldest first, and returns what the function needs to
-- write and address them. Two runs at the same time never take the same one: the rows are
-- locked while they are marked (skip locked), and the mark lasts five minutes. That is
-- also the wait before another try if sending fails or the run dies halfway.
--
-- After an hour a notification is no longer sent: late news is worse than none, and the
-- app shows it anyway. A reminder is not sent either once the event has started. devices
-- is empty for someone who has none.
create function public.claim_notifications(max_rows integer default 100)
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

revoke execute on function public.claim_notifications(integer)
  from public, anon, authenticated;
grant execute on function public.claim_notifications(integer) to service_role;
