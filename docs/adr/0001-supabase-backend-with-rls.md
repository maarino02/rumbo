# ADR-0001: Supabase as the only backend, with Row-Level Security

- Status: Accepted
- Date: 2026-12-01

## Context

Rumbo is a mobile and web app for organizing meetups with friends. It needs user
accounts, a relational data model (events, members, polls, votes, messages), real-time
updates for live locations and chat, file storage for profile photos, scheduled jobs
(closing polls, deleting locations) and a small amount of server-side logic (route
calculation, push notifications).

The project also has practical constraints:

- It is built and maintained by a single developer, so there should be as little
  infrastructure to run as possible.
- The budget is zero, and no service that asks for a credit card can be used.
- It is a public portfolio project, and the data model is the part that best shows SQL
  and database design skills.

Without a server of our own, the app talks directly to the backend from the user's
device. Anything the app can do, anyone with the public API key can try to do with a
script, so access rules cannot live in the client.

## Decision

Supabase on the free plan is the only backend. It provides a PostgreSQL database with an
auto-generated API, authentication, Realtime, Storage, Edge Functions and the `pg_cron`
extension.

The main elements are:

- **Authorization in the database.** Row-Level Security is enabled on every table and
  denies by default. Every access rule is a policy, so it applies to every client: the
  Flutter app on any platform, the Python simulator and any script using the public key.
- **Membership as the access model.** Being a member of an event (`event_members`) is
  what grants access to its data. The checks are two `security definer` helper
  functions, `is_event_member()` and `location_window_open()`, described in the
  [data model](../data-model.md#row-level-security).
- **Business rules where they cannot be skipped.** Constraints (`CHECK`, keys, partial
  unique indexes), triggers and `security definer` functions such as `join_event()`
  enforce the rules. The app checks the same rules only to give a better experience.
- **Secrets stay on the server.** The app only contains the project URL and the public
  `anon` key. Keys for third-party services and the `service_role` key live in Supabase
  and GitHub Actions secrets and are only used by Edge Functions and CI.
- **Schema as code.** Tables, policies, functions and scheduled jobs are created by
  versioned SQL migrations in `supabase/migrations/`, applied with the Supabase CLI and
  run locally with Docker.

## Alternatives considered

### Firebase (Firestore, Authentication, Cloud Functions)

Firebase has a free plan, a mature Flutter SDK and real-time updates built in.

Rejected because the data is relational: members, polls, options and votes are naturally
tables with foreign keys and constraints, and modelling them as documents means
duplicating data and keeping it consistent by hand. Firestore security rules are less
expressive than SQL policies and harder to test against real queries. Cloud Functions,
needed for scheduled jobs and server logic, require the pay-as-you-go plan, which asks
for a credit card.

### A custom backend (for example FastAPI or Django with PostgreSQL)

Full control over the API, and access rules written in application code.

Rejected because it needs a server that is always on, which means paying for hosting
or using free tiers that sleep or ask for a card. Authentication, real-time updates over
WebSockets and file storage would have to be built and secured from scratch, which is a
large amount of work that does not add to what the project is meant to show.

### Self-hosted backend (PocketBase, Appwrite)

Open source, with a similar feature set and no vendor dependency.

Rejected for the same reason as a custom backend: it still needs a server to run on.

## Consequences

### Positive

- No server to deploy, patch or keep alive.
- Access rules live in one place and apply to every client, including future ones.
- The data model is plain PostgreSQL: constraints, indexes, functions and policies can be
  read, reviewed and tested as SQL.
- Authentication, Realtime and Storage come ready to use and integrate with the same
  policies.
- Every service involved is free.

### Negative and risks

- There is no API layer between the client and the data: a mistake in a policy exposes
  data directly, with no second chance to catch it.
- Some features are specific to Supabase (`auth.uid()`, the Realtime service, Storage
  policies), which ties the project to it.
- Free projects are paused after a week without activity, so a public demo can be
  asleep when someone opens it.
- Logic written in SQL functions and triggers is harder to debug than application code.

### Mitigations

- Every policy has pgTAP tests that act as different users (owner, member, non-member,
  anonymous) and check both what must be allowed and what must be denied, run locally
  with `supabase test db` and in CI.
- A test fails if any table in the `public` schema has Row-Level Security disabled.
- Supabase is open source and can be self-hosted, and the schema is standard PostgreSQL
  kept in migrations, so leaving Supabase would mean replacing the services around the
  database, not the data model.
- A scheduled GitHub workflow calls the database twice a week, so the project is not
  paused. A paused project does not wake up on its own: it is restored from the dashboard.
- SQL functions stay small, each with a single purpose and its own tests.
