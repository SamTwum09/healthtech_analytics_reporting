-- t_refresh_log.sql: the most recent refresh runs. Read-only.
-- Every run records when it started and, if it ended normally, when it finished. A skipped run stops at
-- the lock before doing any work, so it has no duration; a run that died has no finish time.
\pset footer off
SELECT run_id, status, started_at, finished_at,
       CASE WHEN status = 'skipped'    THEN 'none: skipped at the start'
            WHEN finished_at IS NULL   THEN 'unknown: did not finish'
            ELSE (finished_at - started_at)::text END AS duration,
       message
FROM etl.refresh_log ORDER BY run_id DESC LIMIT 5;
