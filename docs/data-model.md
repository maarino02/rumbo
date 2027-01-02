# Data model

This document describes the PostgreSQL data model of Rumbo: entities, relationships,
integrity constraints, initial indexes, Row-Level Security policies, real-time
publication and scheduled jobs. The database runs on Supabase, which also provides
`auth.users`.

## Entity-relationship diagram

```mermaid
erDiagram
    AUTH_USERS ||--|| PROFILES : "has"
    PROFILES ||--o{ EVENTS : "organizes"
    PROFILES ||--o{ EVENT_MEMBERS : "joins"
    EVENTS ||--|{ EVENT_MEMBERS : "has"
    EVENTS ||--o{ POLLS : "has"
    POLLS ||--|{ POLL_OPTIONS : "offers"
    POLL_OPTIONS ||--o{ POLL_VOTES : "receives"
    PROFILES ||--o{ POLL_VOTES : "casts"
    EVENTS ||--o{ LIVE_LOCATIONS : "tracks"
    PROFILES ||--o{ LIVE_LOCATIONS : "shares"
    EVENTS ||--o{ MESSAGES : "has"
    PROFILES ||--o{ MESSAGES : "writes"
    PROFILES ||--o{ PUSH_DEVICES : "registers"
    EVENT_MEMBERS ||--o{ NOTIFICATIONS : "receives"
    EVENT_MEMBERS ||--o| CHAT_READS : "keeps track of the chat"
    POLLS ||--o{ NOTIFICATIONS : "announces"
    EVENTS ||--o{ EVENTS : "is repeated by"
    EVENTS ||--o{ NOTIFICATIONS : "is offered in"

    PROFILES {
        uuid id PK "= auth.users.id"
        text display_name
        text avatar_path "nullable, Storage path"
        timestamptz created_at
        timestamptz updated_at
    }
    EVENTS {
        uuid id PK
        uuid organizer_id FK
        text title
        text description "nullable"
        timestamptz starts_at "NULL while the date is voted"
        timestamptz ends_at "NULL while the date is voted"
        boolean open_ended "no end time chosen"
        text place_name "nullable"
        float8 place_lat "nullable"
        float8 place_lng "nullable"
        text invite_code UK
        timestamptz cancelled_at "NULL unless cancelled"
        uuid repeated_from FK "nullable, the event it repeats"
        timestamptz created_at
        timestamptz updated_at
    }
    EVENT_MEMBERS {
        uuid id PK
        uuid event_id FK "unique with user_id"
        uuid user_id FK
        text role "organizer | attendee"
        text rsvp "going | not_going | maybe, NULL = no answer"
        timestamptz joined_at
    }
    POLLS {
        uuid id PK
        uuid event_id FK
        text kind "date | place"
        timestamptz closes_at
        timestamptz closed_at "NULL while open"
        uuid winning_option_id FK "nullable"
        timestamptz created_at
    }
    POLL_OPTIONS {
        uuid id PK
        uuid poll_id FK "with kind, to polls (id, kind)"
        text kind "date | place, same as the poll"
        smallint position "1-10, order and tie-break"
        timestamptz starts_at "date polls"
        timestamptz ends_at "date polls"
        boolean open_ended "date polls, as in events"
        text place_name "place polls"
        float8 place_lat "place polls"
        float8 place_lng "place polls"
        timestamptz created_at
    }
    POLL_VOTES {
        uuid id PK
        uuid option_id FK "unique with user_id"
        uuid user_id FK
        uuid event_id FK "copied from the option"
        timestamptz created_at
    }
    LIVE_LOCATIONS {
        uuid id PK
        uuid event_id FK "unique with user_id"
        uuid user_id FK
        float8 lat
        float8 lng
        real accuracy_m
        text travel_mode "walking, cycling, driving"
        int distance_m "nullable, from the route service"
        int eta_s "nullable, from the route service"
        timestamptz updated_at
    }
    MESSAGES {
        bigint id PK
        uuid event_id FK
        uuid user_id FK
        text body
        timestamptz created_at
    }
    NOTIFICATIONS {
        uuid id PK
        uuid user_id FK "recipient"
        uuid event_id FK
        text kind "poll_*, member_joined, event_*, chat_message"
        uuid poll_id FK "nullable, only for polls"
        uuid actor_id FK "nullable, who joined"
        uuid repeat_id FK "only for event_repeated, the new event"
        boolean date_changed "only for event_changed"
        boolean place_changed "only for event_changed"
        timestamptz event_starts_at "only for event_reminder"
        timestamptz created_at
        timestamptz claimed_at "nullable, last taken to be sent"
        timestamptz sent_at "NULL while pending"
        timestamptz seen_at "nullable"
    }
    CHAT_READS {
        uuid event_id PK
        uuid user_id PK
        bigint last_read_id "0 = nothing read"
        boolean muted
    }
    PUSH_DEVICES {
        uuid id PK
        text installation_id UK "Firebase Installation ID"
        uuid user_id FK
        text platform "android | web"
        timestamptz updated_at
    }
```

