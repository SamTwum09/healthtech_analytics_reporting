-- h2_move_provider.sql: move one provider to another department, in clinical_test ONLY (refuses elsewhere).
\set ON_ERROR_STOP on
SELECT current_database() = 'clinical_test' AS is_test_copy \gset
\if :is_test_copy
\else
  \echo 'STOP: h2_move_provider.sql only runs in clinical_test. Nothing changed.'
  \quit
\endif
-- Same provider every time (lowest ID); each run moves it again.
SELECT provider_id, department_id AS old_department
FROM clinical.providers ORDER BY provider_id LIMIT 1 \gset
SELECT min(department_id) AS new_department FROM clinical.departments WHERE department_id <> :old_department \gset
UPDATE clinical.providers SET department_id = :new_department WHERE provider_id = :provider_id;
\echo '== TEST COPY ONLY: provider' :provider_id 'moved from department' :old_department 'to' :new_department
