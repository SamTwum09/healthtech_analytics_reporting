-- t_refresh_log.sql: the most recent refresh runs. Read-only.
\pset footer off
SELECT run_id, status, started_at, finished_at - started_at AS duration, message
FROM etl.refresh_log ORDER BY run_id DESC LIMIT 5;
