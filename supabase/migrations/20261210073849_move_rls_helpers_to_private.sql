-- Moves the security definer helpers of the policies out of the API.
--
-- The Data API only exposes the schemas listed in its settings (public and
-- graphql_public). In public, any signed-in user could call these helpers directly at
-- /rest/v1/rpc/<name>. They only answer about the caller, so nothing leaked, but the
-- policies are their only callers and the API should not offer them.
--
-- The policies keep working unchanged: PostgreSQL stores the function they call by its
-- identity (OID), not by its name, so it follows the function to its new schema. The
-- privileges of the functions (execute for authenticated only) move with them too.

create schema private;

-- A new schema grants nothing to PUBLIC; revoke anyway so that the intent is explicit.
revoke all on schema private from public;

-- The policies run as the signed-in user, who must be able to reach the functions.
-- anon has no policy that calls them.
grant usage on schema private to authenticated;

alter function public.is_event_member(uuid) set schema private;
alter function public.is_event_organizer(uuid) set schema private;
alter function public.shares_event_with(uuid) set schema private;
