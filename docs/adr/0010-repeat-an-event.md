# ADR-0010: Repeat an event and invite whoever was in it

- Status: Accepted
- Date: 2026-12-23
- Changes: an alternative rejected in [ADR-0005](0005-push-notifications.md)
- Builds on: [ADR-0002](0002-location-privacy-by-design.md) and
  [ADR-0008](0008-alerts-about-an-event.md)

## Context

Groups of friends repeat their plans: the same dinner every month, football every week.
Creating the event again means typing it again and sending the link to everyone again.

ADR-0005 rejected announcing new events to people from past events, because it reveals
events to people who were not invited. That alternative told the database to decide, for
every new event, who might be interested.

## Decision

- **Repeating is a choice of the organizer, for one event.** Only the organizer of an event
  can repeat it, also once it is over or cancelled. The app opens the form with the title,
  the description and the place, and the same weekday and time in the first week that is
  still to come. Members and polls are not copied.
- **The new event remembers the old one**, in `events.repeated_from`. The insert policy
  only accepts it if the caller organizes the old event, and it cannot be changed later.
- **The members of the old event are told**, all of them but the organizer, also those who
  were not going. This is the difference with ADR-0005: the organizer decides it, and only
  the people of that event, who already know each other and the plan, hear about it. It is
  what sending them the link again would do.
- **Nobody joins without wanting to.** The notification brings the usual invitation:
  `event_repeat_code()` gives the invitation code of the new event to a member of the old
  one, and joining goes through `join_event()` as always. Until then, the new event is not
  visible to them, and its locations and chat are not either.
- **The notification belongs to the old event.** Its `event_id` is the old one, where the
  recipient is a member, and `repeat_id` the new one. Leaving the old event, or deleting
  the new one, deletes it.
- **A cancelled repetition invites nobody.** It is not sent, and the code is not given.

## Alternatives considered

### Let any member repeat an event

More flexible. Rejected because anyone could then send a notification to everybody else,
and the new event would have an organizer that the others did not choose.

### Add the members to the new event at once

No step to join. Rejected because being a member is what gives access to everything else,
and some of them would share their location in an event they never said yes to.

### A choice in the form to tell the members or not

More control. Rejected for now: whoever does not want to tell them can create a new event
instead of repeating one.

### A function that joins the new event directly

One request less. Rejected because the invitation screen already shows what the event is
and lets the user decide, and it would need its own preview.

## Consequences

- The members of an event can be told about the next one without any new sharing of links.
- A member who left the old event is not told about the next one.
- If the old event is deleted, the new one stays, and `repeated_from` becomes empty: the
  notifications about it go with the memberships of the old one.
