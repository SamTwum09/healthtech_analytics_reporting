-- 01_setup_check.sql: prove the link works AND cannot write to the clinical database.
--   docker compose exec -T db psql -U $env:POSTGRES_USER -d reporting -f sql/03_reporting/01_setup_check.sql
-- Checks 3 and 4 MUST fail (no ON_ERROR_STOP); their RESULT lines should show 42501 permission denied.
\pset footer off

\echo '== 1. Foreign tables in schema src (expect 9: the 8 clinical tables + clinical_columns, for the contract check)'
SELECT foreign_table_name FROM information_schema.foreign_tables
WHERE foreign_table_schema = 'src' ORDER BY 1;

\echo '== 2. Row counts read THROUGH the link (expect the same 8 counts as load.sql)'
SELECT 'billing' AS tbl, count(*) FROM src.billing UNION ALL
SELECT 'departments', count(*) FROM src.departments UNION ALL
SELECT 'diagnoses',   count(*) FROM src.diagnoses   UNION ALL
SELECT 'encounters',  count(*) FROM src.encounters  UNION ALL
SELECT 'patients',    count(*) FROM src.patients    UNION ALL
SELECT 'procedures',  count(*) FROM src.procedures  UNION ALL
SELECT 'providers',   count(*) FROM src.providers   UNION ALL
SELECT 'specialties', count(*) FROM src.specialties ORDER BY 1;

\echo '== 3. Write attempt THROUGH the link (expect ERROR: permission denied for table specialties)'
BEGIN;
UPDATE src.specialties SET specialty_name = specialty_name WHERE specialty_id = -999;
ROLLBACK;
\echo 'RESULT 3 (error code, message):' :LAST_ERROR_SQLSTATE :LAST_ERROR_MESSAGE

\echo '== 4. Insert attempt THROUGH the link (expect ERROR: permission denied for table specialties)'
BEGIN;
\unset LAST_ERROR_MESSAGE
INSERT INTO src.specialties (specialty_id, specialty_name) VALUES (-999, 'should never be written');
ROLLBACK;
\echo 'RESULT 4 (error code, message):' :LAST_ERROR_SQLSTATE :LAST_ERROR_MESSAGE

\echo '== 5. Permissions held by reporting_reader on the clinical tables (expect SELECT only, 8 tables)'
SELECT option_value AS src_db
FROM pg_options_to_table((SELECT srvoptions FROM pg_foreign_server WHERE srvname = 'clinical_src'))
WHERE option_name = 'dbname' \gset
\connect :src_db
SELECT privilege_type, count(*) AS tables
FROM information_schema.role_table_grants
WHERE grantee = 'reporting_reader' AND table_schema = 'clinical'
GROUP BY 1 ORDER BY 1;
SELECT rolsuper, rolcreatedb, rolcreaterole FROM pg_roles WHERE rolname = 'reporting_reader';
