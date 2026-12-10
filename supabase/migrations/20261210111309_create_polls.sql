-- Date and place polls of an event. Approval voting: a member can vote for several
-- options of the same poll, once per option. Creating a poll with its options and closing
-- it (by hand or with pg_cron) are functions of a later migration.

create table public.polls (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events (id) on delete cascade,
  kind text not null check (kind in ('date', 'place')),
  closes_at timestamptz not null,
  -- NULL while open. Set by the closing function, never by the client (see the grants).
  closed_at timestamptz,
  -- NULL while open, and also after closing when nobody voted.
  winning_option_id uuid,
  created_at timestamptz not null default now(),
  -- Target of the foreign key from poll_options, which keeps every option of the same
  -- kind as its poll.
  unique (id, kind),
  constraint polls_winner_only_when_closed
    check (winning_option_id is null or closed_at is not null)
);

comment on table public.polls is 'A date or place vote of an event. Visible to its members.';

create table public.poll_options (
  id uuid primary key default gen_random_uuid(),
  poll_id uuid not null,
  -- A copy of the kind of the poll, kept equal by the foreign key below. With it, a
  -- CHECK on this row can tell which columns a date or a place option must fill: a CHECK
  -- cannot read another table.
  kind text not null,
  -- Order chosen by the organizer: the order the app shows, and the tie-break when two
  -- place options get the same votes. now() is the same for every row of a transaction,
  -- so a created_at column could not tell apart options created together.
  position smallint not null check (position between 1 and 10),
  -- Date options.
  starts_at timestamptz,
  ends_at timestamptz,
  -- Place options, with the same rules as the place of an event.
  place_name text check (char_length(place_name) between 1 and 200),
  place_lat float8 check (place_lat between -90 and 90),
  place_lng float8 check (place_lng between -180 and 180),
  foreign key (poll_id, kind) references public.polls (id, kind) on delete cascade,
  unique (poll_id, position),
  -- Target of the foreign key from polls.winning_option_id: the winner of a poll must be
  -- one of its own options.
  unique (id, poll_id),
  constraint poll_options_ends_after_start check (ends_at > starts_at),
  constraint poll_options_coordinates_together
    check ((place_lat is null) = (place_lng is null)),
  -- A date option has both dates and no place; a place option has a name or a point
  -- (or both) and no dates.
  constraint poll_options_match_kind check (
    (
      kind = 'date'
      and starts_at is not null and ends_at is not null
      and place_name is null and place_lat is null
    )
    or (
      kind = 'place'
      and starts_at is null and ends_at is null
      and (place_name is not null or place_lat is not null)
    )
  )
);

comment on table public.poll_options is
  'The choices of a poll. They cannot be changed once created: that would change the votes.';

alter table public.polls
  add constraint polls_winning_option_fkey
  foreign key (winning_option_id, id) references public.poll_options (id, poll_id);

create table public.poll_votes (
  -- Opaque primary key: Realtime delete events carry it to every subscriber (ADR-0003),
  -- so it must not reveal who voted for what. The natural key is the UNIQUE below.
  id uuid primary key default gen_random_uuid(),
  option_id uuid not null references public.poll_options (id) on delete cascade,
  -- The default fills in the caller, and the policies only accept the caller.
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (option_id, user_id)
);

comment on table public.poll_votes is
  'One row per member and option they vote for (approval voting).';

-- Indexes. The unique keys already serve looking up the votes of an option and the
-- polls of an event by kind.
-- One open poll of each kind per event. A poll whose closes_at has passed still counts
-- until the job closes it, at most a minute later.
create unique index polls_one_open_per_kind_idx
  on public.polls (event_id, kind) where closed_at is null;
-- The job that closes expired polls.
create index polls_closes_at_open_idx on public.polls (closes_at) where closed_at is null;
-- Loading the options of a poll, and the cascade when a poll is deleted.
create index poll_options_poll_id_idx on public.poll_options (poll_id);
-- The cascade when an account is deleted, and the votes of the member who leaves.
create index poll_votes_user_id_idx on public.poll_votes (user_id);

