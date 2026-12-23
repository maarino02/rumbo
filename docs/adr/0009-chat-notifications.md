# ADR-0009: Tell about new chat messages once, without their text

- Status: Accepted
- Date: 2026-12-23
- Builds on: [ADR-0003](0003-realtime-with-postgres-changes.md),
  [ADR-0005](0005-push-notifications.md) and [ADR-0008](0008-alerts-about-an-event.md)

## Context

The chat of an event had no notifications and no unread count: whoever was not looking at
it did not know that someone had written. A push for every message would be too many in a
lively chat, and nothing kept track of what each member had read.

## Decision

- **What has been read goes in a table of its own, `chat_reads`.** One row per member and
  event with the newest message read, `last_read_id`. The ids of `messages` are
  sequential, so everything up to it has been read. The row is private to its member, and
  it goes with the membership.
- **It is not published in real time.** `event_members` is, so a column there would make
  every open app load the members again each time someone reads.
- **One notification per event until the chat is opened.** A new kind, `chat_message`, in
  the same outbox. A partial unique index on member and event, while it is unseen, turns
  the next messages into nothing. Opening the chat (`mark_chat_read()`) marks it as seen,
  and the next message makes a new one.
- **Without the text of the messages.** The push only says that there are new messages in
  the event. Its content goes through the servers of Firebase, and what friends write
  stays in Supabase.
- **Muting is only for the chat.** A member who mutes it is still told when the event
  changes, is cancelled or is about to start.
- **Unread counts stop at 100.** The app shows "99+", and the count never reads a whole
  chat. Only messages from others written since the member joined count, so whoever joins
  late does not find everything unread.
- **The functions are `security invoker`.** The policies of `chat_reads`, `messages` and
  `notifications` already allow what they do. A member can only move their own reading,
  and the functions never move it backwards or past the newest message.

## Alternatives considered

### A column in `event_members`

No new table. Rejected because that table is published: every read would reach every
member of the event, and the others would see how far each one has read.

### A row per message read

It would allow "read by". Rejected because it writes a row per member and message, and
that information is not something the app wants to show.

### A push for every message

What chat apps do. Rejected because a lively chat would fill the phone, and grouping them
on the device would need a different message per platform.

### Send the author and the start of the message

More useful at a glance. Rejected because it takes private content out of Supabase to a
third party, and a single notification for many messages could only show one of them.

### Mute the whole event

Simpler for the user. Rejected because they would not know that it was cancelled.

## Consequences

- A member who does not open the chat gets no more pushes from it, however long it stays
  unread. After 30 days the notification is deleted with the old ones, and the next
  message tells again.
- A notification already waiting when someone mutes the chat is still sent.
- On devices without push, the unread count is what tells about the chat: chat
  notifications are not among the news inside the app. Opening the screen of the event
  does not mark them as seen either; only opening the chat does.
- A notification that has been seen before it is sent is not sent. Whoever is reading the
  chat when a message arrives marks it as read at once, and gets no push for it.
- The app only marks as read while it is visible: Realtime may still deliver messages for
  a while in the background, and nobody is reading them.
- A tap on the push opens the chat. The push carries its kind for that, and on the web the
  service worker opens the address of the chat.
