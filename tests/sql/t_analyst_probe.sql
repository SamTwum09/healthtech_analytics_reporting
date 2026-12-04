-- t_analyst_probe.sql: prove the analyst login can read the reports and nothing else.
--   docker compose exec -T db psql -U reporting_analyst -d reporting -f tests/sql/t_analyst_probe.sql
-- RESULT lines end in 00000 (allowed) or 42501 (refused). Run after a refresh, to cover new tables.
-- A7 needs the clinical database's name from POSTGRES_DB, which the db container sets (docker-compose.yml);
-- run it with docker compose exec as above, or it stops rather than test the wrong database.
\set ON_ERROR_STOP off
\pset footer off

\echo '== A1. Read a report (expect allowed, 00000)'
SELECT sum(encounters) AS visits FROM dw.agg_specialty_month;
\echo 'RESULT A1 read dw.agg_specialty_month:' :SQLSTATE

\echo '== A2. Read the working copies of clinical data in etl (expect 42501)'
SELECT count(*) FROM etl.stg_patients;
\echo 'RESULT A2 read etl.stg_patients:' :SQLSTATE

\echo '== A3. Read clinical data through the link in src (expect 42501)'
SELECT count(*) FROM src.patients;
\echo 'RESULT A3 read src.patients:' :SQLSTATE

\echo '== A4. Change a report table (expect 42501)'
DELETE FROM dw.agg_specialty_month WHERE false;
\echo 'RESULT A4 delete from dw.agg_specialty_month:' :SQLSTATE

\echo '== A5. Create a table in the reporting schema (expect 42501)'
CREATE TABLE dw.analyst_probe (x int);
\echo 'RESULT A5 create table in dw:' :SQLSTATE

\echo '== A6. Columns that identify a patient in the reporting tables (expect 0 columns)'
-- The contract: no patient names, full birth dates, contact details or record numbers in dw, by exact name or
-- by pattern, so a column added later is caught too. Allowed on purpose: birth_year, city and region (coarse,
-- needed by reports), patient_id (the clinical key, needed to trace a figure back), and the provider's
-- full_name in dim_provider (staff, not patients).
SELECT count(*) AS patient_identifying_columns,
       coalesce(string_agg(table_name || '.' || column_name, ', '), 'none') AS which
FROM information_schema.columns
WHERE table_schema = 'dw'
  AND (column_name IN ('first_name', 'last_name', 'middle_name', 'maiden_name', 'date_of_birth', 'birth_date')
       OR (column_name = 'full_name' AND table_name <> 'dim_provider')
       OR column_name ~ '(address|street|postcode|post_code|zip|phone|mobile|email|mrn|medical_record|national_id|ssn|passport|insurance_number)');

\echo '== A7. Read the clinical database directly (expect 42501)'
\getenv clinical_db POSTGRES_DB
\if :{?clinical_db}
\else
  \echo 'STOP: POSTGRES_DB is not set in this session, so the clinical database is unknown. Run this inside the db container (docker compose exec), where it is set.'
  \quit
\endif
\connect :clinical_db
SELECT count(*) FROM clinical.patients;
\echo 'RESULT A7 read clinical.patients:' :SQLSTATE
