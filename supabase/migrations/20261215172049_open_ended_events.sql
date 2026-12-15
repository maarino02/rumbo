-- Events without an end time: "from 20:00, until everybody leaves".
--
-- The location window needs an end (ADR-0002), so these events still have one: 8 hours
-- after the start. open_ended says that nobody chose it, and the app does not show it.
-- The window, its policies and the job that deletes positions do not change.

-- The app sends the end and the CHECK accepts only that one, so open_ended can never
-- stretch the window. "is not null" is needed because a CHECK accepts NULL: without it,
-- an event without dates could be open ended.
alter table public.events
  add column open_ended boolean not null default false,
  add constraint events_open_ended_length check (
    not open_ended
    or (starts_at is not null and ends_at - starts_at = interval '8 hours')
  );

alter table public.poll_options
  add column open_ended boolean not null default false,
  add constraint poll_options_open_ended_length check (
    not open_ended
    or (starts_at is not null and ends_at - starts_at = interval '8 hours')
  );

comment on column public.events.open_ended is
  'No end time was chosen: ends_at is starts_at + 8 hours, only to close the location window.';
comment on column public.poll_options.open_ended is
  'A date without an end time, with the same rule as events.open_ended.';

grant insert (open_ended), update (open_ended) on table public.events to authenticated;
grant insert (open_ended) on table public.poll_options to authenticated;

-- The functions below are the ones of earlier migrations plus open_ended. "create or
-- replace" keeps their privileges.

-- A date option may have "open_ended": true. Without it, the option has an end time.
create or replace function public.create_poll(eid uuid, kind text, closes_at timestamptz, options jsonb)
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
    (poll_id, kind, position, starts_at, ends_at, open_ended, place_name, place_lat,
      place_lng)
  select
    new_poll_id,
    create_poll.kind,
    o.position,
    (o.option ->> 'starts_at')::timestamptz,
    (o.option ->> 'ends_at')::timestamptz,
    coalesce((o.option ->> 'open_ended')::boolean, false),
    o.option ->> 'place_name',
    (o.option ->> 'place_lat')::float8,
    (o.option ->> 'place_lng')::float8
  from jsonb_array_elements(options) with ordinality as o (option, position);

  return new_poll_id;
end;
$$;

-- The winner also decides whether the event has an end time. Leaving open_ended as it was
-- could break the CHECK, and the poll would never close.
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
end;
$$;

create or replace function public.protect_what_polls_decide()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (new.starts_at, new.ends_at, new.open_ended)
      is distinct from (old.starts_at, old.ends_at, old.open_ended)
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

-- The list of columns belongs to the trigger, not to the function.
drop trigger protect_what_polls_decide on public.events;
create trigger protect_what_polls_decide
before update of starts_at, ends_at, open_ended, place_name, place_lat, place_lng
on public.events
for each row execute function public.protect_what_polls_decide();

-- The columns a function returns cannot be replaced: it is dropped and created again,
-- and its privileges with it.
drop function public.event_preview(text);

create function public.event_preview(code text)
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
    exists (
      select 1 from public.event_members m
      where m.event_id = e.id and m.user_id = (select auth.uid())
    )
  from public.events e
  join public.profiles p on p.id = e.organizer_id
  where e.invite_code = code;
$$;

revoke execute on function public.event_preview(text) from public, anon;
grant execute on function public.event_preview(text) to authenticated;
