-- d10_reconciliation.sql: every number in the Reconciliation table of docs/data_findings.md. Read-only, 1x.
\pset footer off
\echo '== d10 Reconciliation'
SELECT 1 AS step, 'Encounters in the extract' AS stage, count(*) AS rows FROM clinical.encounters
UNION ALL SELECT 2, '... with a patient that exists', count(*) FROM clinical.encounters e JOIN clinical.patients p USING (patient_id)
UNION ALL SELECT 3, '... with a provider that exists', count(*) FROM clinical.encounters e JOIN clinical.providers p USING (provider_id)
UNION ALL SELECT 4, '... with at least one bill, diagnosis or procedure', count(*) FROM clinical.encounters e
          WHERE e.encounter_id IN (SELECT encounter_id FROM clinical.billing UNION SELECT encounter_id FROM clinical.diagnoses
                                   UNION SELECT encounter_id FROM clinical.procedures)
UNION ALL SELECT 5, 'Encounters with a discharge date', count(*) FROM clinical.encounters WHERE discharge_date IS NOT NULL
UNION ALL SELECT 6, 'Bill lines in the extract', count(*) FROM clinical.billing
UNION ALL SELECT 7, '... whose encounter exists', count(*) FROM clinical.billing b JOIN clinical.encounters e USING (encounter_id)
UNION ALL SELECT 8, '... after removing exact duplicates', count(*)
  FROM (SELECT DISTINCT b.encounter_id, b.charge_amount, b.billed_at, b.payer_type, b.paid_amount, b.payment_status
          FROM clinical.billing b JOIN clinical.encounters e USING (encounter_id)) x
UNION ALL SELECT 9, 'Diagnosis rows', count(*) FROM clinical.diagnoses
UNION ALL SELECT 10, '... distinct code per encounter (code spellings unified)', count(*)
  FROM (SELECT DISTINCT encounter_id, replace(icd10_code, '.', '') FROM clinical.diagnoses) x
ORDER BY step;

\echo '== d10b Supporting checks for statements in docs/data_findings.md'
SELECT 'duplicate bill groups on a missing encounter' AS statement, count(*) AS value
  FROM (SELECT b.encounter_id FROM clinical.billing b LEFT JOIN clinical.encounters e USING (encounter_id)
        WHERE e.encounter_id IS NULL GROUP BY b.encounter_id, b.charge_amount, b.billed_at, b.payer_type HAVING count(*) > 1) x
UNION ALL
SELECT 'existing encounters with two bills that are NOT exact duplicates', count(*)
  FROM (SELECT encounter_id FROM clinical.billing GROUP BY 1
        HAVING count(*) = 2 AND count(DISTINCT (charge_amount, billed_at, payer_type)) = 2) x
  JOIN clinical.encounters e USING (encounter_id)
UNION ALL
SELECT 'encounters with diagnoses but no primary diagnosis', count(*)
  FROM (SELECT encounter_id FROM clinical.diagnoses GROUP BY 1 HAVING count(*) FILTER (WHERE is_primary) = 0) x;
