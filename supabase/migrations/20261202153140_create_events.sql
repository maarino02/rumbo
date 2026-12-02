-- Events and their members. Being a member of an event is what grants access to the
-- event and, in later phases, to its polls, live locations and messages.

-- Random invitation code: 12 bytes from a cryptographically secure generator (pgcrypto),
-- encoded as base64url (16 characters, 96 bits, no padding), so it is safe in a URL and
-- cannot be guessed. Used as the column default and, later, to regenerate the code.
create function public.new_invite_code()
returns text
language sql
volatile
set search_path = ''
as $$
  select translate(encode(extensions.gen_random_bytes(12), 'base64'), '+/', '-_');
$$;

create table public.events (
  id uuid primary key default gen_random_uuid(),
  -- The default fills in the caller: the client cannot send this column (see the grants
  -- at the end), so nobody can create an event in someone else's name.
  organizer_id uuid not null default auth.uid()
    references public.profiles (id) on delete cascade,
  -- Same whitespace rule as profiles.display_name.
  title text not null check (
    char_length(title) between 1 and 100
    and title !~ '^\s|\s$'
  ),
  -- NULL instead of an empty string, so "no description" has a single representation.
  description text check (char_length(description) between 1 and 1000),
  -- Both NULL while a poll decides the date (phase 4). The app fills ends_at with
  -- starts_at + 2 hours by default.
  starts_at timestamptz,
  ends_at timestamptz,
  -- A place can have a name without coordinates ("Ana's place") or coordinates without
  -- a name (a point tapped on the map).
  place_name text check (char_length(place_name) between 1 and 200),
  place_lat float8 check (place_lat between -90 and 90),
  place_lng float8 check (place_lng between -180 and 180),
  invite_code text not null unique default public.new_invite_code(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint events_dates_together check ((starts_at is null) = (ends_at is null)),
  constraint events_ends_after_start check (ends_at > starts_at),
  constraint events_coordinates_together check ((place_lat is null) = (place_lng is null))
);

comment on table public.events is 'A meetup. Visible to its members (event_members).';

create table public.event_members (
  -- Opaque primary key: Realtime delete events carry it to every subscriber (ADR-0003),
  -- so it must not reveal who belongs to which event. The natural key is the UNIQUE below.
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  role text not null default 'attendee' check (role in ('organizer', 'attendee')),
  -- NULL means the member has not answered yet.
  rsvp text check (rsvp in ('going', 'not_going', 'maybe')),
  joined_at timestamptz not null default now(),
  unique (event_id, user_id)
);

comment on table public.event_members is
  'Who belongs to an event. Rows are created by add_organizer_as_member() and join_event().';

-- The unique key starts with event_id, which already serves the membership checks; these
-- serve "my events" and "events I organize". ends_at is for the job that deletes live
-- locations after the event (phase 5).
create index event_members_user_id_idx on public.event_members (user_id);
create index events_organizer_id_idx on public.events (organizer_id);
create index events_ends_at_idx on public.events (ends_at);

create trigger set_updated_at
before update on public.events
for each row execute function public.set_updated_at();

-- Helpers for the policies. security definer: they read event_members without its own
-- policies, which would otherwise call is_event_member() again (infinite recursion).
-- The empty search_path forces fully qualified names. stable: same result within one
-- statement, so PostgreSQL can evaluate them fewer times.

create function public.is_event_member(eid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.event_members
    where event_id = eid and user_id = (select auth.uid())
  );
$$;

create function public.is_event_organizer(eid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.events
    where id = eid and organizer_id = (select auth.uid())
  );
$$;

-- Makes the creator of an event its first member. security definer: authenticated has no
-- insert privilege on event_members.
create function public.add_organizer_as_member()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.event_members (event_id, user_id, role, rsvp)
  values (new.id, new.organizer_id, 'organizer', 'going');
  return new;
end;
$$;

create trigger add_organizer_as_member
after insert on public.events
for each row execute function public.add_organizer_as_member();

-- Function privileges. Functions get EXECUTE for PUBLIC by default. Triggers do not need
-- it. The policy helpers run as the caller, so authenticated needs it (calling them through
-- /rest/v1/rpc only reveals the caller's own membership). new_invite_code() is a column
-- default, evaluated with the privileges of the role that inserts.
revoke execute on function public.add_organizer_as_member() from public, anon, authenticated;
revoke execute on function public.is_event_member(uuid) from public, anon;
revoke execute on function public.is_event_organizer(uuid) from public, anon;
revoke execute on function public.new_invite_code() from public, anon;
grant execute on function public.is_event_member(uuid) to authenticated;
grant execute on function public.is_event_organizer(uuid) to authenticated;
grant execute on function public.new_invite_code() to authenticated;

-- Row-Level Security on events.
alter table public.events enable row level security;

-- The organizer check is not redundant: in insert ... returning (what the app does to get
-- the new id), the returned row is checked against this policy before the after-insert
-- trigger has added the organizer to event_members.
create policy "Members can read their events"
on public.events for select
to authenticated
using (organizer_id = (select auth.uid()) or public.is_event_member(id));

create policy "Users can create events they organize"
on public.events for insert
to authenticated
with check (organizer_id = (select auth.uid()));

create policy "Organizers can update their events"
on public.events for update
to authenticated
using (organizer_id = (select auth.uid()))
with check (organizer_id = (select auth.uid()));

create policy "Organizers can delete their events"
on public.events for delete
to authenticated
using (organizer_id = (select auth.uid()));

-- Row-Level Security on event_members. No insert policy: members are added by the trigger
-- above and by join_event().
alter table public.event_members enable row level security;

create policy "Members can read the members of their events"
on public.event_members for select
to authenticated
using (public.is_event_member(event_id));

-- Only the rsvp column can be updated (see the grants), so this cannot change a role.
create policy "Members can update their own answer"
on public.event_members for update
to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

-- Attendees can leave, and the organizer can remove attendees. The organizer row is never
-- deleted this way: an event without its organizer as member is not valid, so the
-- organizer deletes the event instead.
create policy "Attendees can leave and organizers can remove them"
on public.event_members for delete
to authenticated
using (
  role = 'attendee'
  and (user_id = (select auth.uid()) or public.is_event_organizer(event_id))
);

-- Privileges: which operations and columns. organizer_id, invite_code, id and the
-- timestamps are left out of insert and update, so they always come from the defaults,
-- the trigger or a function (the invite code is regenerated with a function in a later
-- migration).
revoke all on table public.events from anon, authenticated;
grant select, delete on table public.events to authenticated;
grant insert (title, description, starts_at, ends_at, place_name, place_lat, place_lng)
  on table public.events to authenticated;
grant update (title, description, starts_at, ends_at, place_name, place_lat, place_lng)
  on table public.events to authenticated;

revoke all on table public.event_members from anon, authenticated;
grant select, delete on table public.event_members to authenticated;
grant update (rsvp) on table public.event_members to authenticated;
