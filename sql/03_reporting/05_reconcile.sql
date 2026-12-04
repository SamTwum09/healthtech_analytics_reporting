-- 05_reconcile.sql: does the reporting layer account for every clinical visit, patient, bill and cent? Read-only.
--   docker compose exec -T db psql -U reporting_etl -d reporting -f sql/03_reporting/05_reconcile.sql
-- R1-R11: source figure next to layer figure, with the expected difference (headings show the 1x values).
-- VERDICT at the end: 10 checks that must hold at any scale; stops with an error if one fails.
\pset footer off

\echo '== R1. Last refresh (expect status succeeded)'
SELECT run_id, status, started_at, finished_at - started_at AS duration, message
FROM etl.refresh_log ORDER BY run_id DESC LIMIT 3;

\echo '== R2. Rows: source vs layer (expect visits and patients equal; bills = loaded + dropped duplicate copies)'
SELECT 'visits'   AS item, (SELECT count(*) FROM src.encounters) AS source,
       (SELECT count(*) FROM dw.fact_encounter) AS layer, 0::bigint AS dropped_duplicates
UNION ALL
SELECT 'bill lines', (SELECT count(*) FROM src.billing),
       (SELECT count(*) FROM dw.fact_billing), (SELECT sum(duplicate_copies) FROM dw.fact_billing)
UNION ALL
SELECT 'patient IDs', (SELECT count(*) FROM src.patients),
       (SELECT count(*) FROM dw.map_patient_person), 0
UNION ALL
SELECT 'diagnosis rows -> distinct cleaned codes per visit', (SELECT count(*) FROM src.diagnoses),
       (SELECT count(*) FROM dw.bridge_encounter_diagnosis), NULL
UNION ALL
SELECT 'procedure rows -> distinct codes per visit', (SELECT count(*) FROM src.procedures),
       (SELECT count(*) FROM dw.bridge_encounter_procedure), NULL;

\echo '== R3. Money: source vs layer (expect layer billed = source total - duplicate copies, to the cent)'
SELECT (SELECT sum(charge_amount) FROM src.billing)                          AS source_all_charges,
       (SELECT sum(duplicate_copies * charge_amount) FROM dw.fact_billing)   AS duplicate_copies_money,
       (SELECT sum(charge_amount) FROM dw.fact_billing)                      AS layer_billed,
       (SELECT sum(charge_amount) FROM src.billing)
         - (SELECT sum(duplicate_copies * charge_amount) FROM dw.fact_billing)
         - (SELECT sum(charge_amount) FROM dw.fact_billing)                  AS difference_should_be_0;

\echo '== R4. Findings as flags (expect: F-05 312 / 180, F-06 2806, F-07 1397, F-08 95 / 240)'
SELECT count(*) FILTER (WHERE is_never_closed)               AS f05_never_closed,
       count(*) FILTER (WHERE is_discharge_before_admission) AS f05_discharge_before_admission,
       count(*) FILTER (WHERE is_empty_encounter)            AS f06_empty,
       count(*) FILTER (WHERE is_specialty_mismatch)         AS f07_specialty_mismatch,
       count(*) FILTER (WHERE is_unknown_patient)            AS f08_unknown_patient,
       count(*) FILTER (WHERE is_unknown_provider)           AS f08_unknown_provider
FROM dw.fact_encounter;

\echo '== R5. Bills as flags (expect 420 duplicate groups, GH 872,820.60; 310 orphan lines + 1 dropped orphan copy = 311)'
SELECT count(*) FILTER (WHERE duplicate_copies > 0)                AS f03_duplicate_groups,
       sum(duplicate_copies * charge_amount)                       AS f03_duplicate_money,
       count(*) FILTER (WHERE is_orphan)                           AS f03_orphan_lines_kept,
       sum(charge_amount) FILTER (WHERE is_orphan)                 AS f03_orphan_money_kept,
       count(*) FILTER (WHERE is_negative_charge)                  AS f03_negative_lines_kept,
       count(*) FILTER (WHERE is_overpaid)                         AS f03_overpaid_lines_kept
FROM dw.fact_billing;

\echo '== R6. People (F-02): expect 424 people formed from 848 IDs; 40,096 people from 40,520 IDs'
SELECT match_rule, count(*) AS patient_ids, count(DISTINCT person_key) AS people,
       count(*) FILTER (WHERE is_uncorroborated_namesake) AS namesake_ids_not_merged
FROM dw.map_patient_person GROUP BY 1 ORDER BY 1;

\echo '== R7. Provider department on visits (ADR-004; expect recorded 81,254 / inferred 52,035 / unknown 5,399)'
SELECT department_basis, count(*) AS visits, round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS pct
FROM dw.fact_encounter GROUP BY 1 ORDER BY 1;

