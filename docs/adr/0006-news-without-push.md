# ADR-0006: Show what is new inside the app on devices without push

- Status: Accepted
- Date: 2026-12-18
- Changes: the notifications of iOS in [ADR-0004](0004-ios-without-paid-developer-account.md)
  and [ADR-0005](0005-push-notifications.md)

## Context

iOS has no push without a paid Apple account (ADR-0004), and neither has Safari on an
iPhone unless the page is added to the home screen. ADR-0004 and ADR-0005 planned local
notifications on iOS: when the app comes back to the foreground, it reads the unseen rows
of `notifications` and shows them as notifications of the system.

Looked at closely, that notification appears exactly when the user is already looking at
the app, so it adds little to a message drawn by the app itself. And it has costs:

- The package that shows local notifications asks for permission on iOS, and it requires
  changes to the Android build (a newer `compileSdk` and desugaring) where it would not be
  used.
- Its web part registers a service worker of its own, next to the one of the push.
- Without a Mac or an iPhone, nobody in the project can try it.

## Decision

- **Where.** On every device that cannot receive push (the notifications status is
  `unsupported`): iOS and the browsers without it.
- **When.** When the app starts and when it comes back to the foreground, it reads the
  notifications not seen yet from the last seven days, and shows them inside the app: one
  with its text, several as a count that opens a list. Each one opens its event.
- **What is left out.** "Vote" for a poll that is already closed.
- **Seen.** They are marked as seen once shown, and on every device the ones of an event
  are marked when its screen opens: what the user saw on one device does not come back on
  another.
- **Texts.** The app writes them from the rows, with the same words as the push.
- No new dependency and no permission.

## Alternatives considered

### Local notifications with `flutter_local_notifications`

What ADR-0004 planned. They would stay in the notification center of iOS. Rejected for the
costs above, for a gain that only exists while the app is open anyway.

### The text from a database function

One request instead of three, and one copy of the texts for the app. Rejected: it puts
texts of the interface in the database, and the Edge Function would still keep its own.

## Consequences

### Positive

- The same code serves iOS and every browser without push, and it can be tested in Chrome.
- No permission to ask for, and nothing new in the Android or web builds.

### Negative and risks

- Nothing is left in the notification center of iOS, and nothing arrives while the app is
  closed: as before, but now not even a local notification when it opens.
- The texts are written twice, in TypeScript and in Dart. A test of each side checks them.
- If a Live Activity needs to warn about something in the background (phase 7), this has
  to be looked at again.
