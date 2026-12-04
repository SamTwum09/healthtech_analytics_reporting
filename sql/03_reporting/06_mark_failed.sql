-- 06_mark_failed.sql: record a refresh that stopped with an error, straight away.
-- Run by scripts/run_refresh.ps1 and scripts/run_refresh.sh when 04_refresh.sql exits non-zero:
--   psql -X -U reporting_etl -d reporting -v exit_code=3 -f sql/03_reporting/06_mark_failed.sql
-- Without it the run stays "running" until the next night's run finds it, and the trust-check page built
-- right after the failure would still say OK. It also empties the copy of patient names and birth dates
-- (etl.stg_patients), which a run that fails part-way leaves behind.
-- Takes the refresh lock first (ADR-006), so it never touches a run that is still going.

\set ON_ERROR_STOP on
\if :{?exit_code}
\else
    \set exit_code unknown
\endif

SELECT pg_try_advisory_lock(hashtext('healthtech_reporting_refresh')) AS got_lock \gset
\if :got_lock
    UPDATE etl.refresh_log
    SET status = 'failed', finished_at = clock_timestamp(),
        message = 'stopped by an error (psql exit code ' || :'exit_code' || '); see the log in logs/'
    WHERE status = 'running';
    SELECT to_regclass('etl.stg_patients') IS NOT NULL AS has_patient_copy \gset
    \if :has_patient_copy
        TRUNCATE etl.stg_patients;
    \endif
    SELECT pg_advisory_unlock(hashtext('healthtech_reporting_refresh')) AS unlocked \gset
    \echo '== Failed run recorded in etl.refresh_log; copied patient names removed.'
\else
    \echo '== Another refresh holds the lock; the failed run will be recorded by the next run.'
\endif