-- Whether the caller can vote, or take back a vote, for an option: they are a member of
-- its event and its poll is open. A poll is open until closes_at by the server clock,
-- even if the job that sets closed_at has not run yet. security definer for the same
-- reason as the other helpers: one query instead of the policies of three tables.
create function private.can_vote(oid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.poll_options o
    join public.polls p on p.id = o.poll_id
    join public.event_members m on m.event_id = p.event_id
    where o.id = oid
      and m.user_id = (select auth.uid())
      and p.closed_at is null
      and p.closes_at > now()
  );
$$;

-- Someone who leaves an event, or is removed from it, takes back their votes in its open
-- polls: otherwise they would still decide the date of an event they no longer belong
-- to. "Open" here means not closed yet, including polls whose closes_at has passed but
-- that the job has not closed: those votes are about to be counted. Closed polls keep
-- their votes, as their result is already applied. security definer: the organizer who
-- removes an attendee cannot delete votes of someone else.
create function public.delete_votes_of_former_member()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.poll_votes v
  using public.poll_options o, public.polls p
  where v.option_id = o.id
    and o.poll_id = p.id
    and p.event_id = old.event_id
    and p.closed_at is null
    and v.user_id = old.user_id;
  return old;
end;
$$;

create trigger delete_votes_of_former_member
after delete on public.event_members
for each row execute function public.delete_votes_of_former_member();

revoke execute on function public.delete_votes_of_former_member()
  from public, anon, authenticated;
revoke execute on function private.can_vote(uuid) from public, anon;
grant execute on function private.can_vote(uuid) to authenticated;

-- Row-Level Security on polls.
alter table public.polls enable row level security;

create policy "Members can read the polls of their events"
on public.polls for select
to authenticated
using (private.is_event_member(event_id));

-- Only the organizer opens a poll, it must close in the future, and only for something
-- the event does not have yet: a date poll for an event without a date, a place poll for
-- an event without a place.
create policy "Organizers can open polls for what their events lack"
on public.polls for insert
to authenticated
with check (
  private.is_event_organizer(event_id)
  and closes_at > now()
  and exists (
    select 1 from public.events e
    where e.id = polls.event_id
      and (
        (polls.kind = 'date' and e.starts_at is null)
        or (polls.kind = 'place' and e.place_name is null and e.place_lat is null)
      )
  )
);

create policy "Organizers can delete the polls of their events"
on public.polls for delete
to authenticated
using (private.is_event_organizer(event_id));

-- Row-Level Security on poll_options. No update: options cannot change. No delete: they
-- go with their poll.
alter table public.poll_options enable row level security;

-- The subquery on polls is filtered by its own read policy: an option is visible when
-- its poll is.
create policy "Members can read the options of their polls"
on public.poll_options for select
to authenticated
using (exists (select 1 from public.polls p where p.id = poll_options.poll_id));

create policy "Organizers can add options to open polls"
on public.poll_options for insert
to authenticated
with check (
  exists (
    select 1 from public.polls p
    where p.id = poll_options.poll_id
      and p.closed_at is null
      and p.closes_at > now()
      and private.is_event_organizer(p.event_id)
  )
);

-- Row-Level Security on poll_votes.
alter table public.poll_votes enable row level security;

-- Votes are public within the event: an option is visible when its poll is.
create policy "Members can read the votes of their polls"
on public.poll_votes for select
to authenticated
using (exists (select 1 from public.poll_options o where o.id = poll_votes.option_id));

create policy "Members can vote in open polls"
on public.poll_votes for insert
to authenticated
with check (user_id = (select auth.uid()) and private.can_vote(option_id));

create policy "Members can take back their votes in open polls"
on public.poll_votes for delete
to authenticated
using (user_id = (select auth.uid()) and private.can_vote(option_id));

-- Privileges: which operations and columns. closed_at and winning_option_id are left out,
-- so only the closing function sets them; ids, user_id and the timestamps come from
-- their defaults. No update on any of the three tables.
revoke all on table public.polls from anon, authenticated;
grant select, delete on table public.polls to authenticated;
grant insert (event_id, kind, closes_at) on table public.polls to authenticated;

revoke all on table public.poll_options from anon, authenticated;
grant select on table public.poll_options to authenticated;
grant insert (poll_id, kind, position, starts_at, ends_at, place_name, place_lat, place_lng)
  on table public.poll_options to authenticated;

revoke all on table public.poll_votes from anon, authenticated;
grant select, delete on table public.poll_votes to authenticated;
grant insert (option_id) on table public.poll_votes to authenticated;