## Entities

| Entity | Purpose | Design notes |
|---|---|---|
| `profiles` | Public data of a user. | One row per `auth.users` row, created by a trigger on sign-up. Supabase owns `auth.users`; the app never writes to it directly. |
| `events` | A meetup. | Date and place can be empty while a poll decides them. An event without an end time (`open_ended`) still stores one, 8 hours after the start, because the location window must close; the app does not show it. A cancelled event (`cancelled_at`) stays visible, but cannot be edited or joined. `invite_code` is a random token used in the invitation link. An event can repeat another one of the same organizer (`repeated_from`, [ADR-0010](adr/0010-repeat-an-event.md)): the members of the old one are told and can join with its invitation. |
| `event_members` | Who belongs to an event. | The central table: being a member is what grants access to everything else in the event. Holds the role and the attendance answer. |
| `polls` | A date or place vote. | At most one open poll of each kind per event, and only for what the event does not have yet. Closed by a job or by its organizer; the winner is copied to the event. |
| `poll_options` | The choices of a poll. | Date options fill `starts_at`/`ends_at`; place options fill the place columns. They cannot change once created: that would change the meaning of the votes. |
| `poll_votes` | A member's votes. | Approval voting: a member can vote for several options of the same poll. |
| `live_locations` | Last known position of an attendee on the way. | One row per member and event, overwritten on every update: there is no location history. `arrived_at` is set when the attendee says they have arrived, and cleared if they share again. |
| `messages` | Event chat. | Ordered by `id`. |
| `chat_reads` | What each member has read of the chat of an event, and whether they muted it ([ADR-0009](adr/0009-chat-notifications.md)). | One row per member and event, private to that member and not published in real time. `last_read_id` is the newest message read: the ids are sequential. |
| `notifications` | What a member has to be told: the outbox of [ADR-0005](adr/0005-push-notifications.md). | One row per recipient, written by triggers in the same transaction as the change, or by a job for the reminders ([ADR-0008](adr/0008-alerts-about-an-event.md)). Only ids: the text is written when it is sent. |
| `push_devices` | Installations of the app that receive push notifications. | Android and web only (FCM); devices without push show the unseen `notifications` inside the app ([ADR-0006](adr/0006-news-without-push.md)). A device belongs to the last account that signed in on it. |

## Integrity constraints

