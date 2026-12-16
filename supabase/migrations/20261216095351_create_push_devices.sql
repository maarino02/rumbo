-- Devices that receive push notifications through Firebase Cloud Messaging (ADR-0005).
-- A device is one installation of the app: a phone, or a browser on the web. iOS is left
-- out: without a paid Apple account it has no push (ADR-0004).

create table public.push_devices (
  id uuid primary key default gen_random_uuid(),
  -- The Firebase Installation ID (FID): the address a push is sent to. Firebase owns its
  -- format, so only its length is bounded. Unique: a device belongs to one account at a
  -- time, the last one that signed in on it.
  installation_id text not null unique
    check (char_length(installation_id) between 1 and 200),
  user_id uuid not null references public.profiles (id) on delete cascade,
  platform text not null check (platform in ('android', 'web')),
  -- Last time the app registered: it does so every time it starts, so an old date means
  -- a device that is no longer used.
  updated_at timestamptz not null default now()
);

comment on table public.push_devices is
  'Installations of the app that receive push notifications. Visible only to their owner.';

-- Finding the devices of a user, and the cascade when an account is deleted.
create index push_devices_user_id_idx on public.push_devices (user_id);

create trigger set_updated_at
before update on public.push_devices
for each row execute function public.set_updated_at();

-- Registers the device of the caller, or refreshes it. If it was registered by another
-- account, it changes hands: someone may have signed out without a connection, and their
-- notifications must not reach whoever uses the phone next.
--
-- security definer: no policy could allow changing the row of another user. It is safe
-- because the caller can only give a device to themselves, and nobody can read the
-- installation ids of other users.
create function public.register_device(fid text, platform text)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  insert into public.push_devices (installation_id, user_id, platform)
  values (fid, (select auth.uid()), register_device.platform)
  on conflict (installation_id) do update
  set user_id = excluded.user_id, platform = excluded.platform;
$$;

alter table public.push_devices enable row level security;

create policy "Users can read their own devices"
on public.push_devices for select
to authenticated
using (user_id = (select auth.uid()));

-- Signing out, or turning notifications off.
create policy "Users can delete their own devices"
on public.push_devices for delete
to authenticated
using (user_id = (select auth.uid()));

-- No insert or update: register_device() is the only way in.
revoke all on table public.push_devices from anon, authenticated;
grant select, delete on table public.push_devices to authenticated;

revoke execute on function public.register_device(text, text) from public, anon;
grant execute on function public.register_device(text, text) to authenticated;
