-- refresh/35_defer_foreign_keys.sql: remove the foreign keys from the empty __new tables before loading.
-- Checked row by row during a load they are slow; 75_restore_foreign_keys.sql adds them back and checks
-- each once, in bulk. Same keys, same protection; refresh time fell 45-55 % (docs/measurement_report.md).
CREATE TEMP TABLE t_deferred_fk ON COMMIT DROP AS
SELECT conrelid::regclass::text AS tbl, conname, pg_get_constraintdef(oid) AS def
FROM pg_constraint
WHERE contype = 'f' AND connamespace = 'dw'::regnamespace AND conrelid::regclass::text LIKE 'dw.%\_\_new';

SELECT format('ALTER TABLE %s DROP CONSTRAINT %I', tbl, conname) FROM t_deferred_fk \gexec
SELECT count(*) AS deferred_fks FROM t_deferred_fk \gset
\echo '   foreign keys deferred until after the load:' :deferred_fks