| Table | Constraint | Guarantees |
|---|---|---|
| `profiles` | `CHECK (char_length(display_name) BETWEEN 1 AND 50 AND display_name !~ '^\s\|\s$')` | A name is always shown, with no whitespace at either end. |
| `profiles` | `CHECK (avatar_path IS NULL OR avatar_path = id::text \|\| '/avatar')` | A profile can only point to its own photo, never to another user's. |
| `events` | `CHECK (char_length(title) BETWEEN 1 AND 100 AND title !~ '^\s\|\s$')` | Non-empty, bounded titles with no whitespace at either end. |
| `events` | `CHECK (char_length(description) BETWEEN 1 AND 1000)` and `CHECK (char_length(place_name) BETWEEN 1 AND 200)` | Bounded texts; "none" is always `NULL`, never an empty string. |
| `events` | `CHECK ((starts_at IS NULL) = (ends_at IS NULL))` | Both dates or none. |
| `events` | `CHECK (ends_at > starts_at)` | An event ends after it starts. |
| `events`, `poll_options` | `CHECK (NOT open_ended OR (starts_at IS NOT NULL AND ends_at - starts_at = interval '8 hours'))` | Without an end time, the hidden one is always 8 hours after the start: `open_ended` cannot stretch the location window. |
| `events` | `CHECK ((place_lat IS NULL) = (place_lng IS NULL))`, plus ranges −90..90 and −180..180 | Valid coordinates or none. |
| `events` | `UNIQUE (invite_code)` | Each link points to one event. |
| `event_members` | `UNIQUE (event_id, user_id)` | A user is a member of an event at most once. |
| `event_members` | `CHECK (role IN ('organizer', 'attendee'))` and `CHECK (rsvp IN ('going', 'not_going', 'maybe'))` | Valid values even when writing outside the app. |
| `polls` | `CHECK (kind IN ('date', 'place'))` | Valid poll kinds. |
| `polls` | Unique partial index on `(event_id, kind) WHERE closed_at IS NULL` | One open poll of each kind per event. A poll whose time is up still counts until the job closes it. |
| `polls` | `CHECK (winning_option_id IS NULL OR closed_at IS NOT NULL)` | Only a closed poll has a winner. |
| `polls` | `FOREIGN KEY (winning_option_id, id) REFERENCES poll_options (id, poll_id)` | The winner is one of the poll's own options. |
| `poll_options` | `FOREIGN KEY (poll_id, kind) REFERENCES polls (id, kind)` | Every option has the kind of its poll. A `CHECK` cannot read another table, so `kind` is copied and kept equal by this key. |
| `poll_options` | `CHECK` on `kind`: dates and no place, or a name or a point and no dates | A date option has a start and an end; a place option has a name, a point or both. |
| `poll_options` | `CHECK (ends_at > starts_at)`, plus the place rules of `events` | Valid date and place options. |
| `poll_options` | `UNIQUE (poll_id, position)`, `CHECK (position BETWEEN 1 AND 10)` | A fixed order, which also breaks ties between place options. |
| `poll_votes` | `UNIQUE (option_id, user_id)` | One vote per member and option. |
| `poll_votes` | `event_id` filled in by the trigger `set_vote_event_id` | The event of the option, so real-time subscriptions can filter votes by event. Not granted to clients, and votes are never updated. |
| `live_locations` | `UNIQUE (event_id, user_id)` | Only one position per member and event: history is impossible by design. Updates are upserts on this key. |
| `live_locations` | Latitude and longitude ranges, `accuracy_m >= 0`, `distance_m >= 0`, `eta_s >= 0` | Valid positions and routes. |
| `live_locations` | `CHECK (travel_mode IN ('walking', 'cycling', 'driving'))` | The modes the route service computes. |
| `messages` | `CHECK (char_length(body) BETWEEN 1 AND 1000 AND body ~ '\S')` | Bounded messages, never blank. |
| `notifications` | `FOREIGN KEY (event_id, user_id)` and `(event_id, actor_id) REFERENCES event_members (event_id, user_id) ON DELETE CASCADE` | Both the recipient and who joined are members. When one leaves, the notification goes too. |
| `notifications` | `CHECK` on `kind`: a poll for `poll_opened` and `poll_closed`, an actor for `member_joined`, what changed for `event_changed`, a start for `event_reminder` | Each kind has what it needs and nothing else. |
| `notifications` | Partial `UNIQUE (event_id, user_id)` for an `event_changed` not taken to be sent | A second change joins the one that is waiting. |
| `notifications` | Partial `UNIQUE (event_id, user_id, event_starts_at)` for `event_reminder` | One reminder per member and start, however many times the job runs. |
| `notifications` | Partial `UNIQUE (event_id, user_id)` for an unseen `chat_message` | One chat notification per member and event until the chat is opened. |
| `notifications` | `CHECK ((kind = 'event_repeated') = (repeat_id IS NOT NULL))`; `repeat_id REFERENCES events ON DELETE CASCADE` | A repetition says which event is new. Deleting it deletes the notification. |
| `events` | `repeated_from REFERENCES events ON DELETE SET NULL` | Deleting the old event leaves the new one. |
| `chat_reads` | `FOREIGN KEY (event_id, user_id) REFERENCES event_members (event_id, user_id) ON DELETE CASCADE` | Only members keep track of a chat. Leaving the event deletes the row. |
| `push_devices` | `UNIQUE (installation_id)` | A device belongs to one account at a time. |
| `push_devices` | `CHECK (char_length(installation_id) BETWEEN 1 AND 200)` | Bounded, but with no fixed format: Firebase can change it. |
| `push_devices` | `CHECK (platform IN ('android', 'web'))` | Only platforms that use FCM. |

