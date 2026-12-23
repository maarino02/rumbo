-- Repeating an event (ADR-0010): its organizer creates a new one from it, and the members
-- of the old one are told and can join the new one if they want.

-- The link -----------------------------------------------------------------------------------

-- The event this one repeats. If that one is deleted, this one stays as it is.
alter table public.events
  add column repeated_from uuid references public.events (id) on delete set null;

comment on column public.events.repeated_from is
  'The event this one repeats. Only its organizer can repeat it.';

-- The cascade when the old event is deleted.
create index events_repeated_from_idx on public.events (repeated_from)
  where repeated_from is not null;

-- Only an event that the caller organizes can be repeated: it tells its members. It is
-- written once, when the event is created, and never changed: there is no update grant.
alter policy "Users can create events they organize"
on public.events
with check (
  organizer_id = (select auth.uid())
  and (repeated_from is null or private.is_event_organizer(repeated_from))
);

grant insert (repeated_from) on table public.events to authenticated;

-- The notification ---------------------------------------------------------------------------

alter table public.notifications
  -- The new event. event_id is the old one, where the recipient is a member: nobody is a
  -- member of the new one yet. Deleting the new one deletes the notification.
  add column repeat_id uuid references public.events (id) on delete cascade,
  drop constraint notifications_kind_check,
  add constraint notifications_kind_check check (kind in (
    'poll_opened', 'poll_closed', 'member_joined',
    'event_changed', 'event_cancelled', 'event_reminder',
    'chat_message', 'event_repeated'
  )),
  add constraint notifications_repeat_check
    check ((kind = 'event_repeated') = (repeat_id is not null));

-- The cascade when the new event is deleted.
create index notifications_repeat_id_idx on public.notifications (repeat_id)
  where repeat_id is not null;

-- An event was repeated: tells the members of the old one, whatever they answered, except
-- its organizer. Runs after add_organizer_as_member(): triggers run in order of name.
create function public.notify_event_repeated()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.notifications (user_id, event_id, kind, repeat_id)
  select m.user_id, new.repeated_from, 'event_repeated', new.id
  from public.event_members m
  where m.event_id = new.repeated_from
    and m.user_id <> new.organizer_id;
  return null;
end;
$$;

create trigger notify_event_repeated
after insert on public.events
for each row when (new.repeated_from is not null)
execute function public.notify_event_repeated();

revoke execute on function public.notify_event_repeated() from public, anon, authenticated;

-- Joining ------------------------------------------------------------------------------------

-- The invitation code of a repetition, for a member of the event it repeats: the app opens
-- the usual invitation with it, and joining goes through join_event(). NULL for anyone
-- else, if it was cancelled, or if it does not exist: they cannot be told apart.
create function public.event_repeat_code(eid uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select e.invite_code
  from public.events e
  where e.id = eid
    and e.cancelled_at is null
    and private.is_event_member(e.repeated_from);
$$;

revoke execute on function public.event_repeat_code(uuid) from public, anon;
grant execute on function public.event_repeat_code(uuid) to authenticated;

-- Sending ------------------------------------------------------------------------------------

-- Same as before, plus the new event of a repetition and its title. The columns a function
-- returns cannot be replaced: it is dropped and created again, and its privileges with it.
drop function public.claim_notifications(integer);

-- Takes up to max_rows notifications, oldest first, and returns what the function needs to
-- write and address them. Two runs at the same time never take the same one: the rows are
-- locked while they are marked (skip locked), and the mark lasts five minutes. That is
-- also the wait before another try if sending fails or the run dies halfway.
--
-- After an hour a notification is no longer sent: late news is worse than none, and the
-- app shows it anyway. A reminder is not sent either once the event has started, nor what
-- the recipient has seen inside the app. devices is empty for someone who has none.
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
  -- The new event, for event_repeated: the app asks for its invitation with it.
  repeat_id uuid,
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
      -- A repetition that was cancelled meanwhile has nothing to offer.
      and not exists (
        select 1 from public.events r
        where r.id = n.repeat_id and r.cancelled_at is not null
      )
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
    -- A repetition is told with the title of the new event.
    coalesce(r.title, e.title),
    c.kind,
    p.kind,
    p.winning_option_id is not null,
    a.display_name,
    c.date_changed,
    c.place_changed,
    floor(extract(epoch from c.event_starts_at - now()))::integer,
    c.repeat_id,
    array(
      select d.installation_id from public.push_devices d
      where d.user_id = c.user_id
      order by d.installation_id
    )
  from claimed c
  join public.events e on e.id = c.event_id
  left join public.events r on r.id = c.repeat_id
  left join public.polls p on p.id = c.poll_id
  left join public.profiles a on a.id = c.actor_id
  order by c.created_at, c.id;
$$;

revoke execute on function public.claim_notifications(integer)
  from public, anon, authenticated;
grant execute on function public.claim_notifications(integer) to service_role;