\echo '== R8. Readmission (Q3): literal rate must equal the baseline query (25.04 %); default explained step by step'
SELECT sum(index_stays_literal) AS literal_index, sum(readmissions_literal) AS literal_readmitted,
       round(100.0 * sum(readmissions_literal) / sum(index_stays_literal), 2) AS literal_rate_pct,
       sum(index_stays) AS default_index, sum(readmissions) AS default_readmitted,
       round(100.0 * sum(readmissions) / sum(index_stays), 2) AS default_rate_pct
FROM dw.agg_readmission_month;
-- Steps from the diagnosis figure (d09: 23,984 stays, 5.97 %) to the agreed definition.
-- Joins only: IN / NOT IN over big lists turns into row-by-row checks at scale.
WITH f AS (SELECT * FROM dw.fact_encounter),
idx AS (SELECT * FROM f WHERE visit_type = 'inpatient' AND discharge_date IS NOT NULL
          AND coalesce(discharge_disposition, '') NOT IN ('expired', 'transferred', 'planned_readmission')
          AND discharge_date <= (SELECT max(admission_date) FROM f) - 30),
by_patient_id AS (SELECT DISTINCT i.encounter_id FROM idx i
          JOIN f n ON n.patient_id = i.patient_id AND n.encounter_id <> i.encounter_id AND n.visit_type = 'inpatient'
                  AND n.admission_date > i.discharge_date AND n.admission_date <= i.discharge_date + 30)
SELECT count(*)                                                                    AS diagnosis_index_stays,
       count(b.encounter_id)                                                       AS diagnosis_readmitted,
       count(*) FILTER (WHERE i.discharge_date < i.admission_date)                 AS minus_impossible_stays,
       count(*) FILTER (WHERE i.is_unknown_patient)                                AS minus_unknown_patients,
       count(b.encounter_id) FILTER (WHERE i.is_readmit_index)                     AS readmitted_matching_patient_id,
       count(*) FILTER (WHERE i.is_readmit_index AND i.is_readmitted_30d)          AS readmitted_matching_person
FROM idx i LEFT JOIN by_patient_id b ON b.encounter_id = i.encounter_id;

\echo '== R9. Diagnosis-procedure pairs (Q2; expect 300 pairs, top pair 1,619 visits, 20 diagnosis codes)'
SELECT count(*) AS pairs, max(encounters) AS top_pair_visits,
       (SELECT count(*) FROM dw.dim_diagnosis WHERE diagnosis_key <> -1) AS diagnosis_codes,
       (SELECT count(*) FROM dw.dim_procedure WHERE procedure_key <> -1) AS procedure_codes
FROM dw.agg_diagnosis_procedure_pair;

\echo '== R9b. Lift (F-12): how far each pair is from chance (1.0 = no link). z: read at 1x only (clones inflate it)'
SELECT min(base_visits) = max(base_visits) AS one_base, min(base_visits) AS base_visits,
       min(lift) AS lowest_lift, percentile_cont(0.5) WITHIN GROUP (ORDER BY lift) AS median_lift, max(lift) AS highest_lift,
       count(*) FILTER (WHERE lift BETWEEN 0.9 AND 1.1) AS pairs_within_10pct_of_chance,
       count(*) FILTER (WHERE lift > 1.1) AS pairs_above,
       count(*) FILTER (WHERE abs(z_score) >= 3.8) AS pairs_beyond_chance_z38
FROM dw.agg_diagnosis_procedure_pair;
SELECT dx.icd10_code, px.cpt_code, a.encounters, a.expected_visits, a.lift, a.z_score
FROM dw.agg_diagnosis_procedure_pair a
JOIN dw.dim_diagnosis dx USING (diagnosis_key) JOIN dw.dim_procedure px USING (procedure_key)
WHERE a.lift > 1.1 OR abs(a.z_score) >= 3.8 ORDER BY a.z_score DESC;

\echo '== R10. Q1 totals: visits per specialty in the layer vs the source (expect identical)'
WITH src_n AS (SELECT specialty_id, count(*) AS n FROM src.encounters GROUP BY 1),
     lay_n AS (SELECT specialty_key, sum(encounters) AS n FROM dw.agg_specialty_month GROUP BY 1)
SELECT s.specialty_name, sn.n AS source_visits, ln.n AS layer_visits
FROM dw.dim_specialty s
LEFT JOIN src_n sn ON sn.specialty_id  = s.specialty_id
LEFT JOIN lay_n ln ON ln.specialty_key = s.specialty_key
WHERE sn.n IS NOT NULL OR ln.n IS NOT NULL
ORDER BY 1;

