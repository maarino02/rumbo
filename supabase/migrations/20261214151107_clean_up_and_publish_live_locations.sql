-- Deletes positions once their location window has closed (ADR-0002), and publishes
-- live_locations and event_members for Realtime (ADR-0003).

-- What the job runs every minute: deletes every position whose event window is closed.
-- It is exactly the negation of the window the policies check, so a row is never
-- readable by the other members and deletable at the same time. This also covers events
-- whose date was moved away or removed after someone started sharing. One call of the
-- window function per row is cheap: the table only holds the people on their way right
-- now. Returns how many positions it deleted.
create function private.delete_expired_locations()
returns integer
language sql
volatile
set search_path = ''
as $$
  with deleted as (
    delete from public.live_locations
    where not private.location_window_open(event_id)
    returning 1
  )
  select count(*)::integer from deleted;
$$;

revoke execute on function private.delete_expired_locations() from public, anon, authenticated;

-- This index was created for the job, but the job now asks the window function instead of
-- comparing ends_at, and no other query filters or sorts by ends_at.
drop index public.events_ends_at_idx;

-- Same as close-expired-polls: runs as postgres, and scheduling it again with the same
-- name replaces it.
select cron.schedule(
  'delete-expired-locations',
  '* * * * *',
  'select private.delete_expired_locations()'
);

-- Publication. Both tables keep the default replica identity, so a delete event only
-- carries the opaque id of the row. The app filters both by event_id.
alter publication supabase_realtime
  add table public.live_locations, public.event_members;
