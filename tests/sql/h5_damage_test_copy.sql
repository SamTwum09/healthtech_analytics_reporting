-- h5_damage_test_copy.sql: damage clinical_test ONLY, the way real feeds break, to prove the trust
-- check notices. Refuses to run anywhere else.
\set ON_ERROR_STOP on
SELECT current_database() = 'clinical_test' AS is_test_copy \gset
\if :is_test_copy
\else
  \echo 'STOP: h5_damage_test_copy.sql only runs in clinical_test. Nothing changed.'
  \quit
\endif
BEGIN;
-- 1. A billing feed sends 500 lines twice.
INSERT INTO clinical.billing
    (billing_id, encounter_id, charge_amount, payer_type, billed_at, paid_amount, payment_status)
SELECT b.billing_id + 90000000,
       b.encounter_id,
       b.charge_amount,
       b.payer_type,
       b.billed_at,
       b.paid_amount,
       b.payment_status
FROM clinical.billing b ORDER BY b.billing_id LIMIT 500;
-- 2. A hospital's August visits fail to arrive (their bills, diagnoses and procedures still do).
DELETE FROM clinical.encounters e USING clinical.departments d
WHERE d.department_id = e.department_id
  AND d.hospital_id = (SELECT min(hospital_id) FROM clinical.departments)
  AND e.admission_date >= DATE '2026-08-01';
-- 3. A new system writes a diagnosis code a new way ("I-10"), and another writes it in lower case with a space.
UPDATE clinical.diagnoses SET icd10_code = 'I-10'
WHERE diagnosis_id IN (SELECT diagnosis_id FROM clinical.diagnoses WHERE icd10_code = 'I10' ORDER BY diagnosis_id LIMIT 200);
UPDATE clinical.diagnoses SET icd10_code = 'i10 '
WHERE diagnosis_id IN (SELECT diagnosis_id FROM clinical.diagnoses WHERE icd10_code = 'I10' ORDER BY diagnosis_id LIMIT 200);
COMMIT;
\echo '== TEST COPY ONLY: 500 bill lines duplicated; one hospital''s August visits removed; 200 codes written "I-10", 200 written "i10 "'
