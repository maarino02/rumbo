# Rumbo app

Flutter app for Android, iOS and the web. See the [main README](../README.md) for the
project overview and the [development guide](../docs/development.md) for how to run it.

## Code structure

The code in `lib/` is organized by feature, not by type of file:

```text
lib/
├── main.dart          # entry point
├── app/               # app-wide setup: root widget, router, theme
├── core/              # shared by several features: config, Supabase client, real time, clock, widgets, map
└── features/
    └── <feature>/
        ├── data/          # repositories: the only layer that talks to Supabase
        ├── domain/        # immutable models and business rules, no Flutter imports
        └── presentation/  # screens, widgets and their state
```

- A feature only has the layers it needs: `home` is a single screen, so it only has
  `presentation/`.
- Dependencies point inwards: `presentation` uses `domain` and `data`, `data` uses
  `domain`, and `domain` depends on nothing else in the app.
- Imports always use the package name (`package:rumbo/...`), never relative paths.
- `test/` mirrors the structure of `lib/`. Shared test doubles live in `test/helpers/`.

## Icon

The icon is drawn in `icon/icon.svg` (the whole icon) and `icon/mark.svg` (only the mark, for
the Android adaptive icon). To change it, edit both, export each one to a PNG of 1024 x 1024
with the same name and run `dart run flutter_launcher_icons`, which writes the icons of the
three platforms. Read the comments in `flutter_launcher_icons.yaml` first: it also changes
files that must be restored.

## Release key

Android only updates an app if the new version is signed with the same key, so the published
APK has a key of its own. Gradle reads it from two environment variables:

- `RUMBO_KEYSTORE`: the full path of the keystore, a PKCS12 file with the key under the
  alias `rumbo`.
- `RUMBO_KEYSTORE_PASSWORD`: its password.

Without them, release builds are signed with the debug key of the machine: enough to try
them, but not to update an app installed from the releases. With only one, the build fails.

## Configuration

The app reads its backend address at build time from `config/local.json` or
`config/production.json` (`--dart-define-from-file`). Only public values go there: the
Supabase URL, the publishable key and the web address (`WEB_URL`) used in sign-in and
invitation links. Every other key stays on the server.

Push notifications use one Firebase project in every environment. Its client configuration
is public by design, like the publishable key, and is in three places:
`lib/core/config/firebase_config.dart` (web), `web/push/firebase-messaging-sw.js` (the
service worker, which cannot read the first) and `android/app/google-services.json`. A test
checks that they match, and that the service worker loads the same version of the Firebase
SDK as the Flutter plugin.

To use your own project, register an Android and a web app in it, replace those values and
the VAPID key (Project settings > Cloud Messaging > Web Push certificates), and set the
service account of the same project in the `send-notifications` function.
