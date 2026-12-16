-- What the Edge Function send-notifications needs from the database (ADR-0005): taking the
-- notifications that are waiting, and saving how it went. Only service_role can call these
-- two functions, and it has no privileges on the tables themselves.

-- When a run took the notification to send it.
alter table public.notifications add column claimed_at timestamptz;

comment on column public.notifications.claimed_at is
  'When it was last taken to be sent. If it is not marked as sent, it can be taken again five minutes later.';

-- Takes up to max_rows notifications, oldest first, and returns what the function needs to
-- write and address them. Two runs at the same time never take the same one: the rows are
-- locked while they are marked (skip locked), and the mark lasts five minutes. That is
-- also the wait before another try if sending fails or the run dies halfway.
--
-- After an hour a notification is no longer sent: late news is worse than none, and the
-- app shows it anyway. devices is empty for someone who has none.
create function public.claim_notifications(max_rows integer default 100)
returns table (
  id uuid,
  event_id uuid,
  event_title text,
  kind text,
  poll_kind text,
  has_winner boolean,
  actor_name text,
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

-- Saves the result of a run: the notifications that need no other try, and the devices
-- that Firebase says are gone.
create function public.finish_notifications(done uuid[], gone_devices text[])
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  update public.notifications set sent_at = now()
  where id = any (done) and sent_at is null;

  delete from public.push_devices where installation_id = any (gone_devices);
$$;

revoke execute on function public.claim_notifications(integer)
  from public, anon, authenticated;
revoke execute on function public.finish_notifications(uuid[], text[])
  from public, anon, authenticated;
grant execute on function public.claim_notifications(integer) to service_role;
grant execute on function public.finish_notifications(uuid[], text[]) to service_role;
