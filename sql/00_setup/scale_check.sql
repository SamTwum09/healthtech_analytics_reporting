-- scale_check.sql: prove scale_up.py kept the data's proportions. Read-only.
-- Run after loading each scale: counts must be exactly factor x the 1x counts, every rate the same.

\pset footer off
SET search_path TO clinical;

\echo '== Row counts'
SELECT 'patients' AS t, count(*) FROM patients UNION ALL
SELECT 'encounters', count(*) FROM encounters UNION ALL
SELECT 'diagnoses',  count(*) FROM diagnoses  UNION ALL
SELECT 'procedures', count(*) FROM procedures UNION ALL
SELECT 'billing',    count(*) FROM billing    UNION ALL
SELECT 'providers',  count(*) FROM providers;

\echo '== Encounters: share of empty values and unmatched references (%)'
SELECT round(100.0 * count(*) FILTER (WHERE e.department_id IS NULL)  / count(*), 4) AS pct_no_department,
       round(100.0 * count(*) FILTER (WHERE e.discharge_date IS NULL) / count(*), 4) AS pct_no_discharge,
       round(100.0 * count(*) FILTER (WHERE p.patient_id IS NULL)     / count(*), 4) AS pct_patient_not_found,
       round(100.0 * count(*) FILTER (WHERE pr.provider_id IS NULL)   / count(*), 4) AS pct_provider_not_found
FROM encounters e
LEFT JOIN patients  p  ON p.patient_id   = e.patient_id
LEFT JOIN providers pr ON pr.provider_id = e.provider_id;

\echo '== Child tables: share whose encounter is not found (%)'
SELECT 'diagnoses' AS t, round(100.0 * count(*) FILTER (WHERE e.encounter_id IS NULL) / count(*), 4) AS pct_encounter_not_found
  FROM diagnoses d  LEFT JOIN encounters e USING (encounter_id) UNION ALL
SELECT 'procedures', round(100.0 * count(*) FILTER (WHERE e.encounter_id IS NULL) / count(*), 4)
  FROM procedures x LEFT JOIN encounters e USING (encounter_id) UNION ALL
SELECT 'billing',    round(100.0 * count(*) FILTER (WHERE e.encounter_id IS NULL) / count(*), 4)
  FROM billing b    LEFT JOIN encounters e USING (encounter_id);

\echo '== Text values: distinct spellings (must not change with scale)'
SELECT (SELECT count(DISTINCT visit_type) FROM encounters) AS visit_type_values,
       (SELECT count(DISTINCT icd10_code) FROM diagnoses)  AS icd10_values,
       (SELECT count(DISTINCT sex)        FROM patients)   AS sex_values;

\echo '== Patients sharing first name + last name + birth date (% of patients)'
SELECT round(100.0 * sum(n) FILTER (WHERE n > 1) / sum(n), 4) AS pct_in_shared_groups
FROM (SELECT count(*) AS n FROM patients GROUP BY first_name, last_name, date_of_birth) g;

\echo '== Money per billing row (must not change with scale)'
SELECT round(avg(charge_amount), 4) AS avg_charge, round(avg(paid_amount), 4) AS avg_paid FROM billing;
