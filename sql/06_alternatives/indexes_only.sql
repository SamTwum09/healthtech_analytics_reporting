-- indexes_only.sql: the "just add indexes" alternative, given its best chance.
-- Runs ONLY on the throwaway copy clinical_test (scripts/run_indexes_only.ps1), never on the clinical database:
-- the brief forbids touching it. Same tables and data as the clinical schema; only these indexes are added.
-- Each index is shaped for one baseline query (sql/01_baseline) and carries the columns that query reads
-- (INCLUDE), so the database can answer from the index alone where that helps.
\set ON_ERROR_STOP on
\timing on

-- Q1 (visits and patients by specialty, type, month): every column Q1 reads, in one index.
CREATE INDEX ix_alt_enc_q1 ON clinical.encounters (specialty_id, visit_type, admission_date) INCLUDE (patient_id);

-- Q2 (diagnosis x procedure on the same visit): both sides of the join, sorted by visit, with the code.
CREATE INDEX ix_alt_dx_enc ON clinical.diagnoses  (encounter_id) INCLUDE (icd10_code);
CREATE INDEX ix_alt_px_enc ON clinical.procedures (encounter_id) INCLUDE (cpt_code);

-- Q3 (readmissions): "another visit of the same patient within 30 days" is a lookup by patient and date.
CREATE INDEX ix_alt_enc_q3 ON clinical.encounters (patient_id, admission_date) INCLUDE (encounter_id);

-- Q4 (revenue): bills by visit, with the amounts and date.
CREATE INDEX ix_alt_bill_enc ON clinical.billing (encounter_id) INCLUDE (billed_at, charge_amount, paid_amount);

-- Fresh statistics and visibility map, so the planner can use the indexes fully (index-only scans).
VACUUM (ANALYZE) clinical.encounters, clinical.diagnoses, clinical.procedures, clinical.billing;
\timing off

\echo '== Space the indexes take (the first cost: disk; the second, extra work on every write, is not measured here)'
SELECT c.relname AS index_name, t.relname AS on_table, pg_size_pretty(pg_relation_size(c.oid)) AS size
FROM pg_class c JOIN pg_index i ON i.indexrelid = c.oid JOIN pg_class t ON t.oid = i.indrelid
WHERE c.relname LIKE 'ix_alt_%' ORDER BY c.relname;
SELECT pg_size_pretty(sum(pg_relation_size(c.oid))) AS total_added FROM pg_class c WHERE c.relname LIKE 'ix_alt_%';
