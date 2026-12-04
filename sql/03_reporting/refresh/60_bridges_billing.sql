-- refresh/60_bridges_billing.sql: link tables (ADR-002) and bill lines (ADR-001).

-- Diagnoses: one row per visit per cleaned code (F-04, F-09). Primary if any copy was primary.
INSERT INTO dw.bridge_encounter_diagnosis__new (encounter_id, diagnosis_key, is_primary)
SELECT d.encounter_id, coalesce(dx.diagnosis_key, -1), bool_or(coalesce(d.is_primary, false))
FROM etl.stg_diagnoses d
JOIN dw.fact_encounter__new f ON f.encounter_id = d.encounter_id     -- diagnoses on unknown visits: counted in the checks
LEFT JOIN dw.dim_diagnosis dx ON dx.icd10_code = etl.clean_icd10(d.icd10_code)
GROUP BY 1, 2;

INSERT INTO dw.bridge_encounter_procedure__new (encounter_id, procedure_key)
SELECT DISTINCT p.encounter_id, coalesce(px.procedure_key, -1)
FROM etl.stg_procedures p
JOIN dw.fact_encounter__new f ON f.encounter_id = p.encounter_id
LEFT JOIN dw.dim_procedure px ON px.cpt_code = etl.clean_cpt(p.cpt_code);

-- Bills (F-03): exact duplicates (every column equal except billing_id) kept once, lowest billing_id,
-- with the dropped copies counted. Orphan bills (visit does not exist) are kept, under Unknown.
CREATE TEMP TABLE t_bill ON COMMIT DROP AS
SELECT b.*,
       row_number() OVER w AS copy_no,
       count(*)     OVER w - 1 AS duplicate_copies
FROM etl.stg_billing b
WINDOW w AS (PARTITION BY b.encounter_id, b.charge_amount, b.billed_at, b.payer_type, b.paid_amount, b.payment_status
             ORDER BY b.billing_id ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING);

INSERT INTO dw.fact_billing__new
SELECT b.billing_id, b.encounter_id, f.encounter_id,
       coalesce(f.person_key, -1), coalesce(f.specialty_key, -1),
       etl.date_key(b.billed_at), b.payer_type, b.payment_status, b.charge_amount, b.paid_amount,
       b.duplicate_copies,
       f.encounter_id IS NULL,
       coalesce(b.charge_amount < 0, false),
       coalesce(b.paid_amount > b.charge_amount, false)
FROM t_bill b
LEFT JOIN dw.fact_encounter__new f ON f.encounter_id = b.encounter_id
WHERE b.copy_no = 1;
\echo '   link tables and bill lines built'
