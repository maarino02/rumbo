# Rumbo app

Flutter app for Android, iOS and the web. See the [main README](../README.md) for the
project overview and how to run it.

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

## Configuration

The app reads its backend address at build time from `config/local.json` or
`config/production.json` (`--dart-define-from-file`). Only public values go there: the
Supabase URL, the publishable key and the web address (`WEB_URL`) used in sign-in and
invitation links. Every other key stays on the server.
