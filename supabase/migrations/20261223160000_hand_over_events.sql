-- Deleting an account (ADR-0011): the events it organized go to the member who has been
-- there longest, instead of being deleted for everybody by the cascade of
-- events.organizer_id.

-- Runs before the profile is deleted, in the same transaction: the cascade of
-- events.organizer_id that follows no longer finds the events handed over, and still
-- deletes the ones nobody else was in. The member row of the old organizer goes with the
-- cascade of event_members.user_id.
-- security definer: it changes rows of other people, and the role is not in the column
-- privileges of anybody. Nothing fires on a change of organizer_id or role.
create function public.hand_over_events()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- distinct on keeps the first row of each event in the order by: the member who joined
  -- first, and the lowest id when two joined at the same time.
  with heirs as (
    select distinct on (m.event_id) m.event_id, m.user_id
    from public.events e
    join public.event_members m on m.event_id = e.id
    where e.organizer_id = old.id and m.user_id <> old.id
    order by m.event_id, m.joined_at, m.user_id
  ),
  promoted as (
    update public.event_members m
    set role = 'organizer'
    from heirs h
    where m.event_id = h.event_id and m.user_id = h.user_id
  )
  update public.events e
  set organizer_id = h.user_id
  from heirs h
  where e.id = h.event_id;

  return old;
end;
$$;

create trigger hand_over_events
before delete on public.profiles
for each row execute function public.hand_over_events();

-- Only a trigger: nobody calls it through the API.
revoke execute on function public.hand_over_events() from public, anon, authenticated;
