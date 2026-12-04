-- h7_race_check.sql: after two refreshes ran at once, is the data right and the run log true? (ADR-006)
-- Read-only, on reporting_test.
\pset footer off
\echo '== R1. Data: does the layer still match the clinical copy? (visits equal; money and rate unchanged)'
SELECT (SELECT count(*) FROM src.encounters)                         AS source_visits,
       (SELECT count(*) FROM dw.fact_encounter)                      AS layer_visits,
       (SELECT sum(charge_amount) FROM dw.fact_billing)              AS layer_billed,
       (SELECT round(100.0 * sum(readmissions) / sum(index_stays), 2) FROM dw.agg_readmission_month) AS readmission_pct,
       (SELECT count(*) FROM dw.dim_provider)                        AS provider_versions;
SELECT 'R1 RESULT: ' || CASE WHEN (SELECT count(*) FROM src.encounters) = (SELECT count(*) FROM dw.fact_encounter)
                             THEN 'PASS' ELSE 'FAIL' END AS r1_result;
\echo '== R2. The run log: one row per run, as written'
SELECT run_id, status, to_char(finished_at - started_at, 'MI:SS') AS duration, coalesce(message, '') AS message
FROM etl.refresh_log ORDER BY run_id;
\echo '== R3. Runs whose log contradicts itself (status succeeded, message says interrupted)'
SELECT count(*) AS contradictory_log_rows
FROM etl.refresh_log WHERE status = 'succeeded' AND message LIKE 'interrupted%';
\echo '== R4. When each run copied the data and swapped it in (did the second wait for the first?)'
SELECT run_id, step, to_char(finished_at, 'HH24:MI:SS') AS finished
FROM etl.refresh_step WHERE step IN ('stage', 'swap') ORDER BY finished_at;
