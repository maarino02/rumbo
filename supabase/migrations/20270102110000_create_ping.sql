-- Free projects are paused after a week without database activity. A scheduled GitHub
-- workflow calls this function through the Data API twice a week: it runs a real query, and
-- a good answer also means that the API and the database are up.

-- The only function open to signed-out callers. It reads no table and takes no arguments,
-- so there is nothing in it to protect.
create function public.ping()
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select now();
$$;

revoke execute on function public.ping() from public, anon, authenticated;
grant execute on function public.ping() to anon;
