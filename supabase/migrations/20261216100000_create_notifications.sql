-- Notifications waiting to be sent, and sent ones (ADR-0005). Triggers write one row per
-- recipient in the same transaction as the change it tells about: both are saved, or
-- neither is. A job sends them afterwards.
--
-- Only ids are stored. The text is written when the notification is sent, with the data of
-- that moment, so a renamed event is announced with its new title.

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  -- The recipient.
  user_id uuid not null,
  event_id uuid not null,
  kind text not null check (kind in ('poll_opened', 'poll_closed', 'member_joined')),
  poll_id uuid references public.polls (id) on delete cascade,
  -- Who joined.
  actor_id uuid,
  created_at timestamptz not null default now(),
  -- NULL while it is waiting to be sent.
  sent_at timestamptz,
  -- NULL until the recipient sees it. iOS has no push: the app shows what is unseen when
  -- it comes back to the foreground.
  seen_at timestamptz,
  -- Both people are members of the event. Leaving it, or deleting the event or the
  -- account, deletes the membership and with it the notifications: nobody hears about an
  -- event they have left, or that someone who has already gone has joined.
  foreign key (event_id, user_id)
    references public.event_members (event_id, user_id) on delete cascade,
  foreign key (event_id, actor_id)
    references public.event_members (event_id, user_id) on delete cascade,
  -- Each kind has what it needs and nothing else.
  check ((kind in ('poll_opened', 'poll_closed')) = (poll_id is not null)),
  check ((kind = 'member_joined') = (actor_id is not null))
);

comment on table public.notifications is
  'Outbox of notifications, one row per recipient. Written by triggers, visible only to the recipient.';

-- The notifications of a user. With event_id, it also serves the cascade from
-- event_members; the next two serve the other cascades.
create index notifications_user_id_event_id_idx
  on public.notifications (user_id, event_id);
create index notifications_event_id_actor_id_idx
  on public.notifications (event_id, actor_id) where actor_id is not null;
create index notifications_poll_id_idx
  on public.notifications (poll_id) where poll_id is not null;
-- What is waiting to be sent, oldest first.
create index notifications_pending_idx
  on public.notifications (created_at) where sent_at is null;

-- The trigger functions are security definer: they write rows for other people, which no
-- user may do. Nobody is told about what they did themselves. auth.uid() is NULL when a
-- job makes the change, and then "is distinct from" leaves nobody out ("<>" would leave
-- out everyone).

-- A poll was opened: tells the members, whatever they answered. A new date may suit
-- someone who said they were not going.
create function public.notify_poll_opened()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.notifications (user_id, event_id, kind, poll_id)
  select m.user_id, new.event_id, 'poll_opened', new.id
  from public.event_members m
  where m.event_id = new.event_id
    and m.user_id is distinct from (select auth.uid());
  return null;
end;
$$;

-- A poll was closed, by the job or by its organizer: tells the members the result. With
-- no votes there is no result, and only the organizer has something to decide.
create function public.notify_poll_closed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.notifications (user_id, event_id, kind, poll_id)
  select m.user_id, new.event_id, 'poll_closed', new.id
  from public.event_members m
  where m.event_id = new.event_id
    and m.user_id is distinct from (select auth.uid())
    and (new.winning_option_id is not null or m.role = 'organizer');
  return null;
end;
$$;

-- Someone joined: tells the organizer.
create function public.notify_member_joined()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.notifications (user_id, event_id, kind, actor_id)
  select m.user_id, new.event_id, 'member_joined', new.user_id
  from public.event_members m
  where m.event_id = new.event_id
    and m.role = 'organizer';
  return null;
end;
$$;

create trigger notify_poll_opened
after insert on public.polls
for each row execute function public.notify_poll_opened();

create trigger notify_poll_closed
after update of closed_at on public.polls
for each row when (old.closed_at is null and new.closed_at is not null)
execute function public.notify_poll_closed();

-- Not for the organizer, who becomes a member by creating the event.
create trigger notify_member_joined
after insert on public.event_members
for each row when (new.role = 'attendee')
execute function public.notify_member_joined();

alter table public.notifications enable row level security;

create policy "Users can read their own notifications"
on public.notifications for select
to authenticated
using (user_id = (select auth.uid()));

create policy "Users can mark their own notifications as seen"
on public.notifications for update
to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

-- Only seen_at can be written: the rest is up to the triggers and the job.
revoke all on table public.notifications from anon, authenticated;
grant select on table public.notifications to authenticated;
grant update (seen_at) on table public.notifications to authenticated;

revoke execute on function public.notify_poll_opened() from public, anon, authenticated;
revoke execute on function public.notify_poll_closed() from public, anon, authenticated;
revoke execute on function public.notify_member_joined() from public, anon, authenticated;
