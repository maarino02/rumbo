# Rumbo

Meetups with friends and live arrival tracking, with privacy by design. One Flutter
codebase for Android, iOS and the web, backed by Supabase.

> **Status:** in development. Phase 0 (design) is complete; currently in phase 1
> (skeleton). See the [roadmap](#roadmap).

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

## Design

- [Data model](docs/data-model.md): ER diagram, constraints, indexes, Row-Level Security
  policies and real-time publication.
- Architecture decision records:
  - [ADR-0001](docs/adr/0001-supabase-backend-with-rls.md): Supabase as the only backend,
    with Row-Level Security
  - [ADR-0002](docs/adr/0002-location-privacy-by-design.md): Location privacy by design
  - [ADR-0003](docs/adr/0003-realtime-with-postgres-changes.md): Real-time updates with
    Postgres Changes
  - [ADR-0004](docs/adr/0004-ios-without-paid-developer-account.md): iOS without a paid
    Apple Developer account

## Planned features

- Accounts with email and password or a magic link, and a profile with name and photo
- Events with title, description, date, a place on the map and an organizer
- Invitations by link and attendance answers: going, not going, maybe
- Date and place polls proposed by the organizer and closed automatically
- "On my way" mode: live position, distance and estimated time of arrival on the map
- Location privacy enforced with PostgreSQL Row-Level Security: members only, a time
  window computed with the server clock, last position only, automatic deletion
- Notifications for new events and closed polls
- A simple chat per event
- iOS Live Activity ("Ana arrives in 4 min") and an equivalent persistent notification
  on Android
- A Python simulator that moves fake users on the map to test real-time updates

## Tech stack

| Layer             | Technology                                                       |
|-------------------|------------------------------------------------------------------|
| App               | Flutter and Dart (Android, iOS, web), Riverpod, go_router        |
| Backend           | Supabase: PostgreSQL with Row-Level Security, Auth, Realtime, Storage |
| Server logic      | Supabase Edge Functions (TypeScript), pg_cron                    |
| Maps              | flutter_map with OpenStreetMap, Nominatim, OpenRouteService      |
| Notifications     | Firebase Cloud Messaging (Android, web), local notifications (iOS) |
| iOS integration   | Swift and ActivityKit through platform channels                  |
| Tooling           | Python (simulator), HTML/CSS/JS (landing page)                   |
| Testing & CI      | flutter_test, pgTAP, GitHub Actions                              |

Every service runs on a free tier. The app is not published to the app stores: the
Android APK is available in the releases and the iOS build is verified in CI.

## Roadmap

- [x] **Phase 0 - Design:** data model and architecture decisions
- [ ] **Phase 1 - Skeleton:** Flutter project, structure, linting and CI for Android, web and iOS
- [ ] **Phase 2 - Accounts:** Supabase setup, sign-in with password and magic link, profiles
- [ ] **Phase 3 - Events:** events on the map, place search, invitation links and attendance
- [ ] **Phase 4 - Polls:** date and place polls with automatic closing
- [ ] **Phase 5 - On my way:** live location, real-time map, ETA and automatic deletion
- [ ] **Phase 6 - Notifications:** push on Android and web, local notifications on iOS
- [ ] **Phase 7 - Live Activity:** iOS Live Activity and persistent Android notification
- [ ] **Phase 8 - Chat:** real-time messages per event
- [ ] **Phase 9 - Release:** landing page, screenshots, demo video and APK

## Getting started

Instructions to run the app on Android and in the browser will be added in phase 1.

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE) for details.