All foreign keys to `events` use `ON DELETE CASCADE`: deleting an event removes its
members, polls, votes, positions, messages and notifications. Foreign keys to `profiles` cascade from
`auth.users`, so deleting an account removes its data. Before that, a trigger hands over
each event the account organized to the member who has been there longest, who becomes its
organizer; only the events with no other member are deleted
([ADR-0011](adr/0011-delete-an-account.md)).

## Initial indexes

Primary keys and unique constraints already create their own indexes. These are added
for the queries the app and the policies run most often:

| Index | Used by |
|---|---|
| `event_members (user_id)` | "My events" list (the unique key starts with `event_id`, which already serves the membership check). |
| `events (organizer_id)` | Events I organize. |
| `polls (closes_at) WHERE closed_at IS NULL` | The job that closes expired polls. |
| `poll_options (poll_id)` | Loading the options of a poll. |
| `poll_votes (user_id)` | Deleting the votes of an account, or of a member who leaves an event. |
| `poll_votes (event_id)` | The cascade when an event is deleted. |
| `messages (event_id, id)` | Loading the latest messages of an event. |
| `messages (user_id, created_at)` | The limit of messages per minute, and the cascade when an account is deleted. |
| `notifications (user_id, event_id)` | The notifications of a user, and the cascade when a member leaves. |
| `notifications (event_id, actor_id)` and `(poll_id)`, where not null | The cascades when who joined leaves, or a poll is deleted. |
| `notifications (created_at) WHERE sent_at IS NULL` | The job that sends what is pending. |
| `events (starts_at) WHERE cancelled_at IS NULL` | The job that writes the reminders. |
| `push_devices (user_id)` | Sending a notification to a user, and the cascade when an account is deleted. |

## Row-Level Security

Row-Level Security is enabled on every table: without a policy that allows it, nobody
can read or write anything. Almost every policy comes down to two questions, answered by
two helper functions:

```sql
-- Is the current user a member of the event?
create function private.is_event_member(eid uuid)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.event_members
    where event_id = eid and user_id = (select auth.uid())
  );
$$;

-- Is the location window of the event open right now (server clock)?
-- [start - 1 hour, end + 1 hour); false for an event without dates.
create function private.location_window_open(eid uuid)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select coalesce(
    (
      select e.cancelled_at is null
        and now() >= e.starts_at - interval '1 hour'
        and now() < e.ends_at + interval '1 hour'
      from public.events e
      where e.id = eid
    ),
    false
  );
$$;
```

Both are `security definer` so that the policy on `event_members` can query
`event_members` without infinite recursion, and use an empty `search_path` so that they
cannot be tricked with objects from another schema. They live in the `private` schema,
which the Data API does not expose: only the policies call them, and in `public` any
signed-in user could also call them at `/rest/v1/rpc/<name>`. Signed-in users have
`usage` on `private`, because the policies run as them.

