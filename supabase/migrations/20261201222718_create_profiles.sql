-- Public data of each user: one row per auth.users row, created by a trigger on sign-up.

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  -- 1 to 50 characters with no whitespace at either end (\s also matches tabs, line breaks
  -- and non-breaking spaces), so a name always has at least one visible character.
  display_name text not null check (
    char_length(display_name) between 1 and 50
    and display_name !~ '^\s|\s$'
  ),
  -- Path of the photo in Storage. Its bucket and constraints come with the avatars migration.
  avatar_path text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.profiles is 'Public data of each user. Rows are created by handle_new_user().';

-- Keeps updated_at current. Generic: later tables reuse it with their own trigger.
create function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger set_updated_at
before update on public.profiles
for each row execute function public.set_updated_at();

-- Creates the profile of every new user.
-- security definer: it runs as its owner, because the role that inserts into auth.users
-- cannot write to public.profiles. The empty search_path forces fully qualified names, so
-- objects with the same name in another schema cannot replace the ones used here.
create function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_display_name text;
begin
  -- The metadata is sent by the client, so it is cleaned instead of trusted: a value that
  -- breaks the CHECK constraint would make the whole sign-up fail. Whitespace is removed
  -- with the same \s class the constraint uses, before and after cutting to 50 characters
  -- (the cut can leave a space at the end).
  new_display_name := regexp_replace(
    left(
      regexp_replace(coalesce(new.raw_user_meta_data ->> 'display_name', ''), '^\s+|\s+$', '', 'g'),
      50
    ),
    '\s+$', ''
  );

  -- Fallback when no name was sent (for example, a first sign-in with a magic link): the
  -- part of the email before the @. The user can change it from the profile screen.
  if new_display_name = '' then
    new_display_name := left(split_part(coalesce(new.email, ''), '@', 1), 50);
  end if;

  -- Only email sign-in is enabled, so this means an unsupported sign-up method.
  if new_display_name = '' then
    raise exception 'Cannot derive a display name for user %', new.id;
  end if;

  insert into public.profiles (id, display_name)
  values (new.id, new_display_name);

  return new;
end;
$$;

create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

-- Functions in public are reachable through the API (/rest/v1/rpc). These are only meant
-- to run as triggers, which does not require the EXECUTE privilege.
revoke execute on function public.set_updated_at() from public, anon, authenticated;
revoke execute on function public.handle_new_user() from public, anon, authenticated;

-- Row-Level Security: which rows. Until events exist (phase 3), a profile is only
-- visible to its owner. There are no insert or delete policies: rows are created by the
-- trigger and deleted by the cascade from auth.users.
alter table public.profiles enable row level security;

create policy "Users can read their own profile"
on public.profiles for select
to authenticated
using (id = (select auth.uid()));

create policy "Users can update their own profile"
on public.profiles for update
to authenticated
using (id = (select auth.uid()))
with check (id = (select auth.uid()));

-- Privileges: which operations and columns. Supabase grants everything on new tables in
-- public to the API roles by default; replace that with the minimum the app needs.
revoke all on table public.profiles from anon, authenticated;
grant select on table public.profiles to authenticated;
grant update (display_name, avatar_path) on table public.profiles to authenticated;
