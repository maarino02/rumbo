# ADR-0011: Delete an account

- Status: Accepted
- Date: 2026-12-23
- Builds on: [ADR-0001](0001-supabase-backend-with-rls.md) and
  [ADR-0002](0002-location-privacy-by-design.md)

## Context

Users must be able to delete their account from the app, with everything that belongs to
them. Deleting the row of `auth.users` already deletes their profile and, by cascade, their
memberships, votes, positions, push devices, messages and chat reads.

It also deleted every event they organized, for everybody in it: `events.organizer_id`
references `profiles` with `on delete cascade`. And their profile photo stays in Storage,
which no foreign key reaches and which SQL must not touch directly.

## Decision

- **Their events go to the member who has been there longest.** A `before delete`
  trigger on `profiles` makes the member with the earliest `joined_at` (the lowest id
  when two joined at the same time) the organizer of each event the user organized, also
  cancelled or past ones, and gives that member the `organizer` role. It runs in the same
  transaction as the deletion, so both happen or neither does, and it also works when an
  account is deleted from the dashboard. An event with no other member is deleted by the
  cascade, as before.
- **Their messages are deleted**, by the cascade that already exists. Whoever deletes their
  account takes with them what they wrote; the chat of the others has gaps.
- **An Edge Function, `delete-account`, does the deletion.** Deleting a user needs the
  secret key, which is never in the app. The function checks the JWT of the caller with
  `getClaims()` (`verify_jwt` is off, as in `update-location`), deletes their photo with
  the Storage API, and then deletes the user with the Auth admin API. The photo goes first:
  if deleting the user fails, the account is still there without a photo and can try
  again; in the other order a photo could be left of someone who no longer exists.
  Deleting a user who is already gone counts as done, so a retry does no harm.
- **The app asks the user to type a word to confirm**, and does not ask for the password:
  whoever signs in with a link may not have one.

## Alternatives considered

### Hand over the events in the Edge Function, before deleting the user

Everything in one place. Rejected because it is not atomic: if deleting the user failed
afterwards, the events would have changed hands and the account would still exist.

### Keep the messages as written by "a deleted account"

The conversations would still make sense. Rejected because it changes the model (an author
that can be null) and keeps text that its author wanted gone.

### A database function that deletes from `auth.users`

Atomic, and no Edge Function. Rejected because it cannot delete the photo, and the Auth API
is the supported way to delete a user.

### Confirm the deletion with a link sent by email

Safer against a stolen session. Rejected for now: one more email flow and template, for a
project without real users.

## Consequences

- Leaving the app does not break the plans of the others: their events keep going with a
  new organizer, who can edit, cancel or repeat them.
- The new organizer is not told; they see it in the event.
- Whoever has a stolen session can delete the account. The session would already give
  access to everything else.
