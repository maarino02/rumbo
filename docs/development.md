# Development guide

How to run Rumbo locally, deploy the backend, and what the workflows do. For what the app is
and why it is built this way, see the [README](../README.md).

## Requirements

- Flutter **3.50.1**. The exact version is pinned in `app/pubspec.yaml`, and
  `flutter pub get` fails with a clear message if another version is installed.
- For Android: Android Studio with the Android SDK and an emulator (or a device).
- For the web: Google Chrome.
- For the backend: [Docker Desktop](https://www.docker.com/products/docker-desktop/) and
  the [Supabase CLI](https://supabase.com/docs/guides/local-development/cli/getting-started),
  which run the whole Supabase stack locally.
- For the Edge Functions checks: [Deno](https://deno.com/) 2.9 (`winget install DenoLand.Deno`
  on Windows). Serving the function locally does not need it: the Supabase CLI runs it in
  a container.
- iOS builds need a Mac with Xcode. Every pull request is built for iOS in CI. To install
  the app on an iPhone, see the [guide](ios-install.md).

## Run the backend

```sh
git clone https://github.com/maarino02/rumbo.git
cd rumbo
supabase start          # Postgres, Auth, Storage and the rest, with the migrations applied
```

The local stack includes Supabase Studio at http://127.0.0.1:54323 and Mailpit at
http://127.0.0.1:54324, which catches the confirmation, magic link and password reset emails.

Polls close automatically: a pg_cron job runs every minute, also in the local stack, so
a poll that expires while you test is closed within a minute. Another job deletes shared
locations once the location window of their event has closed.

## Run the route service

Attendees share their location through the `update-location` Edge Function, which also
asks [openrouteservice](https://openrouteservice.org/) for the distance and arrival time
to the event. To serve it locally with routes:

1. Sign up for a free HeiGIT account at https://account.heigit.org/signup and copy your
   API key from the dashboard (one account and key per person).
2. Copy `supabase/functions/.env.example` to `supabase/functions/.env` and paste the key
   after `ORS_API_KEY=`. The file is ignored by Git.
3. Serve the function, with the local stack running:

   ```sh
   supabase functions serve update-location
   ```

Without a key, the function still saves positions, without distance or arrival time.

The hosted project needs the function and the key too. Migrations and functions are
deployed by hand, before merging an app version that uses them:

```sh
supabase db push --remote
supabase secrets set --env-file supabase/functions/.env
supabase functions deploy update-location
supabase functions deploy send-notifications
supabase functions deploy delete-account
```

`delete-account` needs no secret of its own: Supabase gives every function the project
URL and keys.

## Run the notifications service

The `send-notifications` Edge Function sends what is waiting in the `notifications` table
through Firebase Cloud Messaging. To run it locally:

1. Create a Firebase project on the free Spark plan, which needs no card, without Google
   Analytics.
2. In the Google Cloud console, create a service account in that project with only the role
   "Firebase Cloud Messaging API Admin", and download a JSON key. Keep it out of the
   repository.
3. Fill in `FCM_SERVICE_ACCOUNT` (the JSON key in one line, between single quotes) and
   `NOTIFICATIONS_JOB_SECRET` (any long random text) in `supabase/functions/.env`.
4. Serve both functions with `supabase functions serve`, and call this one:

   ```sh
   curl -X POST http://127.0.0.1:54321/functions/v1/send-notifications -H "x-job-secret: <your secret>"
   ```

A job of the database calls it every minute if something is waiting. It needs the address
and the secret in Vault, created once in the SQL editor of each environment:

```sql
select vault.create_secret('http://kong:8000/functions/v1/send-notifications', 'send_notifications_url');
select vault.create_secret('<your secret>', 'notifications_job_secret');
```

That address is the local one. The hosted project uses
`https://<project ref>.supabase.co/functions/v1/send-notifications` and a different secret,
and its function also needs `WEB_URL` (see `supabase/functions/.env.example`). Without
these two values, notifications are saved but never sent.

## Run the app

```sh
cd app
flutter pub get
flutter run -d chrome --web-port=3000 --dart-define-from-file=config/local.json   # web
flutter run --dart-define-from-file=config/local.json                            # Android
```

`config/local.json` points the app to the local stack, and `config/production.json` to
the hosted project. Both only hold public values: the project URL and the publishable key.
The web app must run on port 3000, the address the local stack allows in its sign-in links.
On the Android emulator, forward the local ports first:

```sh
adb reverse tcp:54321 tcp:54321   # Supabase API
adb reverse tcp:54324 tcp:54324   # Mailpit, to open the emails in the emulator
```

Invitation links point to the `WEB_URL` of the config file. With the local stack they
look like `http://localhost:3000/invite/?code=...`: open one in the browser where the web
app is running to try joining an event.

## Simulate attendees

With the local stack and the route service running, the simulator moves three fake
attendees (walking, cycling and driving) towards an event. It needs Python 3.13 and
nothing else.

1. In the app, create an event that starts in less than an hour, with a place on the map.
2. Copy its invitation link and pass the code at the end of it:

   ```sh
   python simulator/simulate.py --invite CODE
   ```

They share a position every 10 seconds and move 10 times faster than in real life, so they
arrive in about two minutes (change it with `--interval` and `--speed`). Each run makes
about 30 requests to openrouteservice. Press Ctrl+C to stop and delete their positions.
The simulator refuses to run against anything other than a local stack.

## Checks

The same checks run in CI on every pull request:

```sh
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test
supabase db lint        # from the repository root
supabase test db        # pgTAP tests of the Row-Level Security policies
```

And for each Edge Function, from its folder in `supabase/functions`:

```sh
deno fmt --check
deno lint
deno check --frozen *.ts
deno test --frozen      # fake services: no database, network or key needed
```

And for the simulator, from `simulator`:

```sh
python -m unittest      # no database or network needed
```

The code structure of the app is described in [app/README.md](../app/README.md).

## Continuous integration

GitHub Actions runs on every pull request and on `main`:

- **Analyze and format** and **Test** (Ubuntu)
- **Build Android APK**, available as a download from the run for 7 days (Ubuntu)
- **Build web** (Ubuntu) and **Build iOS** without code signing, checking that the
  Live Activity is inside the app (macOS)
- **Database tests**: applies the migrations to a local PostgreSQL, lints the schema and
  runs the pgTAP tests of the Row-Level Security policies (Ubuntu)
- **Edge Function**: formats, lints, type-checks and tests every Edge Function with Deno,
  checking that each `deno.lock` matches its `deno.json` (Ubuntu)
- **Simulator**: runs the Python tests of the simulator (Ubuntu)

All checks except the iOS build are required to merge into `main`. The iOS build runs on
macOS runners, which can take a long time to start: it still runs on every pull request
and on `main`, and a failure there is fixed right away in a follow-up pull request.
Every push to `main` publishes the web version to GitHub Pages, with the landing page of
`landing/` in `/rumbo/about/`. Actions are pinned to
commit SHAs and updated by Dependabot.

Maven Central sometimes answers the shared IP addresses of GitHub-hosted runners with
"429 Too Many Requests", so the Android build downloads its Maven Central artifacts from
Google's public mirror. A Gradle init script in `.github/gradle/` sets this up only in CI.

### Keeping the backend awake

Supabase pauses a free project after a week without database activity. The **Keep the
backend awake** workflow asks the database for the time twice a week, and fails if there is
no answer. If the project was paused anyway, restore it from the Supabase dashboard.

### Releases

Pushing a version tag such as `v1.0.0` runs the **Release** workflow. It checks that the
commit is in `main` and that the tag matches the version in `app/pubspec.yaml`, builds the
APK for ARM phones, checks that it is signed with the release key and leaves it in a draft
release, which is tried and published by hand. A tag such as `v1.0.0-rc.1` makes a
pre-release.

The key is in a GitHub environment that only `v*` tags can use, so no branch or pull request
can read it. The job that holds the key cannot write to the repository, and the job that
writes the release runs no code from it.

## Third-party services

The app uses free public services and follows their usage policies:

- **Auth emails** (confirmation, magic link and password reset) from the hosted project
  go through a Gmail account used only by the app, as custom SMTP: Supabase's own sender
  only reaches the members of the project, and only with custom SMTP can the templates be
  edited. Gmail allows about 500 emails a day. Its app password is only in the Supabase
  dashboard, and the templates of `supabase/templates/` are pasted there by hand, with
  the subjects of `supabase/config.jsonc`. Locally, every email goes to Mailpit.
- **Map tiles** from [OpenStreetMap](https://www.openstreetmap.org/), with the
  attribution shown on every map and the app's own `User-Agent`. Tiles are cached on the
  device. Map data © OpenStreetMap contributors, available under the
  [Open Database License](https://www.openstreetmap.org/copyright).
- **Place search** with [Nominatim](https://nominatim.org/): at most one request per
  second, only when the user asks for a search (no search as you type) and with the app's
  own `User-Agent` (on the web, the browser sends the page address instead).
- **Routes** (distance and arrival time) with [openrouteservice](https://openrouteservice.org/)
  by HeiGIT, on its free Standard plan: 2,000 route requests a day and 40 a minute. As
  HeiGIT recommends, only the server calls it: the app sends its position to an Edge
  Function, which holds the API key as a Supabase secret, so the key is never in the app.
  HeiGIT receives only coordinates and the travel mode, never who they belong to (see
  [ADR-0002](adr/0002-location-privacy-by-design.md)). © openrouteservice by HeiGIT |
  Data from OpenStreetMap; its results are licensed under
  [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/).
