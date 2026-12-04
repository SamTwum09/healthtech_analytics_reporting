-- t_answers_snapshot.sql: one line per reporting table: rows and a checksum of every row. Read-only
-- (the helper below is a temporary function, gone when the session ends).
-- Two snapshots after two refreshes of the same data must be identical (the refresh is repeatable).
\set ON_ERROR_STOP on
\pset footer off
\pset tuples_only on

-- Checksum of a whole table: hash each row, then hash the sorted row hashes. Hashing rows first keeps the
-- joined text at 32 bytes per row, so a table can reach about 30 million rows before PostgreSQL's 1 GB
-- limit on one text value; the largest table here (diagnosis links) has about 3 million rows at 12x (about 100 MB).
CREATE FUNCTION pg_temp.table_checksum(tbl regclass, OUT row_count bigint, OUT checksum text)
LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE format('SELECT count(*), md5(coalesce(string_agg(md5(t::text), '''' ORDER BY md5(t::text)), ''''))
                    FROM %s t', tbl)
    INTO row_count, checksum;
END $$;

SELECT table_name, c.row_count, c.checksum
FROM unnest(ARRAY['agg_specialty_month', 'agg_diagnosis_procedure_pair', 'agg_readmission_month',
                  'agg_revenue_month', 'fact_encounter', 'fact_billing', 'bridge_encounter_diagnosis',
                  'bridge_encounter_procedure', 'dim_person', 'map_patient_person', 'dim_provider']) AS table_name
CROSS JOIN LATERAL pg_temp.table_checksum(('dw.' || table_name)::regclass) AS c
ORDER BY table_name;
