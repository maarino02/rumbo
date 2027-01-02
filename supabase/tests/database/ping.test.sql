-- Tests for ping(), which a scheduled workflow calls without a session.

begin;

create extension if not exists pgtap with schema extensions;

select plan(5);

select is(
  (select prosecdef from pg_proc where oid = to_regprocedure('public.ping()')),
  false,
  'ping() runs with the privileges of the caller'
);

select volatility_is('public', 'ping', array[]::text[], 'stable',
  'ping() writes nothing, so it can be called with GET');

select function_privs_are('public', 'ping', array[]::text[], 'anon', array['EXECUTE'],
  'Signed-out callers can call ping()');

select function_privs_are('public', 'ping', array[]::text[], 'authenticated', array[]::text[],
  'The app has no use for ping()');

set local role anon;

select is(public.ping(), now(), 'ping() answers with the time of the server');

select * from finish();

rollback;
