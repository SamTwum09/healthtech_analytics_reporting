-- d09_effects.sql: how much does each problem change the answer leadership would see? Read-only, 1x.
-- Each block shows the naive answer (as the baseline gives it) next to the answer with one problem fixed.
\pset footer off

\echo '== d09-Q1 Distinct patients over the two years: patient IDs vs suspected people'
WITH person AS (
    SELECT patient_id,
           min(patient_id) OVER (PARTITION BY lower(btrim(first_name)), lower(btrim(last_name)), date_of_birth) AS person_id
    FROM clinical.patients
)
SELECT count(DISTINCT e.patient_id)                            AS distinct_patient_ids,
       count(DISTINCT coalesce(p.person_id, e.patient_id))     AS distinct_people_if_duplicates_merged,
       count(DISTINCT e.patient_id) - count(DISTINCT coalesce(p.person_id, e.patient_id)) AS overcount
FROM clinical.encounters e LEFT JOIN person p ON p.patient_id = e.patient_id;

\echo '== d09-Q1b Encounters per specialty: encounter copy vs provider specialty (largest differences)'
WITH by_enc AS (SELECT specialty_id, count(*) n FROM clinical.encounters GROUP BY 1),
     by_prov AS (SELECT pr.specialty_id, count(*) n FROM clinical.encounters e
                 JOIN clinical.providers pr ON pr.provider_id = e.provider_id GROUP BY 1)
SELECT s.specialty_name, be.n AS using_encounter_copy, bp.n AS using_provider_specialty, be.n - bp.n AS difference
FROM clinical.specialties s
JOIN by_enc be ON be.specialty_id = s.specialty_id
JOIN by_prov bp ON bp.specialty_id = s.specialty_id
ORDER BY abs(be.n - bp.n) DESC;

\echo '== d09-Q2 Diagnosis-procedure pairs: codes as typed vs codes with the dot restored'
WITH raw AS (
    SELECT d.icd10_code AS dx, p.cpt_code AS px, count(DISTINCT d.encounter_id) AS n
    FROM clinical.diagnoses d JOIN clinical.procedures p ON p.encounter_id = d.encounter_id GROUP BY 1, 2
), norm AS (
    SELECT replace(d.icd10_code, '.', '') AS dx, p.cpt_code AS px, count(DISTINCT d.encounter_id) AS n
    FROM clinical.diagnoses d JOIN clinical.procedures p ON p.encounter_id = d.encounter_id GROUP BY 1, 2
)
SELECT (SELECT count(*) FROM raw)  AS pairs_as_typed,
       (SELECT count(*) FROM norm) AS pairs_normalised,
       (SELECT max(n) FROM raw)    AS top_pair_count_as_typed,
       (SELECT max(n) FROM norm)   AS top_pair_count_normalised;

\echo '== d09-Q2b Top 10 pairs after normalising, with the count an as-typed report would show'
WITH norm AS (
    SELECT replace(d.icd10_code, '.', '') AS dx, p.cpt_code AS px, count(DISTINCT d.encounter_id) AS n
    FROM clinical.diagnoses d JOIN clinical.procedures p ON p.encounter_id = d.encounter_id GROUP BY 1, 2
), dotted AS (
    SELECT replace(d.icd10_code, '.', '') AS dx, p.cpt_code AS px, count(DISTINCT d.encounter_id) AS n
    FROM clinical.diagnoses d JOIN clinical.procedures p ON p.encounter_id = d.encounter_id
    WHERE d.icd10_code LIKE '%.%' GROUP BY 1, 2
)
SELECT n.dx AS diagnosis, n.px AS procedure, n.n AS encounters_normalised, coalesce(d.n, 0) AS encounters_dotted_only,
       n.n - coalesce(d.n, 0) AS missed_by_as_typed
FROM norm n LEFT JOIN dotted d ON d.dx = n.dx AND d.px = n.px
ORDER BY n.n DESC LIMIT 10;

