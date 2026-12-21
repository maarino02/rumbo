# ADR-0004: iOS without a paid Apple Developer account

- Status: Accepted
- Date: 2026-12-01
- Changed by: [ADR-0006](0006-news-without-push.md) (notifications on iOS)
  and [ADR-0007](0007-trip-outside-the-app.md) (what the Live Activity shows)

## Context

Rumbo targets Android, iOS and the web from one Flutter codebase, but the project has no
budget and is developed on Windows:

- There is no Mac, so iOS cannot be built or run locally.
- The paid Apple Developer Program is not an option, and the app will not be published
  on the App Store.
- A friend with a Mac will build the app from the repository with Xcode and install it on
  his iPhone with a free Apple Account, which Xcode calls a Personal Team.

A Personal Team can install apps on its own devices for personal testing, with these
limits documented by Apple:

- Provisioning profiles expire seven days after they are issued; after that the app no
  longer opens and must be rebuilt and reinstalled.
- At most three apps per device, three registered devices and ten App IDs, each expiring
  after seven days.
- Only development signing: no TestFlight, no ad hoc distribution and no App Store.
- Capabilities that require the paid program are not available. The ones that matter
  here are Push Notifications (Apple Push Notification service), Sign in with Apple and
  Associated Domains (universal links). Background Modes and App Groups are available.

Several planned features depend on these limits: notifications, the invitation and magic
links, sign-in options and the Live Activity that shows the trip on the lock screen.

## Decision

The iOS app supports every core feature and degrades only where a paid capability would be
required:

- **Build verification in CI.** Every pull request builds the iOS app on a macOS runner
  of GitHub Actions with `flutter build ios --no-codesign`, free for public repositories.
  Signing and installing are done only by the tester, following `docs/ios-install.md`.
- **Sign-in.** Email and password, and magic links. No Sign in with Apple.
- **Links.** Invitation and magic links open the app through the custom URL scheme
  `rumbo://`, which needs no capability. The same links work on Android, and the web
  version handles them as normal routes.
- **Notifications.** No remote push on iOS. When the app starts or comes back to the
  foreground, it shows what is new inside the app, without notifications of the system
  ([ADR-0006](0006-news-without-push.md)). Android and the web receive push through
  Firebase Cloud Messaging.
- **Live Activity.** A widget extension written in Swift with ActivityKit, connected to
  Flutter through a platform channel. The app starts the Live Activity when the attendee
  turns on "on my way", which always happens in the foreground. While sharing, the app
  stays running in the background because it receives location updates (Background
  Modes: location), and it updates the Live Activity from there with the latest distance
  and arrival time. The Live Activity ends when the attendee stops sharing or the window
  closes. It shows the trip of the user and not of the others: without push, nothing about
  them can arrive when the app is not running ([ADR-0007](0007-trip-outside-the-app.md)).
- **Expiry.** The installation guide explains how to reinstall after seven days, and the
  demo video is recorded in a single session.

## Alternatives considered

### Join the Apple Developer Program

It would remove every limit: push notifications, universal links, Sign in with Apple,
TestFlight and builds that do not expire.

Rejected because of the zero-budget constraint. The decisions above keep the iOS app
working without it, and adding push and universal links later would only add code paths,
not change the existing ones.

### Leave iOS out

Ship Android and web only.

Rejected because building one codebase for three platforms is one of the main goals of
the project, and most of the iOS work (layout, permissions, background location) is the
same with or without a paid account.

### Update the Live Activity only while the app is in the foreground

Simpler and fully within the documented behaviour, but useless in practice: the person on
the way has the phone locked or is using other apps.

Rejected in favour of background updates driven by location, which the app needs anyway
to share the position.

## Consequences

### Positive

- The iOS build is verified on every pull request, with no Mac and at no cost.
- All core features (accounts, events, invitations, polls, live location, chat) work on
  iOS.
- The custom scheme gives the same link behaviour on every platform.
- The trade-offs are explicit and documented, which is itself part of what the project
  shows.

### Negative and risks

- iOS users only find out what is new when they open the app; nothing arrives while it is
  closed, and nothing is left in the notification center.
- Updating a Live Activity from the background without push notifications is possible
  while the app has background runtime such as location updates, but Apple recommends
  push notifications for frequent updates. The system may throttle or delay updates,
  especially with the screen locked.
- The system ends a Live Activity after eight hours at most, and a Live Activity cannot
  be started while the app is in the background.
- A custom URL scheme is not verified like a universal link: another app could register
  the same scheme, and a link only opens the app if it is installed.
- The tester must reinstall the app every seven days, and the app and its widget
  extension use two of the ten App IDs available per week.

### Mitigations

- The app checks for new events and closed polls every time it comes to the foreground,
  so nothing is missed, only delayed.
- The Live Activity shows the time of its last update and the arrival time as a target
  time ("arrives at 21:04") and not as a countdown, so a delayed update is still useful.
  The map inside the app remains the source of truth.
- The location window (the event length plus two hours) is shorter than the maximum
  duration of a Live Activity for normal meetups, and the Live Activity is ended
  explicitly when the window closes. The window of an event without an end time lasts 10
  hours, so there the system may end the Live Activity first: the app must not count on
  it being there until the window closes.
- Invitation codes are random and checked by `join_event()`, so a link opened by another
  app reveals nothing beyond the code itself, and magic links are single-use and expire.
- `docs/ios-install.md` explains how to enable Developer Mode, trust the developer
  certificate, reinstall after expiry and change the bundle identifier if it is already
  taken.
