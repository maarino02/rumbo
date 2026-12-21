-- Chat of an event: its members read it and write in it, at any time, also after the event
-- has ended. Messages cannot be edited, and each member can only delete their own.

create table public.messages (
  -- Sequential, unlike the other published tables: it orders the chat and makes paging
  -- cheap. Realtime sends it to every subscriber when a message is deleted (ADR-0003), and
  -- a number says nothing about who wrote it or where.
  id bigint generated always as identity primary key,
  event_id uuid not null references public.events (id) on delete cascade,
  -- The author. The default fills in the caller, and the policies only accept the caller.
  -- It points to profiles, not to event_members: messages stay when their author leaves.
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  -- At least one character that is not white space (\S), so a message is never blank.
  body text not null check (char_length(body) between 1 and 1000 and body ~ '\S'),
  created_at timestamptz not null default now()
);

comment on table public.messages is
  'Chat of an event. Visible to its members; each one writes and deletes their own messages.';

-- The latest messages of an event, and the cascade when it is deleted.
create index messages_event_id_id_idx on public.messages (event_id, id);
-- The rate limit below, and the cascade when an account is deleted.
create index messages_user_id_created_at_idx on public.messages (user_id, created_at);

-- At most 20 messages per user in the last minute, counting all their events, so nobody
-- can fill the database. It takes no lock: requests at the same time do not see each other
-- and a few extra messages may get in, which is enough for this purpose. Several rows in
-- one insert do count: a volatile trigger function sees the previous ones.
-- security definer: the policies would hide the messages in events the caller has left.
create function public.limit_message_rate()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (
    select count(*) from public.messages m
    where m.user_id = new.user_id
      and m.created_at > now() - interval '1 minute'
  ) >= 20 then
    -- The Data API turns the code PT429 into the HTTP status 429, Too Many Requests.
    raise exception 'Too many messages in the last minute' using errcode = 'PT429';
  end if;
  return new;
end;
$$;

create trigger limit_message_rate
before insert on public.messages
for each row execute function public.limit_message_rate();

revoke execute on function public.limit_message_rate() from public, anon, authenticated;

-- Row-Level Security on messages. No update: messages cannot be edited.
alter table public.messages enable row level security;

create policy "Members can read the messages of their events"
on public.messages for select
to authenticated
using (private.is_event_member(event_id));

create policy "Members can write messages in their events"
on public.messages for insert
to authenticated
with check (user_id = (select auth.uid()) and private.is_event_member(event_id));

-- Only while they are members: whoever leaves loses access to the whole chat.
create policy "Members can delete their own messages"
on public.messages for delete
to authenticated
using (user_id = (select auth.uid()) and private.is_event_member(event_id));

-- Privileges: which operations and columns. The id, the author and the time come from
-- their defaults.
revoke all on table public.messages from anon, authenticated;
grant select, delete on table public.messages to authenticated;
grant insert (event_id, body) on table public.messages to authenticated;

-- Publication. The app filters by event_id; a delete event only carries the id.
alter publication supabase_realtime add table public.messages;
