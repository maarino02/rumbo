-- What each member has read of the chat of an event, whether they muted it, and one
-- grouped notification per event until they open the chat again (ADR-0009).

-- What has been read -----------------------------------------------------------------------

-- One row per member and event, private to that member. Not in event_members: that table
-- is published in real time, and every read would make every open app load it again. Not
-- published either, so it needs no opaque primary key (ADR-0003).
create table public.chat_reads (
  event_id uuid not null,
  user_id uuid not null default auth.uid(),
  -- The newest message read. The ids of messages are sequential, so everything up to it
  -- has been read. 0 means nothing.
  last_read_id bigint not null default 0 check (last_read_id >= 0),
  -- Only the chat: a cancelled event or a new time is still told.
  muted boolean not null default false,
  primary key (event_id, user_id),
  -- Leaving the event deletes the row: whoever joins again starts from scratch.
  foreign key (event_id, user_id)
    references public.event_members (event_id, user_id) on delete cascade
);

comment on table public.chat_reads is
  'What each member has read of the chat of an event, and whether they muted it. Private to that member.';

-- The cascade when an account is deleted goes through event_members, whose unique key
-- starts with event_id: the primary key here serves it.

alter table public.chat_reads enable row level security;

create policy "Users can read their own chat reads"
on public.chat_reads for select
to authenticated
using (user_id = (select auth.uid()));

create policy "Members can keep track of the chats of their events"
on public.chat_reads for insert
to authenticated
with check (user_id = (select auth.uid()) and private.is_event_member(event_id));

create policy "Users can update their own chat reads"
on public.chat_reads for update
to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

-- The user comes from its default. Writing it by hand can only go backwards for oneself,
-- which the functions below avoid for the app.
revoke all on table public.chat_reads from anon, authenticated;
grant select on table public.chat_reads to authenticated;
grant insert (event_id, last_read_id, muted) on table public.chat_reads to authenticated;
grant update (last_read_id, muted) on table public.chat_reads to authenticated;

-- A new kind of notification ---------------------------------------------------------------

alter table public.notifications
  drop constraint notifications_kind_check,
  add constraint notifications_kind_check check (kind in (
    'poll_opened', 'poll_closed', 'member_joined',
    'event_changed', 'event_cancelled', 'event_reminder',
    'chat_message'
  ));

-- One chat notification per member and event until they open the chat: ten messages are
-- one push, sent or not. Opening the chat marks it as seen, and the next message makes a
-- new one.
create unique index notifications_unseen_chat_idx
  on public.notifications (event_id, user_id)
  where kind = 'chat_message' and seen_at is null;

-- A message was written: tells the members, except its author and who muted the chat.
-- Also after the event has ended or was cancelled: the chat stays open.
create function public.notify_chat_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.notifications (user_id, event_id, kind)
  select m.user_id, new.event_id, 'chat_message'
  from public.event_members m
  left join public.chat_reads r on r.event_id = m.event_id and r.user_id = m.user_id
  where m.event_id = new.event_id
    and m.user_id <> new.user_id
    and not coalesce(r.muted, false)
  on conflict (event_id, user_id)
    where kind = 'chat_message' and seen_at is null
  do nothing;
  return null;
end;
$$;

create trigger notify_chat_message
after insert on public.messages
for each row execute function public.notify_chat_message();

revoke execute on function public.notify_chat_message() from public, anon, authenticated;

-- What the app calls -------------------------------------------------------------------------

-- The three are security invoker: the policies above, and those of messages and
-- notifications, already allow all they do. A caller who is not a member is rejected by
-- the insert policy of chat_reads.

-- Marks the chat of an event as read up to the message up_to, and its notification as
-- seen. It never goes backwards, so two calls that arrive out of order do no harm, and it
-- never goes past the newest message, so a wrong number cannot hide the next ones.
create function public.mark_chat_read(eid uuid, up_to bigint)
returns void
language sql
volatile
security invoker
set search_path = ''
as $$
  insert into public.chat_reads as r (event_id, last_read_id)
  values (
    eid,
    least(
      greatest(up_to, 0),
      coalesce((select max(m.id) from public.messages m where m.event_id = eid), 0)
    )
  )
  on conflict (event_id, user_id) do update
  set last_read_id = greatest(r.last_read_id, excluded.last_read_id);

  update public.notifications
  set seen_at = now()
  where event_id = eid
    and user_id = (select auth.uid())
    and kind = 'chat_message'
    and seen_at is null;
$$;

-- Mutes or unmutes the chat of an event. A notification already waiting is still sent.
create function public.set_chat_muted(eid uuid, mute boolean)
returns void
language sql
volatile
security invoker
set search_path = ''
as $$
  insert into public.chat_reads as r (event_id, muted)
  values (eid, mute)
  on conflict (event_id, user_id) do update
  set muted = excluded.muted;
$$;

-- The unread messages of each event of the caller, and whether they muted it. Only
-- messages from others, written since the caller joined. It stops counting at 100, so it
-- never reads a whole chat: the app shows "99+".
create function public.chat_unread_counts()
returns table (event_id uuid, unread integer, muted boolean)
language sql
stable
security invoker
set search_path = ''
as $$
  select
    m.event_id,
    (
      select count(*)::integer
      from (
        select 1
        from public.messages msg
        where msg.event_id = m.event_id
          and msg.id > coalesce(r.last_read_id, 0)
          and msg.user_id <> m.user_id
          and msg.created_at >= m.joined_at
        limit 100
      ) newer
    ),
    coalesce(r.muted, false)
  from public.event_members m
  left join public.chat_reads r on r.event_id = m.event_id and r.user_id = m.user_id
  where m.user_id = (select auth.uid())
  order by m.event_id;
$$;

revoke execute on function public.mark_chat_read(uuid, bigint) from public, anon;
revoke execute on function public.set_chat_muted(uuid, boolean) from public, anon;
revoke execute on function public.chat_unread_counts() from public, anon;
grant execute on function public.mark_chat_read(uuid, bigint) to authenticated;
grant execute on function public.set_chat_muted(uuid, boolean) to authenticated;
grant execute on function public.chat_unread_counts() to authenticated;
