# ADR-0007: The trip outside the app

- Status: Accepted
- Date: 2026-12-18
- Builds on: [ADR-0002](0002-location-privacy-by-design.md) and
  [ADR-0004](0004-ios-without-paid-developer-account.md)

## Context

Until phase 6, the position was only read and sent while the app was in front: when the
user put the phone in their pocket, the others saw an old position. Someone on their way
looks at the road, not at the app, so sharing has to go on in the background, and the user
needs to see, outside the app, that they are sharing and when they will arrive.

There is no push on iOS (ADR-0004), so outside the app each user can only see their own
trip: what the others do is still on the map inside the app. The web cannot read the
position with the tab hidden, because browsers slow down or stop hidden tabs.

## Decision

- **Background location with `geolocator`.** On Android the plugin runs a foreground
  service, which Android does not stop while its notification is shown
  (`FOREGROUND_SERVICE_LOCATION`). On iOS the app has the `location` background mode,
  never pauses the updates on its own, and shows the blue mark in the status bar. The
  travel mode tells iOS how the user moves.
- **"While in use" is enough.** Sharing always starts with the app in front, so the app
  never asks for the permission to read the position at any time.
- **No wake lock.** The readings of the GPS wake the app; keeping the processor awake
  would cost battery without need.
- **The web pauses** with the tab hidden, as before, and asks to keep it open.
- **One notification on Android.** The notification of the service shows the trip. The
  app posts its own, in its channel "En camino", with the number the plugin gives to its
  notification (75415): Android replaces a notification by its number, so there is still
  only one. The plugin creates its channel with importance `NONE`, which Android raises to
  low only because it belongs to a foreground service, and its text cannot change once
  the service runs.
- **A Live Activity on iOS**, in a widget extension written in Swift, with the title of
  the event, the arrival time, the distance and the time of the last update. It starts
  when the user starts sharing, changes with every position sent, and ends when they stop,
  when the window closes, when they sign out, or after "He llegado", and then it goes away at
  once. It needs iOS 16.2: on older versions, which the app still supports, the position is
  shared with only the blue mark.
- **One channel for both.** A `MethodChannel` with `start`, `update` and `end` talks to
  Kotlin and Swift. Dart writes the texts; the native code only lays them out. Tapping
  either one opens the map of the event (`rumbo://app/events/<id>/live`).

## Alternatives considered

### Ask for the permission "always"

It would allow starting in the background. Rejected: it is more invasive, Android and iOS
ask for it in two steps, and nothing here starts without the user.

### A foreground service of our own on Android

The most robust way to control the notification. Rejected for now: much more native code
for the same result.

### The package `live_activities`

It saves writing the channel, but it needs an App Group and is one more dependency, and
the extension in Swift has to be written anyway.

## Consequences

### Positive

- The others see the real position while the user walks with the phone in their pocket.
- The user always knows that they are sharing: a notification on Android, the blue mark
  and the Live Activity on iOS.
- No new dependency and no new permission to ask for.

### Negative and risks

- The number 75415 and the way the plugin posts its notification are not public. If a
  new version of `geolocator` changes them, a second notification appears: sharing still
  works.
- If the user closes the app completely, sharing stops, and the last position stays until
  they share again or the window closes.
- If the user said no to notifications on Android 13 or later, the service runs without a
  visible notification. The app does not ask again.
- The Live Activity does not go away with the app. If the app is closed during a trip, it is
  drawn as out of date two minutes after its last update, and the app takes it away the next
  time it opens. iOS removes it on its own after some hours.
- Sharing in the background uses more battery. The limits of phase 5 still apply: at most
  one request every 20 seconds, and only after moving 30 metres.
- The Live Activity cannot be tried without a Mac or an iPhone: only its build is checked.
