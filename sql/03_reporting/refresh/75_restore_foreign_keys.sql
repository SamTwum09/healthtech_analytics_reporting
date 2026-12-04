-- refresh/75_restore_foreign_keys.sql: add back the keys removed in 35, each checked once over all rows.
-- A row that breaks a key fails the refresh here; everything rolls back.
SELECT format('ALTER TABLE %s ADD CONSTRAINT %I %s', tbl, conname, def) FROM t_deferred_fk \gexec
SELECT count(*) AS restored_fks FROM pg_constraint
WHERE contype = 'f' AND connamespace = 'dw'::regnamespace AND conrelid::regclass::text LIKE 'dw.%\_\_new' \gset
\echo '   foreign keys restored and checked:' :restored_fks
