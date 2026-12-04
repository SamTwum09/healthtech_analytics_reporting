-- h3_check_history.sql: what did the refresh record for the moved provider? Read-only, on reporting_test.
-- The provider is the one tests/run_history_test.ps1 moves:   -v moved_provider=<provider_id>
\set ON_ERROR_STOP on
\pset footer off
\if :{?moved_provider}
\else
  \echo 'STOP: pass -v moved_provider=<provider_id> (tests/run_history_test.ps1 does).'
  \quit
\endif

\echo '== H1. Last refresh runs'
SELECT run_id, status, row_counts ->> 'dim_provider_versions' AS provider_versions_after_run
FROM etl.refresh_log ORDER BY run_id;

\echo '== H2. Versions of the moved provider'
SELECT p.provider_key, p.provider_id, d.department_id, d.department_name, p.valid_from, p.valid_to,
       p.is_current, p.history_basis, p.created_run_id, p.closed_run_id
FROM dw.dim_provider p JOIN dw.dim_department d ON d.department_key = p.department_key
WHERE p.provider_id = :moved_provider ORDER BY p.valid_from;

\echo '== H3. Integrity for ALL providers (expect 0, 0, 0)'
CREATE TEMP TABLE provider_integrity AS
WITH current_versions AS (        -- how many current versions each provider has (must be exactly 1)
    SELECT provider_id, count(*) FILTER (WHERE is_current) AS current_count
    FROM dw.dim_provider WHERE provider_id IS NOT NULL GROUP BY provider_id
), version_edges AS (             -- each version's start next to the previous version's end
    SELECT valid_from, lag(valid_to) OVER (PARTITION BY provider_id ORDER BY valid_from) AS previous_valid_to
    FROM dw.dim_provider WHERE provider_id IS NOT NULL
)
SELECT (SELECT count(*) FROM current_versions WHERE current_count <> 1)        AS providers_without_exactly_one_current,
       (SELECT count(*) FROM version_edges
         WHERE previous_valid_to IS NOT NULL AND previous_valid_to <> valid_from) AS gaps_or_overlaps_between_versions,
       (SELECT count(*) FROM dw.fact_encounter f JOIN dw.dim_provider p ON p.provider_key = f.provider_key
         WHERE f.provider_key <> -1
           AND NOT (f.admission_date >= p.valid_from AND f.admission_date < p.valid_to)) AS visits_joined_to_wrong_version;
SELECT * FROM provider_integrity;
SELECT 'H3 RESULT: ' || CASE WHEN providers_without_exactly_one_current + gaps_or_overlaps_between_versions
                                    + visits_joined_to_wrong_version = 0 THEN 'PASS' ELSE 'FAIL' END AS h3_result
FROM provider_integrity;
DROP TABLE provider_integrity;

\echo '== H4. The moved provider''s past visits: which version and department do they show? (expect unchanged)'
SELECT f.provider_key, f.department_basis, d.department_id, d.department_name, d.hospital_name, count(*) AS visits,
       min(f.admission_date) AS first_visit, max(f.admission_date) AS last_visit
FROM dw.fact_encounter f JOIN dw.dim_department d ON d.department_key = f.department_key
WHERE f.provider_id = :moved_provider GROUP BY 1, 2, 3, 4, 5 ORDER BY 1, 2, 3;