| Table | Read | Insert | Update | Delete |
|---|---|---|---|---|
| `profiles` | Myself, or someone I share an event with | Trigger on sign-up | Myself | Cascade from `auth.users` |
| `events` | Members (and the organizer, see below) | Any user, with `organizer_id` = me; `repeated_from` only an event I organize | Organizer, unless cancelled | Organizer, if it is over, has no other members or was cancelled 24 hours ago |
| `event_members` | Members of the event | Not directly: trigger and `join_event()` | Myself, `rsvp` column only | Attendees only: myself (leave) or the organizer (remove) |
| `polls` | Members | Organizer, closing in the future, only for what the event lacks, unless cancelled | — (closed by a function) | Organizer |
| `poll_options` | Members | Organizer, while the poll is open; date options start after it closes | — | — (with their poll) |
| `poll_votes` | Members | Myself, as a member, while the poll is open | — | Myself, while the poll is open |
| `live_locations` | Members, while the window is open; my own row always | Myself, as a member, while the window is open, unless I answered `not_going` | Same as insert, position columns only | Myself, at any time |
| `messages` | Members | Myself, as a member, at most 20 per minute | — | Myself, as a member |
| `notifications` | Myself | — (triggers) | Myself, `seen_at` column only | — |
| `chat_reads` | Myself | Myself, as a member | Myself, `last_read_id` and `muted` columns only | — (with the membership) |
| `push_devices` | Myself | — (`register_device()`) | — (`register_device()`) | Myself |
| `storage.objects` (bucket `avatars`) | Myself, or someone I share an event with | Myself, only `<my id>/avatar` | Same as insert | Myself |

- Policies call `(select auth.uid())` instead of `auth.uid()` so that PostgreSQL
  evaluates it once per query instead of once per row.
- The time window uses `now()`, the server clock: changing the phone's clock does not
  open it.
- Members cannot promote themselves: the `authenticated` role only has
  `UPDATE (rsvp)` on `event_members`.
- The read policy on `events` also lets the organizer through (`organizer_id = me`):
  in `INSERT ... RETURNING` the new row is checked before the trigger that adds the
  organizer to `event_members` runs.
- `organizer_id` and `invite_code` cannot be written by the client: they are left out of
  the column privileges and come from their defaults (`auth.uid()` and
  `new_invite_code()`). `cancelled_at` is only written by `cancel_event()`.
- The organizer cannot leave their own event: they cancel it or delete it.
- Deleting an event deletes its notifications, so a coming event with other members has to
  be cancelled first: nobody is left waiting for an event that no longer exists.
- A poll is open while `closed_at IS NULL AND closes_at > now()`: the closing time holds
  to the second even if the job that sets `closed_at` runs up to a minute later. Voting
  goes through `private.can_vote(option_id)`, which checks membership and this condition
  in one query.
- Polls are created with `create_poll()`, which runs as the caller: the policies above
  still apply to it.
- Positions are saved with `share_location()`, an upsert on `(event_id, user_id)` that
  runs as the caller, so the policies above apply. Only the position columns can be
  updated: `event_id` and `user_id` never change, so a row cannot move to another event.
  PostgREST's own upsert (`Prefer: resolution=merge-duplicates`) cannot be used, because
  it also sets `event_id` on conflict.
- Each user can always read their own position: a `DELETE` with `WHERE` or `RETURNING`
  must also pass the read policy, so otherwise nobody could stop sharing once the
  window had closed.
- `arrived_at` is not in the column privileges: only `mark_arrived()` writes it, so the
  500 m rule cannot be skipped with a direct update. The rule prevents mistakes, not
  cheating: the position comes from the phone, as the arrival time does.
- The location window is half-open, `[start - 1 hour, end + 1 hour)`: the job that
  deletes expired positions uses its negation, so they never disagree about an instant.
- The `avatars` read policy casts the folder of the object name to `uuid` inside a
  `CASE`, after checking its format: PostgreSQL does not guarantee the evaluation order
  of `AND`/`OR`, and a failing cast would break every read of the bucket.
- The chat has no closing time: members can write after the event has ended. Someone who
  leaves can no longer read it or delete what they wrote, but their messages stay until
  the event or their account is deleted.
- Devices are only written by `register_device()`: a phone may still be registered by the
  previous account, and no policy could let the next one change that row.
- The invitation functions can only be called by signed-in users, and never reveal
  whether an event exists: guessing one of the 2^96 codes is not a practical attack.

