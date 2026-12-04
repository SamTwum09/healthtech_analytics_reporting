-- t_index_sizes.sql: space used by the reporting tables and their indexes. Read-only.
\pset footer off
\echo '== Size of every reporting table and its indexes'
SELECT c.relname AS table_name,
       c.reltuples::bigint AS rows_estimate,
       pg_size_pretty(pg_table_size(c.oid))   AS table_size,
       (SELECT count(*) FROM pg_index i WHERE i.indrelid = c.oid) AS indexes,
       pg_size_pretty(pg_indexes_size(c.oid)) AS index_size
FROM pg_class c
WHERE c.relnamespace = 'dw'::regnamespace AND c.relkind = 'r'
ORDER BY pg_total_relation_size(c.oid) DESC;
\echo '== Totals'
SELECT pg_size_pretty(sum(pg_table_size(c.oid)))   AS all_tables,
       pg_size_pretty(sum(pg_indexes_size(c.oid))) AS all_indexes,
       round(100.0 * sum(pg_indexes_size(c.oid)) / sum(pg_total_relation_size(c.oid)), 1) AS index_share_pct,
       pg_size_pretty(pg_database_size('reporting')) AS whole_reporting_database
FROM pg_class c WHERE c.relnamespace = 'dw'::regnamespace AND c.relkind = 'r';
\echo '== Every index (name and what it is on)'
SELECT tablename, indexname, indexdef FROM pg_indexes WHERE schemaname = 'dw' ORDER BY tablename, indexname;
