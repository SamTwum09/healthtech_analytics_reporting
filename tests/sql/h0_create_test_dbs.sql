-- h0_create_test_dbs.sql: create empty throwaway clinical_test and reporting_test databases.
-- Runs from the clinical database only to issue CREATE DATABASE; nothing in it is touched. Safe to re-run.
\set ON_ERROR_STOP on
DROP DATABASE IF EXISTS reporting_test WITH (FORCE);
DROP DATABASE IF EXISTS clinical_test  WITH (FORCE);
CREATE DATABASE clinical_test;
\echo '== Empty clinical_test created. Next: schema.sql + load.sql into it (supplied scripts, unchanged).'
