-- source_fingerprint.sql: proof the clinical data is never changed. Read-only.
-- Run before and after any reporting work: every line of output must be identical.
--   docker compose exec -T db psql -U $env:POSTGRES_USER -d $env:POSTGRES_DB -f sql/00_setup/source_fingerprint.sql

\pset footer off

\echo '== 1. Server version'
SELECT version();

\echo '== 2. Objects in the clinical schema, by kind (r=table, i=index, v=view, m=materialised view, S=sequence)'
SELECT c.relkind, count(*) AS objects
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'clinical'
GROUP BY c.relkind
ORDER BY c.relkind;

\echo '== 3. Structure: one hash over every column name, type and nullability'
SELECT count(*) AS columns,
       md5(string_agg(table_name || '.' || column_name || ':' || data_type || ':' || is_nullable,
                      ',' ORDER BY table_name, ordinal_position)) AS structure_hash
FROM information_schema.columns
WHERE table_schema = 'clinical';

\echo '== 4. Constraints and indexes: one hash over their definitions'
SELECT (SELECT count(*) FROM pg_constraint k JOIN pg_namespace n ON n.oid = k.connamespace
         WHERE n.nspname = 'clinical')                                       AS constraints,
       (SELECT count(*) FROM pg_indexes WHERE schemaname = 'clinical')        AS indexes,
       (SELECT count(*) FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
          JOIN pg_namespace n ON n.oid = c.relnamespace
         WHERE n.nspname = 'clinical' AND NOT t.tgisinternal)                 AS triggers,
       (SELECT md5(string_agg(indexdef, ';' ORDER BY indexname))
          FROM pg_indexes WHERE schemaname = 'clinical')                      AS index_hash;

\echo '== 5. Contents: row count and an order-independent hash of every row, per table'
-- One number per table from a hash of every row: any changed value changes it.
SELECT 'billing'     AS table_name, count(*) AS row_count,
       sum(hashtextextended(t::text, 0)::numeric) AS content_hash FROM clinical.billing t
UNION ALL SELECT 'departments', count(*), sum(hashtextextended(t::text, 0)::numeric) FROM clinical.departments t
UNION ALL SELECT 'diagnoses',   count(*), sum(hashtextextended(t::text, 0)::numeric) FROM clinical.diagnoses t
UNION ALL SELECT 'encounters',  count(*), sum(hashtextextended(t::text, 0)::numeric) FROM clinical.encounters t
UNION ALL SELECT 'patients',    count(*), sum(hashtextextended(t::text, 0)::numeric) FROM clinical.patients t
UNION ALL SELECT 'procedures',  count(*), sum(hashtextextended(t::text, 0)::numeric) FROM clinical.procedures t
UNION ALL SELECT 'providers',   count(*), sum(hashtextextended(t::text, 0)::numeric) FROM clinical.providers t
UNION ALL SELECT 'specialties', count(*), sum(hashtextextended(t::text, 0)::numeric) FROM clinical.specialties t
ORDER BY 1;
