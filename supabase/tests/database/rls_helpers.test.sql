-- Tests for the schema of the policy helpers: they live in private, which the Data API
-- does not expose, and not in public, where any signed-in user could call them through
-- /rest/v1/rpc. That the policies still work is covered by the other test files.

begin;

create extension if not exists pgtap with schema extensions;

select plan(10);

select hasnt_function('public', 'is_event_member', array['uuid'],
  'is_event_member() is not in public');
select hasnt_function('public', 'is_event_organizer', array['uuid'],
  'is_event_organizer() is not in public');
select hasnt_function('public', 'shares_event_with', array['uuid'],
  'shares_event_with() is not in public');

select has_function('private', 'is_event_member', array['uuid'],
  'is_event_member() is in private');
select has_function('private', 'is_event_organizer', array['uuid'],
  'is_event_organizer() is in private');
select has_function('private', 'shares_event_with', array['uuid'],
  'shares_event_with() is in private');

select is(
  has_schema_privilege('authenticated', 'private', 'usage'),
  true,
  'authenticated can use the private schema (the policies run as the user)'
);

select is(
  has_schema_privilege('anon', 'private', 'usage'),
  false,
  'anon cannot use the private schema'
);

select is(
  has_schema_privilege('authenticated', 'private', 'create'),
  false,
  'authenticated cannot create objects in the private schema'
);

select is(
  has_function_privilege('anon', 'private.is_event_organizer(uuid)', 'execute'),
  false,
  'anon cannot execute is_event_organizer()'
);

select * from finish();

rollback;
