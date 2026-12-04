-- h9_drop_test_dbs.sql: delete the throwaway test databases.
\set ON_ERROR_STOP on
DROP DATABASE IF EXISTS reporting_test WITH (FORCE);
DROP DATABASE IF EXISTS clinical_test  WITH (FORCE);
\echo '== Test databases removed.'
