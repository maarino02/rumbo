-- Tests for the supabase_realtime publication (ADR-0003): exactly the planned tables are
-- published, and each has an opaque primary key, because Realtime sends the primary key
-- of every deleted row to every subscriber, without checking any policy.

begin;

create extension if not exists pgtap with schema extensions;

select plan(2);

select set_eq(
  $$ select schemaname || '.' || tablename from pg_catalog.pg_publication_tables
     where pubname = 'supabase_realtime' $$,
  array[
    'public.events',
    'public.polls',
    'public.poll_votes',
    'public.live_locations',
    'public.event_members',
    'public.messages'
  ],
  'Exactly the planned tables are published'
);

-- A single uuid column named id. messages is the only exception: its bigint id orders the
-- chat. A table without a primary key fails too: the subquery gives NULL.
select is_empty(
  $$ select t.schemaname || '.' || t.tablename
     from pg_catalog.pg_publication_tables t
     where t.pubname = 'supabase_realtime'
       and (
         select array_agg(a.attname || ' ' || format_type(a.atttypid, null))
         from pg_catalog.pg_index i
         join pg_catalog.pg_attribute a
           on a.attrelid = i.indrelid and a.attnum = any (i.indkey)
         where i.indrelid = format('%I.%I', t.schemaname, t.tablename)::regclass
           and i.indisprimary
       ) is distinct from array[
         case when t.tablename = 'messages' then 'id bigint' else 'id uuid' end
       ] $$,
  'Every published table has a single opaque primary key named id'
);

select * from finish();

rollback;
