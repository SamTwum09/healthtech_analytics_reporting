-- 02_ddl_check.sql: list the reporting tables and keys, and prove overlapping provider versions are refused.
--   docker compose exec -T db psql -U reporting_etl -d reporting -f sql/03_reporting/02_ddl_check.sql
\pset footer off

\echo '== 1. Tables in dw and etl, with column and row counts (expect 27 after a refresh: 16 in dw, 11 in etl incl. 8 stg_ copies)'
SELECT c.relnamespace::regnamespace AS schema, c.relname AS table_name,
       (SELECT count(*) FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped) AS columns,
       (xpath('/row/n/text()',
              query_to_xml(format('SELECT count(*) AS n FROM %s', c.oid::regclass), false, true, '')))[1]::text::bigint
           AS rows_now
FROM pg_class c
WHERE c.relkind = 'r' AND c.relnamespace IN ('dw'::regnamespace, 'etl'::regnamespace)
ORDER BY 1, 2;

\echo '== 2. Foreign keys: which table points at which (expect 21, none pointing at a __new table)'
SELECT conrelid::regclass AS from_table, confrelid::regclass AS to_table, conname
FROM pg_constraint
WHERE contype = 'f' AND connamespace IN ('dw'::regnamespace, 'etl'::regnamespace)
ORDER BY 1, 2;

\echo '== 3. Unknown (-1) rows in every dimension (expect 1 each)'
SELECT 'dim_specialty'  AS dim, count(*) FROM dw.dim_specialty  WHERE specialty_key  = -1 UNION ALL
SELECT 'dim_department',        count(*) FROM dw.dim_department WHERE department_key = -1 UNION ALL
SELECT 'dim_diagnosis',         count(*) FROM dw.dim_diagnosis  WHERE diagnosis_key  = -1 UNION ALL
SELECT 'dim_procedure',         count(*) FROM dw.dim_procedure  WHERE procedure_key  = -1 UNION ALL
SELECT 'dim_provider',          count(*) FROM dw.dim_provider   WHERE provider_key   = -1;

\echo '== 4. Calendar (expect 13,149 days, 2000-01-01 to 2035-12-31)'
SELECT count(*) AS days, min(calendar_date), max(calendar_date) FROM dw.dim_date;

\echo '== 5. The database refuses overlapping provider versions (expect ERROR ... conflicting key value violates exclusion constraint)'
BEGIN;
INSERT INTO dw.dim_provider (provider_id, full_name, specialty_key, department_key, valid_from, valid_to, is_current, history_basis)
VALUES (-42, 'test', -1, -1, DATE '2025-01-01', DATE '2025-06-01', false, 'observed'),
       (-42, 'test', -1, -1, DATE '2025-05-01', DATE '9999-12-31', true,  'observed');
ROLLBACK;
\echo 'RESULT 5 (error code, message):' :LAST_ERROR_SQLSTATE :LAST_ERROR_MESSAGE