## Real-time publication

These tables are added to the `supabase_realtime` publication, as decided in
[ADR-0003](adr/0003-realtime-with-postgres-changes.md): `live_locations`, `messages`,
`event_members`, `poll_votes`, `polls` and `events`. Each one joins in the phase that
uses it: `events`, `polls` and `poll_votes` in phase 4, `live_locations` and
`event_members` in phase 5, `messages` in phase 8.

The app subscribes with a filter on the event it shows (`event_id`, or `id` for
`events`), and Realtime can only filter on a column of the row itself. That is why
`poll_votes` keeps a copy of the event of its option. `poll_options` is not published:
options are created together with their poll and never change, so the app loads them
again when a change to `polls` arrives.

Realtime checks the read policy before sending an insert or an update, but delete events
cannot be checked and carry the primary key of the deleted row to any subscriber. That
is why every published table has a random `uuid` primary key (or the `bigint` id of
`messages`) and keeps its natural key, such as `(event_id, user_id)`, as a `UNIQUE`
constraint: a delete event never reveals who belonged to, shared their location in or
voted in which event.

## Functions and triggers

| Name | Kind | What it does |
|---|---|---|
| `handle_new_user()` | Trigger on `auth.users` insert | Creates the matching `profiles` row. |
| `add_organizer_as_member()` | Trigger on `events` insert | Adds the creator to `event_members` with role `organizer` and answer `going`. |
| `private.is_event_member(eid)`, `private.is_event_organizer(eid)` | `security definer` helpers | Used by the policies (see above). |
| `private.shares_event_with(uid)` | `security definer` helper | Whether the caller and `uid` belong to a common event. Used by the read policies of `profiles` and `avatars`. |
| `new_invite_code()` | Column default | 12 random bytes as base64url (16 characters). |
| `event_preview(code)` | `security definer` function | Returns title, dates, `open_ended`, place, organizer name and whether the caller is already a member, so a non-member can see what they are invited to. No rows for an unknown code, or for a cancelled event unless the caller is a member. |
| `join_event(code)` | `security definer` function | Checks the code, adds the caller as `attendee` and returns the event id. Joining twice returns the id again; an unknown code raises `P0002`, and so does the one of a cancelled event for someone who is not a member. |
| `regenerate_invite_code(eid)` | `security definer` function | Organizer only: replaces the code, so the old link stops working. Raises `P0002` whether the event does not exist or the caller is not its organizer. |
| `set_updated_at()` | Trigger | Keeps `updated_at` current. |
| `private.can_vote(oid)` | `security definer` helper | Whether the caller is a member of the event of the option and its poll is open. Used by the policies of `poll_votes`. |
| `set_vote_event_id()` | Trigger on `poll_votes` insert | Sets `event_id` to the event of the option, whatever the insert says. `security definer`, so a vote the policies reject still fails with `42501`, not with a missing `event_id`. |
| `delete_votes_of_former_member()` | Trigger on `event_members` delete | Someone who leaves an event, or is removed from it, takes back their votes in its polls that are not closed. Closed polls keep their votes. |
| `create_poll(eid, kind, closes_at, options)` | `security invoker` function | Creates a poll with 2 to 10 options (a JSON array, in order) in one transaction. Raises `22023` for a wrong number of options. |
| `private.close_poll(pid)` | `security definer` function | Picks the winner (most votes; on a tie, the earliest date or the first place option; no votes, no winner), marks the poll as closed and copies the winner to the event. Locks the poll row, so closing twice at once is harmless; a closed poll is left as it is. |
| `private.close_expired_polls()` | Function run by the job | Closes every poll whose time is up and returns how many. |
| `close_poll_now(pid)` | `security definer` function | "Close now" for the organizer. Raises `P0002` whether the poll does not exist or the caller is not its organizer; a closed poll is left as it is. |
| `protect_what_polls_decide()` | Trigger on `events` update | While a poll is not closed, the event cannot get that date or place by hand (`23514`). |
| `private.location_window_open(eid)` | `security definer` helper | Whether the location window of the event is open by the server clock (see above). Never for a cancelled event. Used by the policies of `live_locations`. |
| `share_location(eid, lat, lng, accuracy_m, travel_mode, distance_m, eta_s)` | `security invoker` function | Inserts the caller's position in the event, or overwrites it. Raises `42501` outside the window, for non-members and for members who answered `not_going`. |
| `mark_arrived(eid)` | `security definer` function | Sets `arrived_at` on the caller's position if it is at most 500 m away from the place of the event, in a straight line. Marking twice keeps the first time. Raises `P0002` if the caller is not sharing in that event, `42501` outside the window, and `23514` if they are too far or the event has no place on the map. |
| `clear_arrival()` | Trigger on `live_locations` update of `lat` or `lng` | Sharing a position again undoes the arrival. |
| `private.distance_m(lat_a, lng_a, lat_b, lng_b)` | Function | Straight-line distance in metres (haversine). Used by `mark_arrived()`. |
| `private.delete_expired_locations()` | Function run by the job | Deletes every position whose location window is closed and returns how many. |
| `delete_location_of_former_sharer()` | Triggers on `event_members` delete and on `rsvp` changing to `not_going` | Deletes that member's position at once. `security definer`, so it also works when the organizer removes an attendee. |
| `notify_poll_opened()` | Trigger on `polls` insert | Tells every member of the event, whatever they answered, except who opened the poll. |
| `notify_poll_closed()` | Trigger on `polls` update, when `closed_at` is set | Tells every member the result, except who closed the poll by hand. Without votes, only the organizer. |
| `notify_member_joined()` | Trigger on `event_members` insert of an attendee | Tells the organizer. |
| `cancel_event(eid)` | `security definer` function | Only for the organizer, and not once the event is over. Sets `cancelled_at`, and deletes the open polls and the positions. |
| `notify_event_changed()` | Trigger on `events` update of the date or the place | Tells every member except who made the change, unless the event is over or a poll is closing. Deletes the reminders of another start. |
| `notify_event_cancelled()` | Trigger on `events` update, when `cancelled_at` is set | Tells every member except the organizer, and deletes the changes and reminders of the event. |
| `notify_chat_message()` | Trigger on `messages` insert | Tells every member except the author and who muted the chat, once until they open it. Also after the event has ended or was cancelled. |
| `mark_chat_read(eid, up_to)` | `security invoker` function | Marks the chat as read up to a message, never backwards and never past the newest one, and its notification as seen. |
| `set_chat_muted(eid, mute)` | `security invoker` function | Mutes or unmutes the chat for the caller. Other notifications about the event still arrive. |
| `chat_unread_counts()` | `security invoker` function | For each event of the caller, the unread messages of others written since they joined, up to 100, and whether they muted it. |
| `notify_event_repeated()` | Trigger on `events` insert with `repeated_from` | Tells every member of the old event except its organizer, whatever they answered. |
| `event_repeat_code(eid)` | `security definer` function | The invitation code of a repetition, only for a member of the event it repeats, and only if it is not cancelled. `NULL` otherwise. |
| `private.remind_upcoming_events()` | Function run by the job | Writes a reminder for the events that start in 50 to 60 minutes, to everyone but those who are not going. Returns how many. |
| `claim_notifications(max_rows)` | `security definer` function, only for `service_role` | Takes the notifications that are waiting, from the last hour and not seen inside the app yet, and returns what is needed to write and send them, with the devices of each recipient. Runs at the same time never take the same one; what is not marked as sent can be taken again after 5 minutes. A reminder is not taken once the event has started, nor a repetition that was cancelled. A repetition comes with its new event and its title. |
| `finish_notifications(done, gone_devices)` | `security definer` function, only for `service_role` | Marks notifications as sent and deletes the devices that Firebase reports as gone. |
| `private.request_notifications_run()` | Function run by the job | If something from the last hour is waiting and not seen yet, calls the Edge Function `send-notifications` through `pg_net`, with the address and the secret stored in Vault. Without them it only leaves a warning. |
| `private.delete_old_notifications()` | Function run by the job | Deletes the notifications older than 30 days and the devices that have not registered for 90. |
| `limit_message_rate()` | Trigger on `messages` insert | Raises `PT429` (HTTP 429) when the author has written 20 messages in the last minute, in all their events. `security definer`, so it also counts those in events they have left. It takes no lock: simultaneous requests may add a few more. |
| `register_device(fid, platform)` | `security definer` function | Registers the caller's device for push notifications, or refreshes its date. A device registered by another account changes hands. |
| `ping()` | `security invoker` function | Returns the time of the server. The only function open to signed-out callers: a scheduled workflow calls it so that Supabase does not pause the project. |

