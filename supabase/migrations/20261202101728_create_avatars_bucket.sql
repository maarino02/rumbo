-- Profile photos: a private Storage bucket with one object per user, and the link from
-- profiles.avatar_path to it.

-- The bucket. Private: there is no public URL, every read goes through the policies below
-- (the app asks for signed URLs that expire). The limits are enforced by the Storage API
-- on upload; the app resizes photos well below them.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'avatars',
  'avatars',
  false,
  1048576, -- 1 MiB
  array['image/jpeg', 'image/png', 'image/webp']
);

-- Policies on storage.objects (Supabase already enables Row-Level Security on it).
-- Each user owns exactly one object, named after their id: '<user id>/avatar'. Allowing
-- only that name, rather than any file in the user's folder, also keeps users from using
-- the bucket to store anything else.
-- (select auth.uid()) is evaluated once per statement instead of once per row.
-- Upserting the photo needs select, insert and update.

create policy "Users can read their own avatar"
on storage.objects for select
to authenticated
using (bucket_id = 'avatars' and name = (select auth.uid())::text || '/avatar');

create policy "Users can upload their own avatar"
on storage.objects for insert
to authenticated
with check (bucket_id = 'avatars' and name = (select auth.uid())::text || '/avatar');

-- with check too: an update cannot rename the object to another user's path.
create policy "Users can replace their own avatar"
on storage.objects for update
to authenticated
using (bucket_id = 'avatars' and name = (select auth.uid())::text || '/avatar')
with check (bucket_id = 'avatars' and name = (select auth.uid())::text || '/avatar');

create policy "Users can delete their own avatar"
on storage.objects for delete
to authenticated
using (bucket_id = 'avatars' and name = (select auth.uid())::text || '/avatar');

-- avatar_path can only point to the user's own object. Without this, a user could store
-- the path of someone else's photo in their profile, and from phase 3 the friends who
-- read that profile would be shown it.
alter table public.profiles
add constraint profiles_avatar_path_check
check (avatar_path is null or avatar_path = id::text || '/avatar');
