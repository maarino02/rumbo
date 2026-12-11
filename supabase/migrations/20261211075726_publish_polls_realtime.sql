-- Real-time updates for the polls of an event and for the event itself (ADR-0003):
-- the app subscribes to these tables with a filter on the event it shows.

-- A vote only knows its option, and Realtime can only filter on a column of the row
-- itself. event_id is a copy of the event of the option, so the app can subscribe to
-- the votes of one event: without it, every vote in the database would be checked
-- against the read policy of every subscriber.
alter table public.poll_votes
  add column event_id uuid references public.events (id) on delete cascade;

update public.poll_votes v
set event_id = p.event_id
from public.poll_options o
join public.polls p on p.id = o.poll_id
where o.id = v.option_id;

alter table public.poll_votes alter column event_id set not null;

-- The cascade when an event is deleted.
create index poll_votes_event_id_idx on public.poll_votes (event_id);

-- Fills in event_id from the option, overwriting whatever the insert gave: the value
-- is always the event of the option. Clients cannot write the column anyway (it is not
-- in the insert grant), and votes are never updated, so it cannot drift either.
-- security definer: it must find the event even when the caller cannot read the
-- option, so that the policy, which runs after this trigger, rejects the vote with
-- the usual 42501 instead of a not-null error.
create function public.set_vote_event_id()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  select p.event_id into new.event_id
  from public.poll_options o
  join public.polls p on p.id = o.poll_id
  where o.id = new.option_id;

  -- Unknown option: the same error the foreign key on option_id would raise.
  if new.event_id is null then
    raise foreign_key_violation using
      message = format('poll option %s does not exist', new.option_id);
  end if;

  return new;
end;
$$;

create trigger set_vote_event_id
before insert on public.poll_votes
for each row execute function public.set_vote_event_id();

revoke execute on function public.set_vote_event_id() from public, anon, authenticated;

-- Publication. The other tables of ADR-0003 join it in the phases that use them.
-- poll_options is left out: options are created with their poll and never change, so
-- the app loads them again when a change to polls arrives.
alter publication supabase_realtime
  add table public.events, public.polls, public.poll_votes;
