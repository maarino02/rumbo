-- Invitations: an event is joined with the invite_code of its link. A non-member cannot
-- read the event, so these functions are security definer: they look the code up without
-- the policies and expose only what the invitation needs.
--
-- Guessing a code is not a practical attack (96 random bits), and the functions do not
-- help: an unknown code returns no rows or the same error as a code of an event you
-- cannot manage, so a call never reveals whether an event exists.

-- What the invited user sees before joining. No rows when the code does not exist.
-- The description and the member list are left out: they are for members only.
create function public.event_preview(code text)
returns table (
  title text,
  starts_at timestamptz,
  ends_at timestamptz,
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

-- Adds the caller to the event as an attendee and returns the event id. Joining an event
-- you already belong to is not an error: it returns the id again, so opening the same
-- link twice just takes you to the event.
-- P0002 (no_data_found) is the error code the app reads for an invalid link.
create function public.join_event(code text)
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
  where invite_code = code;

  if joined_event_id is null then
    raise exception 'Invalid invitation code' using errcode = 'P0002';
  end if;

  insert into public.event_members (event_id, user_id)
  values (joined_event_id, (select auth.uid()))
  on conflict (event_id, user_id) do nothing;

  return joined_event_id;
end;
$$;

-- Replaces the code of an event, so the old link stops working. Only for its organizer:
-- authenticated cannot update invite_code directly (no column privilege).
create function public.regenerate_invite_code(eid uuid)
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  new_code text;
begin
  update public.events
  set invite_code = public.new_invite_code()
  where id = eid and organizer_id = (select auth.uid())
  returning invite_code into new_code;

  -- Same error whether the event does not exist or the caller is not its organizer.
  if new_code is null then
    raise exception 'Event not found' using errcode = 'P0002';
  end if;

  return new_code;
end;
$$;

-- Only signed-in users: whoever opens a link without a session signs in first.
revoke execute on function public.event_preview(text) from public, anon;
revoke execute on function public.join_event(text) from public, anon;
revoke execute on function public.regenerate_invite_code(uuid) from public, anon;
grant execute on function public.event_preview(text) to authenticated;
grant execute on function public.join_event(text) to authenticated;
grant execute on function public.regenerate_invite_code(uuid) to authenticated;
