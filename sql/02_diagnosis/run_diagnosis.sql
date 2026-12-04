-- run_diagnosis.sql: runs every diagnosis check in order (1x extract loaded). Read-only.
--   docker compose exec -T db psql -X -U $env:POSTGRES_USER -d $env:POSTGRES_DB -f sql/02_diagnosis/run_diagnosis.sql |
--       Out-File -Encoding utf8 evidence/diagnosis_1x.txt
\set ON_ERROR_STOP on
\pset pager off
SELECT 'encounters loaded' AS check, count(*) FROM clinical.encounters;
\ir d01_references.sql
\ir d02_specialty.sql
\ir d03_patients.sql
\ir d04_billing.sql
\ir d05_stays.sql
\ir d06_codes.sql
\ir d07_history.sql
\ir d08_text_values.sql
\ir d09_effects.sql
\ir d10_reconciliation.sql
