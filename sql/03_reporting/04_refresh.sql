-- 04_refresh.sql: the nightly refresh. Rebuilds the reporting layer from the clinical data.
-- Run as the pipeline login (scripts/run_refresh.ps1 does this every night):
--   docker compose exec -T db psql -U reporting_etl -d reporting -v ON_ERROR_STOP=1 -f sql/03_reporting/04_refresh.sql
-- If it stops with an error, 06_mark_failed.sql records the failure (the nightly scripts run it).
-- Steps (one file each in refresh/):
--   lock      one refresh at a time; a second one logs "skipped" and stops (ADR-006)
--   05, 10    check the clinical columns, then copy the 8 clinical tables (the only read of clinical)
--   20-75     build everything in ONE transaction: any error undoes it all, reports keep last night's data
--   80, 85    7 checks (a failure stops the swap), then save the trust-check measurements
--   swap      put the new tables live in milliseconds; log the result

\set ON_ERROR_STOP on
SET application_name = 'healthtech_refresh';
SET client_min_messages = warning;   -- hide routine "does not exist, skipping" notices
-- Cancel any step running over 30 min (longest measured: 108 s at 12x), so a hung run cannot block later
-- nights. Test with -v step_timeout=5s.
\if :{?step_timeout}
\else
    \set step_timeout 30min
\endif
SET statement_timeout = :'step_timeout';

-- One refresh at a time (ADR-006). -v test_skip_lock=1 skips the lock for the race test, on reporting_test only.
\if :{?test_skip_lock}
    SELECT current_database() = 'reporting_test' AS lock_skip_allowed \gset
    \if :lock_skip_allowed
        \echo '!! TEST ONLY: refresh lock skipped on reporting_test (ADR-006 demonstration)'
        SELECT true AS got_lock \gset
    \else
        \echo 'STOP: test_skip_lock is only allowed on reporting_test. Nothing changed.'
        \quit
    \endif
\else
    SELECT pg_try_advisory_lock(hashtext('healthtech_reporting_refresh')) AS got_lock \gset
\endif
-- -v test_fail=1 forces an error inside the build, on reporting_test only (tests/run_failure_test.ps1).
\if :{?test_fail}
    SELECT current_database() = 'reporting_test' AS fail_allowed \gset
    \if :fail_allowed
    \else
        \echo 'STOP: test_fail is only allowed on reporting_test. Nothing changed.'
        \quit
    \endif
\endif
\if :got_lock
\else
    INSERT INTO etl.refresh_log (status, finished_at, message)
    VALUES ('skipped', clock_timestamp(), 'another refresh was already running');
    \echo '== SKIPPED: another refresh is already running. Recorded in etl.refresh_log.'
    \quit
\endif

-- We hold the lock, so a run still marked "running" must have died: record it as failed.
UPDATE etl.refresh_log
SET status = 'failed',   -- finished_at stays empty: when it stopped is unknown
    message = 'interrupted: the run ended before finishing (found by a later run)'
WHERE status = 'running';

SELECT to_regclass('etl.refresh_step') IS NOT NULL AND to_regclass('etl.dq_metric') IS NOT NULL AS has_step_table \gset
\if :has_step_table
\else
    \echo 'STOP: etl.refresh_step or etl.dq_metric is missing. Run sql/03_reporting/02_ddl_persistent.sql once, then re-run.'
    \quit
\endif
INSERT INTO etl.refresh_log (status) VALUES ('running') RETURNING run_id \gset
\echo '== Refresh run' :run_id 'started'

\ir refresh/00_functions.sql
\echo '-- 1/4 staging the clinical data'
\ir refresh/05_source_contract.sql
SELECT etl.mark_step(:run_id, 'source contract') AS s \gset
\echo '      [source contract:' :s 's]'
\ir refresh/10_stage.sql
SELECT etl.mark_step(:run_id, 'stage') AS s \gset
\echo '      [stage:' :s 's]'

