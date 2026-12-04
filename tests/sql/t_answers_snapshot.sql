-- t_answers_snapshot.sql: one line per reporting table: rows and a checksum of every row. Read-only.
-- Two snapshots after two refreshes of the same data must be identical (the refresh is repeatable).
\pset footer off
\pset tuples_only on
SELECT 'agg_specialty_month', count(*), md5(string_agg(t::text, '|' ORDER BY t::text)) FROM dw.agg_specialty_month t
UNION ALL SELECT 'agg_diagnosis_procedure_pair', count(*), md5(string_agg(t::text, '|' ORDER BY t::text))
          FROM dw.agg_diagnosis_procedure_pair t
UNION ALL SELECT 'agg_readmission_month', count(*), md5(string_agg(t::text, '|' ORDER BY t::text)) FROM dw.agg_readmission_month t
UNION ALL SELECT 'agg_revenue_month', count(*), md5(string_agg(t::text, '|' ORDER BY t::text)) FROM dw.agg_revenue_month t
UNION ALL SELECT 'fact_encounter', count(*), md5(string_agg(t::text, '|' ORDER BY t::text)) FROM dw.fact_encounter t
UNION ALL SELECT 'fact_billing', count(*), md5(string_agg(t::text, '|' ORDER BY t::text)) FROM dw.fact_billing t
UNION ALL SELECT 'bridge_encounter_diagnosis', count(*), md5(string_agg(t::text, '|' ORDER BY t::text)) FROM dw.bridge_encounter_diagnosis t
UNION ALL SELECT 'bridge_encounter_procedure', count(*), md5(string_agg(t::text, '|' ORDER BY t::text)) FROM dw.bridge_encounter_procedure t
UNION ALL SELECT 'dim_person', count(*), md5(string_agg(t::text, '|' ORDER BY t::text)) FROM dw.dim_person t
UNION ALL SELECT 'map_patient_person', count(*), md5(string_agg(t::text, '|' ORDER BY t::text)) FROM dw.map_patient_person t
UNION ALL SELECT 'dim_provider', count(*), md5(string_agg(t::text, '|' ORDER BY t::text)) FROM dw.dim_provider t
ORDER BY 1;
