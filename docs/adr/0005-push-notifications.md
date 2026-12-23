# ADR-0005: Push notifications with an outbox and Firebase Cloud Messaging

- Status: Accepted
- Date: 2026-12-16
- Changed by: [ADR-0006](0006-news-without-push.md) (notifications on iOS)
  and [ADR-0008](0008-alerts-about-an-event.md), [ADR-0009](0009-chat-notifications.md)
  and [ADR-0010](0010-repeat-an-event.md) (what is notified)

## Context

Members should find out about what happens in their events without opening the app. The
first idea was to announce new events and closed polls, but a new event has nobody to
tell: its only member is the organizer, and everyone else joins later with the link.

The constraints are the usual ones of the project: no service that asks for a card, no
push on iOS ([ADR-0004](0004-ios-without-paid-developer-account.md)) and rules enforced
in the database ([ADR-0001](0001-supabase-backend-with-rls.md)). Firebase Cloud Messaging
(FCM) is free on the Firebase plan that needs no payment details, and reaches Android and
browsers.

Three facts shape the design:

- Polls close in a scheduled job, when no app is involved. The notification has to start
  in the database.
- Sending goes through two external services, an Edge Function and FCM. Either can fail
  after the change in the database is already saved.
- `pg_net`, the extension that makes HTTP requests from PostgreSQL, queues each request
  in a table with its headers in plain text. Supabase warns that any role that can log in
  to the database can read them while they wait.

## Decision

- **What is notified.** A poll was opened or closed, to the members of the event, and
  someone joined, to its organizer. Never to the person who did it.
- **Outbox.** Triggers write one row per recipient in a `notifications` table, in the
  same transaction as the change. If the change is undone, so is its notification.
- **Sending.** A job runs every minute and, only if something is pending, calls the Edge
  Function `send-notifications` through `pg_net`. The function takes the pending rows,
  sends them to FCM and marks them as sent. What fails stays pending for the next run.
- **A secret of its own.** The job proves who it is with a random secret that is only
  good for this function, stored in Supabase Vault. The secret key of the project, which
  skips every policy, never travels through `pg_net`.
- **Google credentials.** A service account that can only send FCM messages. Its key is a
  secret of the Edge Function.
- **Devices.** `push_devices` stores the Firebase Installation ID (FID) of each
  installation. A device belongs to one account at a time: `register_device()` moves it to
  whoever signs in on it, and signing out deletes it.
- **With the app open.** Android and the web show a message inside the app. iOS has no
  push: when the app starts or comes back to the foreground, it reads the unseen rows of
  `notifications` and shows them inside the app ([ADR-0006](0006-news-without-push.md)).

## Alternatives considered

### Announce new events to people from past events

There would be someone to tell about a new event. Rejected because it reveals events to
people who were not invited.

### Call FCM directly from the trigger

Fewer pieces and no table. Rejected because `pg_net` does not retry: if the function or
FCM fails, the notification is lost and nothing remembers it. It would also leave iOS with
nothing to read.

### Send as soon as the row is written

A trigger on `notifications` could call the function at once instead of waiting for the
job. Rejected for now: failed sends would still need the job, so there would be two paths
instead of one, to save less than a minute. Polls already close up to a minute late.

### FCM registration tokens

The classic identifier, used by most examples. Rejected because FCM has deprecated the
token APIs in favour of installation ids and will remove them.

### Web Push without Firebase

The standard works in browsers with no third-party account, but not in an Android app, so
FCM would be needed anyway.

## Consequences

### Positive

- No notification is lost by a failed request, and none is sent for a change that was
  undone.
- The same table serves push and iOS, and the rules about who is told what are written
  once, in SQL, where they can be tested.
- A leaked job secret can only trigger a send that was going to happen anyway.

### Negative and risks

- A notification can take up to a minute to leave.
- A send can be repeated if the function stops between sending and marking the row:
  delivery is "at least once".
- The title of the event goes through Google and can be seen on the lock screen.
- Whoever learned the installation id of another user could take over that device and
  leave them without notifications.
- A signed-out device keeps receiving notifications if its row could not be deleted, for
  example without a connection.

### Mitigations

- Positions are never part of a notification.
- Installation ids are random and the policies only show each user their own. Taking one
  over gives no access to the notifications of its owner.
- The next account to sign in on a device takes it over, and the app registers again
  every time it starts.
- Rows of devices that FCM reports as gone are deleted.
