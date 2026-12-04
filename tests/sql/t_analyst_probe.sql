-- t_analyst_probe.sql: prove the analyst login can read the reports and nothing else.
--   docker compose exec -T db psql -U reporting_analyst -d reporting -f tests/sql/t_analyst_probe.sql
-- RESULT lines end in 00000 (allowed) or 42501 (refused). Run after a refresh, to cover new tables.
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

\echo '== A6. Patient names or full birth dates in the reporting tables (expect 0 columns)'
SELECT count(*) AS name_or_birth_date_columns
FROM information_schema.columns
WHERE table_schema = 'dw' AND column_name IN ('first_name', 'last_name', 'date_of_birth');

\echo '== A7. Read the clinical database directly (expect 42501)'
\getenv clinical_db POSTGRES_DB
\connect :clinical_db
SELECT count(*) FROM clinical.patients;
\echo 'RESULT A7 read clinical.patients:' :SQLSTATE
