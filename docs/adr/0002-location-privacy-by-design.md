# ADR-0002: Location privacy by design

- Status: Accepted
- Date: 2026-12-01

## Context

The "on my way" mode lets attendees share their live location so the rest of the group
can see where they are and when they will arrive. A person's location is the most
sensitive data the app handles: it reveals where someone lives, works and goes, and a
series of positions over time is enough to reconstruct their routine.

The feature only needs a very small part of that data. To see that a friend arrives in
four minutes, the group needs that friend's current position, during the time around the
meetup, and nothing else. The risks to design against are:

- Sharing outside the meetup, before or long after it.
- Anyone who is not a member of the event seeing the position.
- Building a history of positions, by design or by accident.
- Data left behind after the event.
- A client bypassing the rules: a modified app, a script with the public API key or a
  phone with its clock changed.

As decided in [ADR-0001](0001-supabase-backend-with-rls.md), the app talks to the
database directly, so the rules must be enforced by the database.

## Decision

Location sharing is limited by the database at every step:

- **Opt-in per event.** Sharing is off by default. Each attendee turns it on for one
  event, can stop at any time, and the app shows clearly while it is on.
- **Members only.** Row-Level Security on `live_locations` only lets members of the
  event read positions, and only lets each user write their own row.
- **Time window on the server clock.** Positions can be written and read only from one
  hour before the start until one hour after the end of the event. The policies check it
  with `location_window_open()`, which uses `now()` on the database server, so changing
  the phone's clock has no effect. An event with a date must have an end time (two hours
  after the start by default); without one there would be no end to the window. When the
  organizer does not choose one, the event stores an end 8 hours after the start and is
  marked `open_ended`: the app does not show that end, but it tells the organizer how long
  the location can be shared.
- **Not going means not sharing.** A member whose answer is `not_going` cannot write a
  position.
- **Last position only.** `live_locations` has a unique key on `(event_id, user_id)`.
  Every update is an upsert that overwrites the previous position. There is no table,
  column or log where earlier positions could be kept.
- **Automatic deletion.** When an attendee stops sharing, the app deletes their row. A
  `pg_cron` job runs every minute and deletes every position whose event window has
  ended.
- **Only coordinates leave the backend.** To compute the distance and the arrival time,
  the `update-location` Edge Function sends two points and the travel mode to
  openrouteservice, run by HeiGIT. The request comes from the server, so HeiGIT receives
  no user, name, event or phone address. The app says so before sharing starts.

## Alternatives considered

### Enforce the rules in the app only

The app hides the "on my way" button outside the window and only shows positions to
members.

Rejected because the client cannot be trusted: a modified app or a script with the public
key could write and read positions at any time, and the window would depend on the
phone's clock. The app still checks the window, but only to show or hide the button.

### Keep a history of positions

Storing every position would allow drawing the route each attendee followed or
computing statistics such as average delay.

Rejected because no planned feature needs it, and data that is not stored cannot leak.
The current position is enough to show distance and estimated arrival time.

### Delete positions only when they are read after the window

Positions outside the window would be ignored by the queries and cleaned up lazily.

Rejected because PostgreSQL has no automatic expiry for rows, so old positions would stay
in the table indefinitely. The read policy already hides them as soon as the window
closes; the scheduled job removes them physically shortly after.

## Consequences

### Positive

- The guarantees come from the schema and the policies, not from the app behaving well.
- Each rule is a small SQL condition that can be tested on its own.
- Very little location data exists at any moment: at most one row per attendee on the
  way, only during the window.
- The privacy model is easy to explain to users and to reviewers.

### Negative and risks

- A position can remain stored for up to about a minute after the window closes, until
  the scheduled job runs.
- The feature depends on `pg_cron` running on the hosted database.
- A third party, HeiGIT, receives the coordinates of attendees, without knowing whose
  they are. Coordinates can still say something on their own, for example when someone
  shares from home. HeiGIT's terms of service also forbid sending personal data.
- The window of an event without an end time is 10 hours long, longer than most meetups.
- There is no route history, so features such as drawing the path followed are not
  possible.
- An attendee who is late by more than an hour after the end of the event can no longer
  share their position.

### Mitigations

- The read policy checks the window too, so a row that has not been deleted yet is
  already invisible to every client.
- pgTAP tests cover the window boundaries (just before, at and just after each limit),
  non-members, other users' rows and members who answered `not_going`.
- A test checks that the deletion job is scheduled, and another runs the job's query on
  expired and active events.
- The organizer can give an event an end time at any moment, which shortens the window.
  Each attendee can stop sharing whenever they want.
- Sharing works without the route service: positions are saved without a distance or an
  arrival time, so the service can be replaced or removed without touching the rest.
- The window is defined in one function, `location_window_open()`, so changing its size
  later is a single migration.
