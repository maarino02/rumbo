# Rumbo

[![CI](https://github.com/maarino02/rumbo/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/maarino02/rumbo/actions/workflows/ci.yml)
[![Deploy web](https://github.com/maarino02/rumbo/actions/workflows/deploy-web.yml/badge.svg?branch=main)](https://maarino02.github.io/rumbo/)

[![Rumbo: meet your friends and see who is on the way](app/web/og.png)](https://maarino02.github.io/rumbo/about/)

Meetups with friends and live arrival tracking, with privacy by design. One Flutter
codebase for Android, iOS and the web, backed by Supabase.

**[What is Rumbo?](https://maarino02.github.io/rumbo/about/)** ·
**[Open the web app](https://maarino02.github.io/rumbo/)** ·
**[Download the Android APK](https://github.com/maarino02/rumbo/releases/latest)** ·
**[Install on an iPhone](docs/ios-install.md)**

The interface is in Spanish. The app is not in the app stores, and the iOS version is
built in CI but its Live Activity has not been tried on an iPhone yet.

## Overview

Rumbo helps a group of friends organize a meetup and actually get there. The organizer
creates an event with a place on the map and invites friends with a link; there is no
friends list to manage. Everyone answers going, not going or maybe, and the group can
vote on the date and the place.

On the day, each attendee can turn on "on my way" and share their live location. The
others see on the map where they are, how far away and when they are expected to arrive.
Location sharing is limited by the database itself, not only by the app: it only works
from one hour before the event until one hour after it ends, only members can see it,
only the last position is stored and it is deleted automatically when the event is over.

## Highlights

- **Privacy enforced by the database.** Only the other members of the event can read your
  location, from one hour before it until one hour after, by the clock of the server. These
  are PostgreSQL Row-Level Security policies, [tested with pgTAP](supabase/tests/database) as
  different users, so calling the API directly does not get around them
  ([ADR-0002](docs/adr/0002-location-privacy-by-design.md)).
- **Real time that catches up on its own.** Each screen subscribes first and loads afterwards,
  merges what arrives by id and loads again after a reconnection, in
  [one base class](app/lib/core/presentation/live_notifier.dart) for events, polls,
  positions and chat ([ADR-0003](docs/adr/0003-realtime-with-postgres-changes.md)).
- **Native code where Flutter does not reach.** A [Live Activity](app/ios/TripActivity) in
  Swift and an ongoing notification in Kotlin show the trip outside the app, through one
  platform channel ([ADR-0007](docs/adr/0007-trip-outside-the-app.md)).
- **Notifications with an outbox.** Database triggers write them in the same transaction as
  the change, and an [Edge Function](supabase/functions/send-notifications) sends them,
  and tries again if Firebase fails
  ([ADR-0005](docs/adr/0005-push-notifications.md)).
- **Automated releases.** A version tag builds the APK, checks its signature and drafts the
  release. The job that holds the key cannot write to the repository
  ([release.yml](.github/workflows/release.yml)).

## Features

- Accounts with email and password or a magic link, and a profile with name and photo
- Password reset by email and password change from the profile, which signs out the other
  devices
- Account deletion with everything that belongs to it: the events it organized go to the
  member who has been there longest
- Events with title, description, date (with or without an end time), a place on the map
  and an organizer
- Invitations by link and attendance answers: going, not going, maybe
- Cancelling an event instead of deleting it: it stays visible with its chat, and its
  positions are deleted. Members are told when an event changes its date or place, is
  cancelled or is about to start
- Repeating an event on the same weekday and time, telling the members of the old one, who
  join the new one if they want
- Directions to the place in the maps app, and adding the event to Google Calendar
- Date and place polls proposed by the organizer and closed automatically
- "On my way" mode: live position, distance and estimated time of arrival on the map
- Location privacy enforced with PostgreSQL Row-Level Security: members only, a time
  window computed with the server clock, last position only, automatic deletion
- Notifications when a poll opens or closes and when someone joins an event, on every
  device: push on Android and the web, inside the app where there is no push
- A simple chat per event, in real time, for its members only, with unread messages and
  one notification per event until it is opened, which can be muted
- Your own trip outside the app while you share it, with the arrival time and the distance
  left: a Live Activity on iOS and a persistent notification on Android
- A Python simulator that moves fake users on the map to test real-time updates

## Architecture

```mermaid
flowchart LR
  app["Flutter app<br/>Android, iOS, web"]
  subgraph supabase [Supabase]
    api["Auth, Data API, Storage"]
    db[("PostgreSQL<br/>RLS, triggers, pg_cron")]
    realtime[Realtime]
    update["update-location"]
    send["send-notifications"]
  end
  app --> api --> db
  db --> realtime --> app
  app -- position --> update --> db
  update -- route --> ors[openrouteservice]
  db -- every minute --> send --> fcm[Firebase Cloud Messaging] --> app
  app --> osm["OpenStreetMap, Nominatim"]
```

- [Data model](docs/data-model.md): ER diagram, constraints, indexes, Row-Level Security
  policies, database functions, real-time publication and scheduled jobs.
- [Structure of the app](app/README.md): one folder per feature, with its data, domain and
  presentation.
- Architecture decision records:
  - [ADR-0001](docs/adr/0001-supabase-backend-with-rls.md): Supabase as the only backend,
    with Row-Level Security
  - [ADR-0002](docs/adr/0002-location-privacy-by-design.md): Location privacy by design
  - [ADR-0003](docs/adr/0003-realtime-with-postgres-changes.md): Real-time updates with
    Postgres Changes
  - [ADR-0004](docs/adr/0004-ios-without-paid-developer-account.md): iOS without a paid
    Apple Developer account
  - [ADR-0005](docs/adr/0005-push-notifications.md): Push notifications with an outbox and
    Firebase Cloud Messaging
  - [ADR-0006](docs/adr/0006-news-without-push.md): Show what is new inside the app on
    devices without push
  - [ADR-0007](docs/adr/0007-trip-outside-the-app.md): Share in the background and show
    the trip outside the app
  - [ADR-0008](docs/adr/0008-alerts-about-an-event.md): Tell the members when an event
    changes, is cancelled or is about to start
  - [ADR-0009](docs/adr/0009-chat-notifications.md): Tell about new chat messages once,
    without their text
  - [ADR-0010](docs/adr/0010-repeat-an-event.md): Repeat an event and invite whoever was in
    it
  - [ADR-0011](docs/adr/0011-delete-an-account.md): Delete an account, and hand over its
    events to the member who has been there longest

## Tech stack

| Layer             | Technology                                                       |
|-------------------|------------------------------------------------------------------|
| App               | Flutter and Dart (Android, iOS, web), Riverpod, go_router        |
| Backend           | Supabase: PostgreSQL with Row-Level Security, Auth, Realtime, Storage |
| Server logic      | Supabase Edge Functions (TypeScript), pg_cron                    |
| Maps              | flutter_map with OpenStreetMap, Nominatim, OpenRouteService      |
| Notifications     | Firebase Cloud Messaging (Android, web); in-app news without push  |
| iOS integration   | Swift and ActivityKit through platform channels                  |
| Tooling           | Python (simulator), HTML/CSS/JS (landing page)                   |
| Testing & CI      | flutter_test, pgTAP, GitHub Actions                              |

Every service runs on a free tier, and the app follows the
[usage policies](docs/development.md#third-party-services) of the public ones. Maps and
routes use data © OpenStreetMap contributors.

## Run it locally

With Flutter 3.50.1, Docker and the Supabase CLI:

```sh
git clone https://github.com/maarino02/rumbo.git
cd rumbo
supabase start
cd app
flutter pub get
flutter run -d chrome --web-port=3000 --dart-define-from-file=config/local.json
```

The [development guide](docs/development.md) has the rest: Android, routes, notifications,
the simulator of attendees, the tests, the deployment and the CI.

## Roadmap

- [x] **Phase 0 - Design:** data model and architecture decisions
- [x] **Phase 1 - Skeleton:** Flutter project, structure, linting and CI for Android, web and iOS
- [x] **Phase 2 - Accounts:** Supabase setup, sign-in with password and magic link, profiles
- [x] **Phase 3 - Events:** events on the map, place search, invitation links and attendance
- [x] **Phase 4 - Polls:** date and place polls with automatic closing
- [x] **Phase 5 - On my way:** live location, real-time map, ETA and automatic deletion
- [x] **Phase 6 - Notifications:** push on Android and web, in-app news on iOS
- [x] **Phase 7 - Live Activity:** background sharing, iOS Live Activity and persistent Android
  notification
- [x] **Phase 8 - Chat:** real-time messages per event
- [x] **Phase 9 - Improvements:** cancelled events and alerts, unread and muted chats,
  repeated events, directions and calendar, password reset and account deletion
- [x] **Phase 10 - Release:** app icon, signed APK releases and landing page

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE) for details.
