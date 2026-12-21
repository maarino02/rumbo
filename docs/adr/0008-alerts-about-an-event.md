# ADR-0008: Tell the members when an event changes, is cancelled or is about to start

- Status: Accepted
- Date: 2026-12-21
- Builds on: [ADR-0002](0002-location-privacy-by-design.md),
  [ADR-0005](0005-push-notifications.md) and [ADR-0006](0006-news-without-push.md)

## Context

ADR-0005 only announced polls and new members. The organizer could move the dinner an hour
earlier, or delete the event, and nobody would know until they opened the app. Nobody was
reminded of the event either, nor that they could already share their location.

A cancelled event was a deleted event. Deleting it takes its notifications with it, because
they depend on the membership, so there was nothing left to tell.

## Decision

- **Cancelling keeps the event.** `cancel_event()` sets `cancelled_at` with the time of the
  server. The event stays visible with its chat, but it cannot be edited or joined, it has
  no polls to answer, its positions are deleted and its location window closes. It cannot
  be undone.
- **Deleting is for what nobody expects any more.** The policy only lets the organizer
  delete an event that is over, that has no other members, or that was cancelled 24 hours
  ago. That gives time to the push, and to people without push to open the app.
- **Only the date and the place.** A new title or description tells nobody. Two changes in
  a row are one notification while the first one waits to be sent.
- **A poll is told once.** Its result already says that there is a date or a place.
  `close_poll()` marks its transaction with a setting, and the trigger on `events` does
  nothing when it finds the mark.
- **A reminder when the location window opens**, one hour before, to everyone but those
  who are not going. A job writes it. It stores the start it is about, and a unique index
  on member, event and start keeps the job from repeating it. If the event moves, the old
  reminder is deleted and the new start has its own.
- **The outbox does not change.** They are new kinds of row in `notifications`, sent by the
  same function and shown inside the app where there is no push.
- **No times in the texts.** The server does not know the time zone of the reader, and a
  phone without signal gets the push late. The change says what changed, and the reminder
  only that the event is about to start. The app shows the date when it opens.
- **A reminder expires when the event starts**, both in the outbox and in FCM.

## Alternatives considered

### Delete the event and copy its title to the notification

It needs no new state in `events`. Rejected because the notification would lead nowhere,
and the members could not write in the chat to arrange something else.

### Let the organizer delete at any time, and suggest cancelling in the app

More convenient. Rejected because a rule that only the app applies can be skipped, and the
members would be the ones to pay for it.

### Find out in the trigger whether a poll has just closed

It could look for a poll with `closed_at = now()`, which is the time of the transaction. It
needs no mark, but it is a guess that also matches other changes in the same transaction.

### A column in `events` for "already reminded"

Simpler than storing the start in each notification. Rejected because `events` is published
in real time: every reminder would make every open app load the event again. It would also
miss whoever joins during those minutes.

### Local notifications for the reminder on iOS

They would work with the app closed. Rejected because the phone would only learn about a
new time when the app is opened, and until then it would ring at the old one. ADR-0006
still applies.

### Store the time zone of each device

The push could then say the new time. Rejected for now: the app needs a new dependency to
know the name of its zone, and each device would get its own text, to save one tap.

## Consequences

- A coming event with members takes a day to be deleted.
- On devices without push, the reminder is only seen if the app is opened.
- The reminder is written between 60 and 50 minutes before the start, so that some missed
  runs of the job do not lose it. An event created later than that has none.
- An app installed before this change cannot delete events that the policy now protects.
  Where there is no push, it also stops showing what is new while one of the new kinds is
  unseen: it fails to read the whole list. From this version on, a kind that the app does
  not know is skipped on its own.
