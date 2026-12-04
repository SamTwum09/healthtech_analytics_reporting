-- h2_move_provider.sql: move one provider to another department, in clinical_test ONLY (refuses elsewhere).
-- The provider is chosen once by tests/run_history_test.ps1 and passed in, so this script and
-- h3_check_history.sql always act on the same one:   -v moved_provider=<provider_id>
\set ON_ERROR_STOP on
SELECT current_database() = 'clinical_test' AS is_test_copy \gset
\if :is_test_copy
\else
  \echo 'STOP: h2_move_provider.sql only runs in clinical_test. Nothing changed.'
  \quit
\endif
\if :{?moved_provider}
\else
  \echo 'STOP: pass -v moved_provider=<provider_id> (tests/run_history_test.ps1 does). Nothing changed.'
  \quit
\endif
-- Each run moves it again, to the lowest-numbered department it is not in now.
SELECT department_id AS old_department FROM clinical.providers WHERE provider_id = :moved_provider \gset
SELECT min(department_id) AS new_department FROM clinical.departments WHERE department_id <> :old_department \gset
UPDATE clinical.providers SET department_id = :new_department WHERE provider_id = :moved_provider;
\echo '== TEST COPY ONLY: provider' :moved_provider 'moved from department' :old_department 'to' :new_department