`event_preview`, `join_event`, `regenerate_invite_code`, `cancel_event`, `close_poll_now`,
`mark_arrived` and `register_device` stay in `public` on purpose: they are the API for
invitations, events, polls, arrivals and devices, so signed-in users call them as RPCs. Supabase's Security Advisor flags them ("Signed-In Users Can Execute
SECURITY DEFINER Function"), and that warning is expected: each one checks the caller
itself. `create_poll` runs as the caller, so it is not flagged.

## Scheduled jobs (pg_cron)

| Schedule | Job |
|---|---|
| Every minute (`close-expired-polls`) | Close expired polls with `private.close_expired_polls()`: pick the winning option, set `closed_at` and copy the date or the place to the event. |
| Every day at 03:00 UTC (`purge-cron-history`) | Delete the runs older than 7 days from `cron.job_run_details`, which pg_cron never empties on its own. |
| Every minute (`delete-expired-locations`) | Delete the positions whose location window is closed with `private.delete_expired_locations()`: exactly the negation of the window the policies check, so it also catches events whose date was moved or removed. |
| Every minute (`remind-upcoming-events`) | Remind the events that start in an hour with `private.remind_upcoming_events()`. |
| Every minute (`send-notifications`) | Start a run of the Edge Function with `private.request_notifications_run()`, only if something is waiting. |
| Every day at 03:30 UTC (`delete-old-notifications`) | Delete old notifications and unused devices with `private.delete_old_notifications()`. |