\echo '-- 2/4 building (one transaction)'
BEGIN;
SET LOCAL work_mem = '64MB';           -- this transaction only; server defaults unchanged
\ir refresh/20_reference_dims.sql
SELECT etl.mark_step(:run_id, 'reference dims') AS s \gset
\echo '      [reference dims:' :s 's]'
\ir refresh/30_provider_history.sql
SELECT etl.mark_step(:run_id, 'provider history') AS s \gset
\echo '      [provider history:' :s 's]'
\if :{?test_fail}
    \echo '!! TEST ONLY: forcing an error inside the build on reporting_test'
    SELECT 1 / 0 AS forced_test_failure;
\endif

DROP TABLE IF EXISTS dw.dim_person__new, dw.map_patient_person__new, dw.fact_encounter__new,
                     dw.bridge_encounter_diagnosis__new, dw.bridge_encounter_procedure__new, dw.fact_billing__new,
                     dw.agg_specialty_month__new, dw.agg_diagnosis_procedure_pair__new,
                     dw.agg_readmission_month__new, dw.agg_revenue_month__new CASCADE;
\set sfx __new
\ir 03_ddl_rebuilt.sql
SELECT etl.mark_step(:run_id, 'create __new tables') AS s \gset
\echo '      [create __new tables:' :s 's]'
\ir refresh/35_defer_foreign_keys.sql
\ir refresh/40_person.sql
SELECT etl.mark_step(:run_id, 'people') AS s \gset
\echo '      [people:' :s 's]'
\ir refresh/50_fact_encounter.sql
\ir refresh/60_bridges_billing.sql
SELECT etl.mark_step(:run_id, 'link tables + bills') AS s \gset
\echo '      [link tables + bills:' :s 's]'
\ir refresh/70_summaries.sql
SELECT etl.mark_step(:run_id, 'summaries') AS s \gset
\echo '      [summaries:' :s 's]'
\ir refresh/75_restore_foreign_keys.sql
SELECT etl.mark_step(:run_id, 'foreign keys added + checked') AS s \gset
\echo '      [foreign keys added + checked:' :s 's]'
ANALYZE dw.dim_person__new, dw.map_patient_person__new, dw.fact_encounter__new, dw.bridge_encounter_diagnosis__new,
        dw.bridge_encounter_procedure__new, dw.fact_billing__new, dw.agg_specialty_month__new,
        dw.agg_diagnosis_procedure_pair__new, dw.agg_readmission_month__new, dw.agg_revenue_month__new;
SELECT etl.mark_step(:run_id, 'analyze') AS s \gset
\echo '      [analyze:' :s 's]'

\echo '-- 3/4 checking'
\ir refresh/80_checks.sql
SELECT etl.mark_step(:run_id, 'checks') AS s \gset
\echo '      [checks:' :s 's]'
\ir refresh/85_quality_metrics.sql
SELECT etl.mark_step(:run_id, 'trust-check measurements') AS s \gset
\echo '      [trust-check measurements:' :s 's]'

\echo '-- 4/4 swapping in'
CALL etl.swap_in(ARRAY['dim_person', 'map_patient_person', 'fact_encounter', 'bridge_encounter_diagnosis',
                       'bridge_encounter_procedure', 'fact_billing', 'agg_specialty_month',
                       'agg_diagnosis_procedure_pair', 'agg_readmission_month', 'agg_revenue_month']);
SELECT etl.mark_step(:run_id, 'swap') AS s \gset
\echo '      [swap:' :s 's]'

-- Patient names and birth dates are needed only to match duplicate records (F-02); empty the copy once used.
TRUNCATE etl.stg_patients;

UPDATE etl.refresh_log
SET status = 'succeeded', finished_at = clock_timestamp(), row_counts = :'row_counts'::jsonb
WHERE run_id = :run_id;
COMMIT;

SELECT run_id, status, finished_at - started_at AS duration FROM etl.refresh_log WHERE run_id = :run_id;
\echo '== Refresh run' :run_id 'succeeded'