\echo '== R11. No double counting through the link tables (ADR-002): revenue joined once per visit = fact revenue'
WITH dx_visits AS (SELECT DISTINCT encounter_id FROM dw.bridge_encounter_diagnosis)
SELECT sum(b.charge_amount) FILTER (WHERE NOT b.is_orphan)                       AS revenue_from_fact,
       coalesce(sum(b.charge_amount) FILTER (WHERE d.encounter_id IS NOT NULL), 0)
     + coalesce(sum(b.charge_amount) FILTER (WHERE NOT b.is_orphan AND d.encounter_id IS NULL), 0)
                                                                                  AS revenue_via_bridge_once_per_visit,
       (SELECT sum(b2.charge_amount) FROM dw.fact_billing b2
          JOIN dw.bridge_encounter_diagnosis d2 ON d2.encounter_id = b2.encounter_id) AS revenue_if_summed_through_bridge_WRONG
FROM dw.fact_billing b LEFT JOIN dx_visits d ON d.encounter_id = b.encounter_id;

\echo '== VERDICT. Checks that must hold at any scale (stops with an error if one fails)'
CREATE TEMP TABLE reconcile_verdict AS
WITH last_run AS (SELECT status FROM etl.refresh_log WHERE status <> 'skipped' ORDER BY run_id DESC LIMIT 1),
src_spec AS (SELECT specialty_id, count(*) AS n FROM src.encounters GROUP BY 1),
lay_spec AS (SELECT s.specialty_id, sum(a.encounters) AS n
             FROM dw.agg_specialty_month a JOIN dw.dim_specialty s USING (specialty_key) GROUP BY 1),
dx_visits AS (SELECT DISTINCT encounter_id FROM dw.bridge_encounter_diagnosis),
bridge AS (SELECT sum(b.charge_amount) FILTER (WHERE NOT b.is_orphan) AS fact_rev,
                  coalesce(sum(b.charge_amount) FILTER (WHERE d.encounter_id IS NOT NULL), 0)
                + coalesce(sum(b.charge_amount) FILTER (WHERE NOT b.is_orphan AND d.encounter_id IS NULL), 0)
                  AS once_rev
           FROM dw.fact_billing b LEFT JOIN dx_visits d ON d.encounter_id = b.encounter_id)
SELECT * FROM (VALUES
  ('V01 last refresh succeeded',
   (SELECT status FROM last_run) = 'succeeded'),
  ('V02 every visit loaded',
   (SELECT count(*) FROM src.encounters) = (SELECT count(*) FROM dw.fact_encounter)),
  ('V03 every patient ID mapped to a person',
   (SELECT count(*) FROM src.patients) = (SELECT count(*) FROM dw.map_patient_person)),
  ('V04 every bill line = kept line or dropped duplicate copy',
   (SELECT count(*) FROM src.billing)
     = (SELECT count(*) + sum(duplicate_copies) FROM dw.fact_billing)),
  ('V05 money: source = layer + duplicate copies, to the cent',
   (SELECT sum(charge_amount) FROM src.billing)
     = (SELECT sum(charge_amount) + sum(duplicate_copies * charge_amount) FROM dw.fact_billing)),
  ('V06 Q1 visits per specialty identical to source',
   NOT EXISTS (SELECT 1 FROM src_spec s FULL JOIN lay_spec l USING (specialty_id)
               WHERE s.n IS DISTINCT FROM l.n)),
  ('V07 Q3 summary adds back to the visit flags',
   (SELECT sum(index_stays) || '/' || sum(readmissions) || '/' || sum(index_stays_literal)
           || '/' || sum(readmissions_literal) FROM dw.agg_readmission_month)
     = (SELECT count(*) FILTER (WHERE is_readmit_index) || '/'
            || count(*) FILTER (WHERE is_readmit_index AND is_readmitted_30d) || '/'
            || count(*) FILTER (WHERE is_readmit_index_literal) || '/'
            || count(*) FILTER (WHERE is_readmit_index_literal AND is_readmitted_30d_literal)
        FROM dw.fact_encounter)),
  ('V08 Q4 summary adds back to the bill lines',
   (SELECT sum(billed) FROM dw.agg_revenue_month) = (SELECT sum(charge_amount) FROM dw.fact_billing)),
  ('V09 no double counting through the link tables',
   (SELECT fact_rev = once_rev FROM bridge)),
  ('V10 every pair has a lift, on one shared base',
   (SELECT count(*) FILTER (WHERE lift IS NULL) = 0 AND min(base_visits) = max(base_visits)
    FROM dw.agg_diagnosis_procedure_pair))
) AS v(check_name, passed);
SELECT check_name, CASE WHEN passed THEN 'PASS' ELSE 'FAIL' END AS result FROM reconcile_verdict ORDER BY 1;

\set ON_ERROR_STOP on
DO $$
DECLARE failed text;
BEGIN
    SELECT string_agg(check_name, '; ' ORDER BY check_name) INTO failed
    FROM reconcile_verdict WHERE passed IS NOT TRUE;
    IF failed IS NOT NULL THEN
        RAISE EXCEPTION 'RECONCILIATION FAILED: %', failed;
    END IF;
    RAISE NOTICE 'RECONCILIATION PASSED: all 10 checks (V01-V10)';
END $$;
