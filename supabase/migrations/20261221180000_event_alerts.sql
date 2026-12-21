-- What a member has to know without opening the app (ADR-0008): the event has a new date or
-- place, it was cancelled, or it is about to start.

-- Cancelling ------------------------------------------------------------------------------

alter table public.events add column cancelled_at timestamptz;

comment on column public.events.cancelled_at is
  'When the organizer cancelled the event. It cannot be undone.';

-- Cancels an event. Its members still see it, with its chat, but nobody can join it, edit
-- it, open a poll or share their location. Only for its organizer: authenticated has no
-- privilege on cancelled_at, so the time always comes from the server.
--
-- Same error whether the event does not exist or the caller is not its organizer.
-- Cancelling twice does nothing.
create function public.cancel_event(eid uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  if not private.is_event_organizer(eid) then
    raise exception 'Event not found' using errcode = 'P0002';
  end if;

  if exists (select 1 from public.events where id = eid and ends_at <= now()) then
    raise exception 'The event is over' using errcode = 'check_violation';
  end if;

  -- An open poll would close later and give a date to a cancelled event. The polls go
  -- before the event, in the same order as in close_poll(), so that two transactions
  -- never wait for each other.
  delete from public.polls where event_id = eid and closed_at is null;

  update public.events set cancelled_at = now()
  where id = eid and cancelled_at is null;

  -- The window is now closed and nobody can read them, but there is no reason to keep
  -- them until the job runs.
  delete from public.live_locations where event_id = eid;
end;
$$;

revoke execute on function public.cancel_event(uuid) from public, anon;
grant execute on function public.cancel_event(uuid) to authenticated;

-- The policies that share and read positions, mark_arrived() and the job that deletes
-- positions all ask this function, so they need no change.
create or replace function private.location_window_open(eid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (
      select e.cancelled_at is null
        and now() >= e.starts_at - interval '1 hour'
        and now() < e.ends_at + interval '1 hour'
      from public.events e
      where e.id = eid
    ),
    false
  );
$$;

alter policy "Organizers can update their events"
on public.events
using (organizer_id = (select auth.uid()) and cancelled_at is null);

-- Deleting an event also deletes its notifications, so the members would never know. With
-- other members, a coming event has to be cancelled first, and it stays for a day: enough
-- to send the push, and for people without push to open the app.
alter policy "Organizers can delete their events"
on public.events
using (
  organizer_id = (select auth.uid())
  and (
    ends_at <= now()
    or cancelled_at <= now() - interval '24 hours'
    or not exists (
      select 1 from public.event_members m
      where m.event_id = events.id and m.role = 'attendee'
    )
  )
);

alter policy "Organizers can open polls for what their events lack"
on public.polls
with check (
  private.is_event_organizer(event_id)
  and closes_at > now()
  and exists (
    select 1 from public.events e
    where e.id = polls.event_id
      and e.cancelled_at is null
      and (
        (polls.kind = 'date' and e.starts_at is null)
        or (polls.kind = 'place' and e.place_name is null and e.place_lat is null)
      )
  )
);

-- For someone who is not a member, the link of a cancelled event no longer works.
create or replace function public.event_preview(code text)
returns table (
  title text,
  starts_at timestamptz,
  ends_at timestamptz,
  open_ended boolean,
  place_name text,
  organizer_name text,
  is_member boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    e.title,
    e.starts_at,
    e.ends_at,
    e.open_ended,
    e.place_name,
    p.display_name,
    private.is_event_member(e.id)
  from public.events e
  join public.profiles p on p.id = e.organizer_id
  where e.invite_code = code
    and (e.cancelled_at is null or private.is_event_member(e.id));
$$;

create or replace function public.join_event(code text)
returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  joined_event_id uuid;
begin
  select id into joined_event_id
  from public.events
  where invite_code = code
    and (cancelled_at is null or private.is_event_member(id));

  if joined_event_id is null then
    raise exception 'Invalid invitation code' using errcode = 'P0002';
  end if;

  insert into public.event_members (event_id, user_id)
  values (joined_event_id, (select auth.uid()))
  on conflict (event_id, user_id) do nothing;

  return joined_event_id;
end;
$$;

-- New kinds of notification ---------------------------------------------------------------

alter table public.notifications
  -- What changed. The new values are read from the event when it is told.
  add column date_changed boolean not null default false,
  add column place_changed boolean not null default false,
  -- The start that a reminder is about.
  add column event_starts_at timestamptz,
  drop constraint notifications_kind_check,
  add constraint notifications_kind_check check (kind in (
    'poll_opened', 'poll_closed', 'member_joined',
    'event_changed', 'event_cancelled', 'event_reminder'
  )),
  add constraint notifications_changed_check
    check ((kind = 'event_changed') = (date_changed or place_changed)),
  add constraint notifications_reminder_check
    check ((kind = 'event_reminder') = (event_starts_at is not null));

-- At most one change waiting per member and event: a second edit joins it.
create unique index notifications_waiting_change_idx
  on public.notifications (event_id, user_id)
  where kind = 'event_changed' and claimed_at is null and sent_at is null;

-- One reminder per member, event and start, however many times the job runs.
create unique index notifications_reminder_idx
  on public.notifications (event_id, user_id, event_starts_at)
  where kind = 'event_reminder';

-- The date or the place changed: tells the members, whatever they answered, except who
-- did it. Not for an event that is over.
create function public.notify_event_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_date boolean := (new.starts_at, new.ends_at, new.open_ended)
    is distinct from (old.starts_at, old.ends_at, old.open_ended);
  new_place boolean := (new.place_name, new.place_lat, new.place_lng)
    is distinct from (old.place_name, old.place_lat, old.place_lng);
begin
  -- A reminder of the old start is no longer true.
  delete from public.notifications
  where event_id = new.id
    and kind = 'event_reminder'
    and event_starts_at is distinct from new.starts_at;

  -- close_poll() sets this mark: its result is a notification of its own.
  if current_setting('rumbo.closing_poll', true) = 'on' then
    return null;
  end if;

  if not (new_date or new_place) or new.ends_at <= now() then
    return null;
  end if;

  -- The one that was waiting is new again: seen before this edit, it is not seen any
  -- more, and one too old to be sent gets another hour.
  insert into public.notifications as n
    (user_id, event_id, kind, date_changed, place_changed)
  select m.user_id, new.id, 'event_changed', new_date, new_place
  from public.event_members m
  where m.event_id = new.id
    and m.user_id is distinct from (select auth.uid())
  on conflict (event_id, user_id)
    where kind = 'event_changed' and claimed_at is null and sent_at is null
  do update set
    date_changed = n.date_changed or excluded.date_changed,
    place_changed = n.place_changed or excluded.place_changed,
    created_at = now(),
    seen_at = null;
  return null;
end;
$$;

create trigger notify_event_changed
after update of starts_at, ends_at, open_ended, place_name, place_lat, place_lng
on public.events
for each row execute function public.notify_event_changed();

-- The event was cancelled: tells the members except who did it. The changes and reminders
-- no longer matter.
create function public.notify_event_cancelled()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.notifications
  where event_id = new.id and kind in ('event_changed', 'event_reminder');

  insert into public.notifications (user_id, event_id, kind)
  select m.user_id, new.id, 'event_cancelled'
  from public.event_members m
  where m.event_id = new.id
    and m.user_id is distinct from (select auth.uid());
  return null;
end;
$$;

create trigger notify_event_cancelled
after update of cancelled_at on public.events
for each row when (old.cancelled_at is null and new.cancelled_at is not null)
execute function public.notify_event_cancelled();

revoke execute on function public.notify_event_changed() from public, anon, authenticated;
revoke execute on function public.notify_event_cancelled() from public, anon, authenticated;

-- Same as before, but it marks the transaction while it updates the event, so that
-- notify_event_changed() does not tell the same news again.
create or replace function private.close_poll(pid uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  poll public.polls;
  winner public.poll_options;
begin
  select * into poll from public.polls where id = pid for update;
  if not found or poll.closed_at is not null then
    return;
  end if;

  -- Date options all have starts_at and place options none, so one ordering serves both
  -- kinds. Grouping by the primary key lets the query return every column of o.
  select o.* into winner
  from public.poll_options o
  join public.poll_votes v on v.option_id = o.id
  where o.poll_id = pid
  group by o.id
  order by count(*) desc, o.starts_at, o.position
  limit 1;

  update public.polls
  set closed_at = now(), winning_option_id = winner.id
  where id = pid;

  if winner.id is null then
    return;
  end if;

  -- true: the mark ends with the transaction, even if something fails before the reset.
  perform set_config('rumbo.closing_poll', 'on', true);

  if poll.kind = 'date' then
    update public.events
    set starts_at = winner.starts_at, ends_at = winner.ends_at,
      open_ended = winner.open_ended
    where id = poll.event_id;
  else
    update public.events
    set place_name = winner.place_name, place_lat = winner.place_lat,
      place_lng = winner.place_lng
    where id = poll.event_id;
  end if;

  perform set_config('rumbo.closing_poll', 'off', true);
end;
$$;

-- Reminders -------------------------------------------------------------------------------

-- What the job runs every minute: reminds the events that start in an hour, when their
-- location window opens, to everyone but those who are not going. The ten minutes of
-- margin make up for runs that did not happen, and the unique index leaves out who was
-- already told. An event created for within less than 50 minutes needs no reminder.
-- Returns how many it wrote.
create function private.remind_upcoming_events()
returns integer
language sql
volatile
set search_path = ''
as $$
  with reminded as (
    insert into public.notifications (user_id, event_id, kind, event_starts_at)
    select m.user_id, e.id, 'event_reminder', e.starts_at
    from public.events e
    join public.event_members m on m.event_id = e.id
    where e.cancelled_at is null
      and e.starts_at > now() + interval '50 minutes'
      and e.starts_at <= now() + interval '1 hour'
      and m.rsvp is distinct from 'not_going'
    on conflict (event_id, user_id, event_starts_at) where kind = 'event_reminder'
    do nothing
    returning 1
  )
  select count(*)::integer from reminded;
$$;

revoke execute on function private.remind_upcoming_events()
  from public, anon, authenticated;

create index events_starts_at_idx on public.events (starts_at) where cancelled_at is null;

select cron.schedule(
  'remind-upcoming-events',
  '* * * * *',
  'select private.remind_upcoming_events()'
);
