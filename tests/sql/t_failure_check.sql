-- t_failure_check.sql: after a refresh that failed on purpose (tests/run_failure_test.ps1), on reporting_test.
-- Prints one "name=value" line per check, for the runner to read.
\pset footer off
\pset tuples_only on
\pset format unaligned
SELECT 'last_status=' || status FROM etl.refresh_log ORDER BY run_id DESC LIMIT 1;
SELECT 'last_finished_recorded=' || (finished_at IS NOT NULL) FROM etl.refresh_log ORDER BY run_id DESC LIMIT 1;
SELECT 'last_message=' || coalesce(message, '') FROM etl.refresh_log ORDER BY run_id DESC LIMIT 1;
SELECT 'runs_left_running=' || count(*) FROM etl.refresh_log WHERE status = 'running';
SELECT 'patient_copy_rows=' || count(*) FROM etl.stg_patients;
