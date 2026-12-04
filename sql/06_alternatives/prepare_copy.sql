-- prepare_copy.sql: fresh statistics and visibility map on the throwaway copy clinical_test, before the
-- no-index timing (scripts/run_indexes_only.ps1). indexes_only.sql runs the same VACUUM after building its
-- indexes, so the two timed runs differ only in the indexes. Runs ONLY on clinical_test.
\set ON_ERROR_STOP on
VACUUM (ANALYZE) clinical.encounters, clinical.diagnoses, clinical.procedures, clinical.billing;
