-- Members of an event can see each other: name and profile photo. Until now a profile
-- and its photo were only visible to their owner.

-- Whether the caller and another user belong to at least one common event.
-- security definer: it reads event_members without its policies, as is_event_member()
-- does. mine is found through event_members_user_id_idx and theirs through the unique
-- key (event_id, user_id).
create function public.shares_event_with(uid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.event_members mine
    join public.event_members theirs on theirs.event_id = mine.event_id
    where mine.user_id = (select auth.uid())
      and theirs.user_id = uid
  );
$$;

-- Called from the policies below, so authenticated needs it. Through /rest/v1/rpc it only
-- answers what the caller can already see in event_members.
revoke execute on function public.shares_event_with(uuid) from public, anon;
grant execute on function public.shares_event_with(uuid) to authenticated;

-- Profiles: one read policy replaces the old one, instead of adding a second policy.
-- PostgreSQL would combine two permissive policies with OR, the same result, but it has
-- to evaluate both, and the Supabase Performance Advisor warns about it.
drop policy "Users can read their own profile" on public.profiles;

create policy "Users can read their own and their co-members' profiles"
on public.profiles for select
to authenticated
using (id = (select auth.uid()) or public.shares_event_with(id));

-- Avatars: same rule for the photos, read through signed URLs. The object name is text
-- and has to be cast to uuid. PostgreSQL does not guarantee the order in which the
-- operands of AND or OR are evaluated, so a cast next to the format check could still
-- fail on a name that is not a uuid. CASE does guarantee it: the cast only runs on names
-- with the '<uuid>/avatar' format.
drop policy "Users can read their own avatar" on storage.objects;

create policy "Users can read their own and their co-members' avatars"
on storage.objects for select
to authenticated
using (
  bucket_id = 'avatars'
  and (
    name = (select auth.uid())::text || '/avatar'
    or case
      when name ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/avatar$'
        then public.shares_event_with(split_part(name, '/', 1)::uuid)
      else false
    end
  )
);