Supabase lets every database role read the queue of `pg_net` (`net.http_request_queue`),
with the headers in plain text, and a migration cannot revoke it. The Data API does not
expose the `net` schema, so users of the app cannot reach it, but for that reason the job
sends a secret that is only good for starting a run, never a key of the project
([ADR-0005](adr/0005-push-notifications.md)).

`pg_cron` is installed in `pg_catalog`, as Supabase requires. The jobs run as
`postgres`; scheduling a job with an existing name replaces it.

## Design notes

| Decision | Why | Alternative |
|---|---|---|
| `uuid` keys | `auth.users` already uses `uuid`; ids do not reveal how many events exist and cannot be guessed. | `bigint` identity: smaller and faster, but sequential. |
| `bigint` identity for `messages` | Natural ordering and cheap pagination for chat. | `uuid` with ordering by `created_at`. |
| Opaque `uuid` primary key plus a `UNIQUE` natural key on `event_members`, `poll_votes` and `live_locations` | Real-time delete events carry the primary key to every subscriber; an opaque key reveals nothing. | Composite primary key `(event_id, user_id)`: one column less, but it leaks membership through delete events. |
| `text` + `CHECK` for states | Values can be added, renamed or removed with a normal migration. | Native `ENUM`: values cannot be removed or easily renamed. |
| Attendance as a column of `event_members` | It is one-to-one with membership; a separate table only adds joins. | A separate `rsvps` table. |
| `invite_code` stored in `events` | Enough for one link per event; the organizer can regenerate it to revoke the old link. | An `invitations` table with expiry and usage limits. |
| Coordinates as `float8` | No spatial queries in the database: distance and ETA come from the route service. | PostGIS `geography`, available on the free plan. |
| `distance_m` and `eta_s` stored with the position | Computed once by the attendee who shares, read by everyone else. | Every member computes the ETA of every attendee. |
| All timestamps as `timestamptz` | Stored in UTC, converted to local time only for display. | `timestamp` without time zone: ambiguous across time zones. |
