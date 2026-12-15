-- "I have arrived": an attendee who is sharing their location can say so when they are
-- near the place, even if not exactly there (the group may have agreed on a spot next to
-- it). The mark lives in the position row and is deleted with it, so there is still no
-- history (ADR-0002).

-- NULL while on the way. No privilege on this column is granted: only mark_arrived()
-- sets it, so the distance rule cannot be skipped through the Data API.
alter table public.live_locations add column arrived_at timestamptz;

comment on column public.live_locations.arrived_at is
  'When the member said they had arrived. Cleared by the next position they share.';

-- Straight-line distance in metres between two points (haversine formula on a sphere).
-- One distance does not justify an extension like PostGIS. least() keeps rounding errors
-- from taking asin() out of its domain with points on opposite sides of the Earth. strict:
-- NULL if any argument is NULL, because least() ignores NULLs and would answer 20,015 km.
create function private.distance_m(
  lat_a float8,
  lng_a float8,
  lat_b float8,
  lng_b float8
)
returns float8
language sql
immutable
strict
set search_path = ''
as $$
  select 2 * 6371000 * asin(least(1, sqrt(
    power(sin(radians(lat_b - lat_a) / 2), 2)
    + cos(radians(lat_a)) * cos(radians(lat_b)) * power(sin(radians(lng_b - lng_a) / 2), 2)
  )));
$$;

-- Marks the caller as arrived at an event, if their last shared position is at most
-- 500 m away from its place. In a straight line: the route may be missing, and much
-- longer than that for someone who is around the corner. Marking twice keeps the first
-- time.
--
-- security definer, because the column is not granted: the policies do not apply, so the
-- function itself checks that the row is the caller's and that the window is open. Having
-- a position already proves the rest: triggers delete it when someone leaves the event or
-- answers "not going".
create function public.mark_arrived(eid uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  metres float8;
begin
  -- Locked until the end, so the position checked is the one marked. metres is NULL
  -- when the event has no place on the map.
  select private.distance_m(l.lat, l.lng, e.place_lat, e.place_lng) into metres
  from public.live_locations l
  join public.events e on e.id = l.event_id
  where l.event_id = eid and l.user_id = (select auth.uid())
  for update of l;

  if not found then
    raise exception 'Not sharing a location in this event' using errcode = 'P0002';
  end if;
  if not private.location_window_open(eid) then
    raise exception 'The location window is closed' using errcode = '42501';
  end if;
  if metres is null or metres > 500 then
    raise exception 'Too far from the place of the event' using errcode = '23514';
  end if;

  update public.live_locations
  set arrived_at = coalesce(arrived_at, now())
  where event_id = eid and user_id = (select auth.uid());
end;
$$;

-- Sharing a position again means being on the way again. The trigger fires when the
-- statement sets lat or lng, so not for mark_arrived().
create function public.clear_arrival()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.arrived_at := null;
  return new;
end;
$$;

create trigger clear_arrival
before update of lat, lng on public.live_locations
for each row execute function public.clear_arrival();

revoke execute on function private.distance_m(float8, float8, float8, float8)
  from public, anon, authenticated;
revoke execute on function public.clear_arrival() from public, anon, authenticated;
revoke execute on function public.mark_arrived(uuid) from public, anon;
grant execute on function public.mark_arrived(uuid) to authenticated;
