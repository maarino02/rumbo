-- Creating and closing polls. A poll closes on its own every minute with pg_cron, or
-- earlier when its organizer closes it by hand. Closing picks the winning option and
-- copies its date or place to the event. While a poll is not closed, the event cannot
-- get that date or place by hand.

-- Date options start after their poll closes. Otherwise the poll could close when the
-- winning date has already passed. In the policy, so that it also holds for options
-- added one by one, and create_poll(), which runs as the caller, gets it too.
alter policy "Organizers can add options to open polls"
on public.poll_options
with check (
  exists (
    select 1 from public.polls p
    where p.id = poll_options.poll_id
      and p.closed_at is null
      and p.closes_at > now()
      and private.is_event_organizer(p.event_id)
      and (poll_options.kind = 'place' or poll_options.starts_at > p.closes_at)
  )
);

-- Creates a poll with its options in one transaction: either all of them are saved or
-- none is. options is a JSON array in the order the organizer chose, which becomes the
-- position of each option:
--   date:  [{"starts_at": "...", "ends_at": "..."}, ...]
--   place: [{"place_name": "...", "place_lat": 40.4, "place_lng": -3.7}, ...]
-- security invoker: it runs with the privileges of the caller, so the policies above
-- still decide who can open a poll and add options to it.
create function public.create_poll(eid uuid, kind text, closes_at timestamptz, options jsonb)
returns uuid
language plpgsql
volatile
security invoker
set search_path = ''
as $$
declare
  new_poll_id uuid;
begin
  if jsonb_typeof(options) is distinct from 'array'
    or jsonb_array_length(options) not between 2 and 10 then
    raise exception 'A poll needs between 2 and 10 options'
      using errcode = 'invalid_parameter_value';
  end if;

  -- The parameters are qualified with the name of the function where a column of the
  -- same name could be meant.
  insert into public.polls (event_id, kind, closes_at)
  values (eid, create_poll.kind, create_poll.closes_at)
  returning id into new_poll_id;

  insert into public.poll_options
    (poll_id, kind, position, starts_at, ends_at, place_name, place_lat, place_lng)
  select
    new_poll_id,
    create_poll.kind,
    o.position,
    (o.option ->> 'starts_at')::timestamptz,
    (o.option ->> 'ends_at')::timestamptz,
    o.option ->> 'place_name',
    (o.option ->> 'place_lat')::float8,
    (o.option ->> 'place_lng')::float8
  from jsonb_array_elements(options) with ordinality as o (option, position);

  return new_poll_id;
end;
$$;

-- Closes a poll: picks the winner, marks the poll as closed and copies the winner to the
-- event. The winner is the option with the most votes; on a tie, the earliest date for a
-- date poll, or the first option the organizer added for a place poll. With no votes
-- there is no winner and the event does not change.
--
-- The row lock (for update) makes the job and a manual close that happen at the same time
-- wait for each other; the second one then finds the poll closed and does nothing. The
-- poll is marked as closed before the event is updated, because the trigger below does
-- not let the event change while the poll is open.
--
-- security definer: it writes columns that no user can write, and it is only called by
-- close_poll_now(), which checks the caller, and by the job.
create function private.close_poll(pid uuid)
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

  if poll.kind = 'date' then
    update public.events
    set starts_at = winner.starts_at, ends_at = winner.ends_at
    where id = poll.event_id;
  else
    update public.events
    set place_name = winner.place_name, place_lat = winner.place_lat,
      place_lng = winner.place_lng
    where id = poll.event_id;
  end if;
end;
$$;

-- What the job runs every minute: closes every poll whose time is up, oldest first.
-- Returns how many polls it closed.
create function private.close_expired_polls()
returns integer
language plpgsql
volatile
set search_path = ''
as $$
declare
  pid uuid;
  closed integer := 0;
begin
  for pid in
    select id from public.polls
    where closed_at is null and closes_at <= now()
    order by closes_at
  loop
    perform private.close_poll(pid);
    closed := closed + 1;
  end loop;
  return closed;
end;
$$;

-- "Close now" for the organizer. Same error whether the poll does not exist or the
-- caller is not the organizer of its event. Closing a poll that is already closed does
-- nothing: the job may have closed it a moment earlier, and the result is what the
-- caller wanted anyway.
create function public.close_poll_now(pid uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  eid uuid;
begin
  select event_id into eid from public.polls where id = pid;

  if eid is null or not private.is_event_organizer(eid) then
    raise exception 'Poll not found' using errcode = 'P0002';
  end if;

  perform private.close_poll(pid);
end;
$$;

-- While a poll is not closed, the event cannot get by hand what the poll decides. "Not
-- closed" includes a poll whose time is up but that the job has not closed yet: its
-- result is about to be applied and would overwrite the change. Rows that keep the same
-- values pass, as the app sends every editable column when it saves an event.
-- security definer: the check must not depend on what the user updating the event can
-- read.
create function public.protect_what_polls_decide()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (new.starts_at, new.ends_at) is distinct from (old.starts_at, old.ends_at)
    and exists (
      select 1 from public.polls
      where event_id = new.id and kind = 'date' and closed_at is null
    ) then
    raise exception 'The date of this event is being decided by a poll'
      using errcode = 'check_violation';
  end if;

  if (new.place_name, new.place_lat, new.place_lng)
      is distinct from (old.place_name, old.place_lat, old.place_lng)
    and exists (
      select 1 from public.polls
      where event_id = new.id and kind = 'place' and closed_at is null
    ) then
    raise exception 'The place of this event is being decided by a poll'
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;

create trigger protect_what_polls_decide
before update of starts_at, ends_at, place_name, place_lat, place_lng on public.events
for each row execute function public.protect_what_polls_decide();

-- Function privileges. Functions get EXECUTE for PUBLIC by default. Signed-in users call
-- create_poll() and close_poll_now() as RPCs; the rest only run from the trigger, from
-- close_poll_now() (as its owner) or from the job (as postgres).
revoke execute on function public.create_poll(uuid, text, timestamptz, jsonb)
  from public, anon;
revoke execute on function public.close_poll_now(uuid) from public, anon;
revoke execute on function private.close_poll(uuid) from public, anon, authenticated;
revoke execute on function private.close_expired_polls() from public, anon, authenticated;
revoke execute on function public.protect_what_polls_decide()
  from public, anon, authenticated;
grant execute on function public.create_poll(uuid, text, timestamptz, jsonb) to authenticated;
grant execute on function public.close_poll_now(uuid) to authenticated;

-- The job. pg_cron must live in pg_catalog on Supabase. The job runs as the role that
-- schedules it (postgres) in this database. Scheduling a job with a name that exists
-- replaces it, so applying the migrations again does not duplicate it.
create extension if not exists pg_cron with schema pg_catalog;

select cron.schedule(
  'close-expired-polls',
  '* * * * *',
  'select private.close_expired_polls()'
);
