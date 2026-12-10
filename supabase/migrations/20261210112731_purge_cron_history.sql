-- pg_cron keeps one row per run of every job in cron.job_run_details: 1440 a day for the
-- job that closes polls alone, and the table is never emptied on its own. This job keeps
-- the last 7 days, enough to check whether a job has been failing. Runs that have not
-- finished (end_time still NULL) are kept. pg_cron uses UTC, so it runs at 03:00 UTC.
select cron.schedule(
  'purge-cron-history',
  '0 3 * * *',
  $$delete from cron.job_run_details where end_time < now() - interval '7 days'$$
);
