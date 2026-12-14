-- Live locations of the attendees on their way to an event (ADR-0002). Only the last
-- position of each member is kept, only members can read it, and only from one hour
-- before the start until one hour after the end of the event, by the server clock.

create table public.live_locations (
  -- Opaque primary key: Realtime delete events carry it to every subscriber (ADR-0003),
  -- so it must not reveal who shares their location. The natural key is the UNIQUE below.
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events (id) on delete cascade,
  -- The default fills in the caller, and the policies only accept the caller.
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  lat float8 not null check (lat between -90 and 90),
  lng float8 not null check (lng between -180 and 180),
  accuracy_m real not null check (accuracy_m >= 0),
  -- How the attendee travels: the route service computes distance and arrival time for
  -- this mode, and the other members see it next to the arrival time.
  travel_mode text not null check (travel_mode in ('walking', 'cycling', 'driving')),
  -- NULL when there is no route: the event has no coordinates, or the route service
  -- failed. The position is shared anyway.
  distance_m integer check (distance_m >= 0),
  eta_s integer check (eta_s >= 0),
  updated_at timestamptz not null default now(),
  -- One row per member and event, overwritten on every update: no history by design.
  unique (event_id, user_id)
);

comment on table public.live_locations is
  'Last position of a member on their way to an event. Visible to its members while the location window is open.';

-- Also fires on the update branch of insert ... on conflict, so updated_at always comes
-- from the server.
create trigger set_updated_at
before update on public.live_locations
for each row execute function public.set_updated_at();

-- Whether the location window of an event is open: from one hour before the start until
-- one hour after the end, by the server clock (now()), never the phone's. The end is
-- left out, so the job that deletes positions after the window (the negation of this
-- function) and the policies never disagree about an instant. An event without dates,
-- or that does not exist, has no window. security definer: it reads the dates of the
-- event without the policies of events, like the other helpers; it only returns a
-- boolean.
create function private.location_window_open(eid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (
      select now() >= e.starts_at - interval '1 hour'
        and now() < e.ends_at + interval '1 hour'
      from public.events e
      where e.id = eid
    ),
    false
  );
$$;

-- Saves the position of the caller in an event: inserts their row the first time and
-- overwrites it afterwards (upsert on the natural key). Only the position columns are
-- overwritten, so event_id and user_id never change. security invoker: the policies
-- below decide whether the caller can share in this event. distance_m and eta_s are
-- computed by the route service and come together with the position.
create function public.share_location(
  eid uuid,
  lat float8,
  lng float8,
  accuracy_m real,
  travel_mode text,
  distance_m integer default null,
  eta_s integer default null
)
returns void
language sql
volatile
security invoker
set search_path = ''
as $$
  insert into public.live_locations
    (event_id, lat, lng, accuracy_m, travel_mode, distance_m, eta_s)
  values (
    eid,
    share_location.lat,
    share_location.lng,
    share_location.accuracy_m,
    share_location.travel_mode,
    share_location.distance_m,
    share_location.eta_s
  )
  on conflict (event_id, user_id) do update set
    lat = excluded.lat,
    lng = excluded.lng,
    accuracy_m = excluded.accuracy_m,
    travel_mode = excluded.travel_mode,
    distance_m = excluded.distance_m,
    eta_s = excluded.eta_s;
$$;

-- Someone who stops being a member, or answers "not going", stops sharing at once: the
-- read policy only checks the window, so their position would otherwise stay visible
-- until it closes. security definer: the organizer who removes an attendee cannot
-- delete the position of someone else. In both triggers old has the event and the user.
create function public.delete_location_of_former_sharer()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.live_locations
  where event_id = old.event_id and user_id = old.user_id;
  return null;
end;
$$;

create trigger delete_location_of_former_member
after delete on public.event_members
for each row execute function public.delete_location_of_former_sharer();

create trigger delete_location_when_not_going
after update of rsvp on public.event_members
for each row
when (new.rsvp = 'not_going' and old.rsvp is distinct from 'not_going')
execute function public.delete_location_of_former_sharer();

revoke execute on function public.delete_location_of_former_sharer()
  from public, anon, authenticated;
revoke execute on function private.location_window_open(uuid) from public, anon;
grant execute on function private.location_window_open(uuid) to authenticated;
revoke execute on function public.share_location(uuid, float8, float8, real, text, integer, integer)
  from public, anon;
grant execute on function public.share_location(uuid, float8, float8, real, text, integer, integer)
  to authenticated;

-- Row-Level Security on live_locations.
alter table public.live_locations enable row level security;

-- The window is checked on read too: a position the job has not deleted yet is already
-- invisible to the other members. Each user can always read their own row: a delete
-- with a WHERE or RETURNING clause must also pass this policy, so without it nobody
-- could delete their own position once the window has closed.
create policy "Members can read locations while the window is open"
on public.live_locations for select
to authenticated
using (
  user_id = (select auth.uid())
  or (private.is_event_member(event_id) and private.location_window_open(event_id))
);

-- The exists on event_members also proves membership. A member who has not answered, or
-- answered "maybe", can share.
create policy "Members can share their location while the window is open"
on public.live_locations for insert
to authenticated
with check (
  user_id = (select auth.uid())
  and private.location_window_open(event_id)
  and exists (
    select 1 from public.event_members m
    where m.event_id = live_locations.event_id
      and m.user_id = (select auth.uid())
      and m.rsvp is distinct from 'not_going'
  )
);

create policy "Members can update their location while the window is open"
on public.live_locations for update
to authenticated
using (user_id = (select auth.uid()))
with check (
  user_id = (select auth.uid())
  and private.location_window_open(event_id)
  and exists (
    select 1 from public.event_members m
    where m.event_id = live_locations.event_id
      and m.user_id = (select auth.uid())
      and m.rsvp is distinct from 'not_going'
  )
);

-- Stopping is always possible, also after the window has closed.
create policy "Users can delete their own location"
on public.live_locations for delete
to authenticated
using (user_id = (select auth.uid()));

-- Privileges: which operations and columns. id, user_id and updated_at come from their
-- defaults and the trigger. event_id can be inserted but not updated, so a row never
-- moves to another event.
revoke all on table public.live_locations from anon, authenticated;
grant select, delete on table public.live_locations to authenticated;
grant insert (event_id, lat, lng, accuracy_m, travel_mode, distance_m, eta_s)
  on table public.live_locations to authenticated;
grant update (lat, lng, accuracy_m, travel_mode, distance_m, eta_s)
  on table public.live_locations to authenticated;
