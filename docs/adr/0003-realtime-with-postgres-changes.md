# ADR-0003: Real-time updates with Postgres Changes

- Status: Accepted
- Date: 2026-12-01

## Context

Several screens must update without a refresh: positions and estimated arrival times on
the "on my way" map, chat messages, attendance answers and poll votes. Positions are the
most demanding case: an attendee on the way sends a new position every few seconds and
the other members should see it almost immediately.

Supabase Realtime offers three mechanisms:

- **Postgres Changes:** clients subscribe to inserts, updates and deletes on a table,
  read from the database's write-ahead log. Before sending an insert or an update to a
  subscriber, Realtime checks that the subscriber could `SELECT` that row under
  Row-Level Security.
- **Broadcast:** clients send messages to each other through a channel. Nothing is
  written to the database. Private channels are authorized with policies on
  `realtime.messages`.
- **Presence:** shared state about who is connected to a channel.

Whatever is chosen must keep the guarantees of
[ADR-0002](0002-location-privacy-by-design.md): members only, time window, last position
only.

One limitation of Postgres Changes affects the data model. Delete events cannot be
checked against Row-Level Security, because the row no longer exists, and they carry
only the primary key of the deleted row. Filters on other columns cannot be applied to
them either. Any authenticated user who subscribes to deletes on a published table
therefore receives the primary key of every deleted row in that table, from every event.

## Decision

Real-time updates use Postgres Changes:

- **Writes go to the tables.** The app writes positions, messages, answers and votes with
  normal inserts, updates and upserts. The same policies that protect reads protect
  real-time delivery: a member only receives changes for rows they are allowed to read.
- **Published tables.** A migration adds exactly these tables to the
  `supabase_realtime` publication: `live_locations`, `messages`, `event_members`,
  `poll_votes`, `polls` and `events`. Every other table stays out.
- **Opaque primary keys on published tables.** Every published table has a random `uuid`
  primary key (`id`), except `messages`, whose `bigint` id reveals nothing about who
  wrote what. Natural keys such as `(event_id, user_id)` are kept as `UNIQUE`
  constraints, so "one row per member and event" is still guaranteed by the database.
  A delete event then exposes only a random identifier: never who belonged to, shared
  their location in or voted in which event.
- **Server-side filters.** Each screen subscribes with a filter on the current event
  (`event_id=eq.<id>`) for inserts and updates, so the server only sends that event's
  changes.
- **Deletes are handled by id.** Delete events are not filtered, so the app ignores any
  id it is not showing. When a position disappears, its marker is removed by `id`. The
  app also removes every marker when the window closes and fades positions that have not
  been updated for two minutes, so the map is correct even if a delete is missed.
- **Subscribe first, then load.** When a screen opens or the connection comes back, the
  app subscribes, waits for the subscription to be ready and then loads the current rows.
  Changes that arrive during the load are merged by `id`, keeping the most recent
  `updated_at`. This way no change is lost between the load and the subscription.
- **Limited write rate.** Each attendee sends a position at most every 20 seconds, and
  only after moving at least 30 metres. Each one asks for a new estimated arrival time,
  so both come from the same moment. Someone who stands still sends nothing, and their
  position fades like any other that is out of date.

## Alternatives considered

### Broadcast for positions

Attendees would send their position to a private channel of the event, and the other
members would receive it without anything being written to the database.

Lower latency, less load on the database and even more private, since nothing is
stored. Rejected because:

- A member who opens the map late sees nothing until each attendee sends their next
  position, unless positions are also stored, which brings back the database write.
- The window, the membership check and the `not_going` rule would have to be written
  again as policies on `realtime.messages`, separately from the table policies, with the
  risk of the two drifting apart.
- Estimated arrival times are computed on the server and must be stored somewhere to be
  shared.

Broadcast remains a good option if the write load ever becomes a problem.

### Polling

The app would ask for the current positions every few seconds.

Simple and with no extra service, but it trades latency against the number of requests:
fresh data means many requests from every member, most of them returning nothing new.
Rejected.

### Keep composite primary keys and accept the delete leak

Delete events would expose `(event_id, user_id)` pairs to any subscriber.

Rejected because it reveals which users belong to, share their location in or vote in
which events, which is exactly the kind of data [ADR-0002](0002-location-privacy-by-design.md)
protects. Making the key opaque costs one column and one unique index per table.

## Consequences

### Positive

- One source of truth: what a member sees live is exactly what they could read with a
  normal query.
- The privacy rules are written once, as table policies, and apply to both reads and
  real-time delivery.
- A member who opens the map late sees the last position of every attendee at once.
- Delete events reveal nothing meaningful.

### Negative and risks

- Every position update is a database write.
- Realtime checks the read policy of every subscriber for every change, which grows with
  the number of subscribers. It is fine for groups of friends, not for thousands of
  viewers of one event.
- Clients receive delete events from all events in a published table and must discard
  the ones they do not use.
- The free plan limits concurrent connections and messages per month.
- Opaque keys add one column and one unique index to each published table.

### Mitigations

- The write rate is limited on the client, and the upsert touches a single small row.
- The read policies use the indexed helper functions from the
  [data model](../data-model.md#row-level-security) and call `(select auth.uid())` once
  per query.
- The app keeps a set of the ids it is showing, so discarding other deletes is a lookup.
- A test checks the exact list of tables in the `supabase_realtime` publication, and
  another checks that every published table except `messages` has a single `uuid`
  primary key.
- Real-time behaviour is tested with the Python simulator, which moves several fake
  attendees at once.