\echo '== d09-Q3 Readmission rate: the brief definition, then one hole closed at a time (network-wide)'
-- Each step keeps the previous ones. "Next" = any other visit of the same patient within 30 days.
WITH idx AS (
    SELECT e.* FROM clinical.encounters e WHERE e.discharge_date IS NOT NULL
), last_day AS (SELECT max(admission_date) AS d FROM clinical.encounters),
flags AS (
    SELECT i.encounter_id, i.visit_type, i.discharge_disposition, i.discharge_date, i.admission_date,
           bool_or(n.encounter_id IS NOT NULL)                                                  AS any_next,
           bool_or(n.visit_type IN ('inpatient', 'emergency'))                                  AS next_acute,
           bool_or(n.visit_type IN ('inpatient', 'emergency') AND n.admission_date > i.discharge_date) AS next_acute_not_same_day,
           bool_or(n.visit_type = 'inpatient' AND n.admission_date > i.discharge_date)          AS next_inpatient
    FROM idx i
    LEFT JOIN clinical.encounters n
           ON n.patient_id = i.patient_id AND n.encounter_id <> i.encounter_id
          AND n.admission_date >= i.discharge_date AND n.admission_date <= i.discharge_date + 30
    GROUP BY 1, 2, 3, 4, 5
)
SELECT step, index_discharges, readmissions, round(100.0 * readmissions / index_discharges, 2) AS rate_pct
FROM (
  SELECT '1 brief as written: any discharge, any next encounter' AS step,
         count(*) AS index_discharges, count(*) FILTER (WHERE any_next) AS readmissions FROM flags
  UNION ALL
  SELECT '2 index = inpatient stays only',
         count(*) FILTER (WHERE visit_type = 'inpatient'),
         count(*) FILTER (WHERE visit_type = 'inpatient' AND any_next) FROM flags
  UNION ALL
  SELECT '3 + next encounter must be inpatient or emergency',
         count(*) FILTER (WHERE visit_type = 'inpatient'),
         count(*) FILTER (WHERE visit_type = 'inpatient' AND next_acute) FROM flags
  UNION ALL
  SELECT '4 + exclude index stays that ended in death or transfer',
         count(*) FILTER (WHERE visit_type = 'inpatient' AND discharge_disposition NOT IN ('expired', 'transferred')),
         count(*) FILTER (WHERE visit_type = 'inpatient' AND discharge_disposition NOT IN ('expired', 'transferred')
                            AND next_acute) FROM flags
  UNION ALL
  SELECT '5 + next must start after the discharge day (not a same-day transfer)',
         count(*) FILTER (WHERE visit_type = 'inpatient' AND discharge_disposition NOT IN ('expired', 'transferred')),
         count(*) FILTER (WHERE visit_type = 'inpatient' AND discharge_disposition NOT IN ('expired', 'transferred')
                            AND next_acute_not_same_day) FROM flags
  UNION ALL
  SELECT '6 + readmission must be an inpatient stay (emergency visits no longer count)',
         count(*) FILTER (WHERE visit_type = 'inpatient' AND discharge_disposition NOT IN ('expired', 'transferred')),
         count(*) FILTER (WHERE visit_type = 'inpatient' AND discharge_disposition NOT IN ('expired', 'transferred')
                            AND next_inpatient) FROM flags
  UNION ALL
  SELECT '7 + exclude index stays discharged as planned_readmission',
         count(*) FILTER (WHERE visit_type = 'inpatient'
                            AND discharge_disposition NOT IN ('expired', 'transferred', 'planned_readmission')),
         count(*) FILTER (WHERE visit_type = 'inpatient'
                            AND discharge_disposition NOT IN ('expired', 'transferred', 'planned_readmission')
                            AND next_inpatient) FROM flags
  UNION ALL
  SELECT '8 + drop discharges in the last 30 days of data (not yet observable)',
         count(*) FILTER (WHERE visit_type = 'inpatient' AND discharge_disposition NOT IN ('expired', 'transferred', 'planned_readmission')
                            AND discharge_date <= (SELECT d FROM last_day) - 30),
         count(*) FILTER (WHERE visit_type = 'inpatient' AND discharge_disposition NOT IN ('expired', 'transferred', 'planned_readmission')
                            AND discharge_date <= (SELECT d FROM last_day) - 30 AND next_inpatient) FROM flags
) x ORDER BY step;

\echo '== d09-Q3b Note: which encounter carries planned_readmission? (the index, or the return visit?)'
SELECT visit_type, count(*) AS encounters_marked_planned_readmission
FROM clinical.encounters WHERE discharge_disposition = 'planned_readmission' GROUP BY 1 ORDER BY 1;

\echo '== d09-Q4 Revenue (sum of charges): naive total vs the problems inside it'
SELECT (SELECT sum(charge_amount) FROM clinical.billing)                                    AS all_bills,
       (SELECT sum(b.charge_amount) FROM clinical.billing b
          JOIN clinical.encounters e ON e.encounter_id = b.encounter_id)                    AS naive_q4_total_inner_join,
       (SELECT sum(b.charge_amount) FROM clinical.billing b
          LEFT JOIN clinical.encounters e ON e.encounter_id = b.encounter_id
         WHERE e.encounter_id IS NULL)                                                       AS dropped_orphan_bills,
       (SELECT sum((n - 1) * charge_amount) FROM (SELECT encounter_id, charge_amount, billed_at, payer_type, count(*) n
          FROM clinical.billing GROUP BY 1, 2, 3, 4 HAVING count(*) > 1) d)                AS counted_twice_duplicates,
       (SELECT sum(charge_amount) FROM clinical.billing WHERE charge_amount < 0)             AS negative_charges,
       (SELECT sum(charge_amount) FROM clinical.billing WHERE payment_status = 'written_off') AS written_off_charges;
