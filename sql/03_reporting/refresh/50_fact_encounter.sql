-- refresh/50_fact_encounter.sql: the central fact, one row per visit (ADR-001), every finding as a flag.

SELECT max(admission_date) AS data_last_day FROM etl.stg_encounters \gset

-- ADR-004: departments each provider's visits recorded after the upgrade (2025-07-01).
CREATE TEMP TABLE t_provider_depts ON COMMIT DROP AS
SELECT provider_id, count(DISTINCT department_id) AS departments, min(department_id) AS only_department
FROM etl.stg_encounters WHERE department_id IS NOT NULL GROUP BY 1;

-- Visits with any diagnosis, procedure or bill (F-06).
CREATE TEMP TABLE t_active ON COMMIT DROP AS
SELECT encounter_id FROM etl.stg_diagnoses  UNION
SELECT encounter_id FROM etl.stg_procedures UNION
SELECT encounter_id FROM etl.stg_billing;
CREATE INDEX ON t_active (encounter_id);
ANALYZE t_active;

-- Step 1: every visit with its keys and flags (readmission flags come in step 2).
CREATE TEMP TABLE t_enc ON COMMIT DROP AS
SELECT e.encounter_id, e.patient_id, e.provider_id,
       coalesce(m.person_key, -1)       AS person_key,
       coalesce(dp.provider_key, -1)    AS provider_key,
       coalesce(sp.specialty_key, -1)   AS specialty_key,
       CASE WHEN e.department_id IS NOT NULL THEN coalesce(dd_rec.department_key, -1)
            WHEN dept.inferable          THEN coalesce(dd_inf.department_key, -1)
            ELSE -1 END                  AS department_key,
       CASE WHEN e.department_id IS NOT NULL AND dd_rec.department_key IS NOT NULL THEN 'recorded'
            WHEN dept.inferable AND dd_inf.department_key IS NOT NULL               THEN 'inferred'
            ELSE 'unknown' END           AS department_basis,
       CASE WHEN lower(btrim(e.visit_type)) IN ('outpatient', 'emergency', 'inpatient')
            THEN lower(btrim(e.visit_type)) ELSE 'unknown' END AS visit_type,
       e.admission_date, e.discharge_date,
       etl.date_key(e.admission_date) AS admission_date_key,
       etl.date_key(e.discharge_date) AS discharge_date_key,
       e.admission_source, e.discharge_disposition,
       CASE WHEN e.discharge_date >= e.admission_date THEN e.discharge_date - e.admission_date END AS length_of_stay_days,
       e.discharge_date IS NULL                                            AS is_open_stay,
       (e.discharge_date IS NULL AND lower(btrim(e.visit_type)) = 'inpatient'
            AND e.admission_date < DATE :'data_last_day' - 30)              AS is_never_closed,
       coalesce(e.discharge_date < e.admission_date, false)                AS is_discharge_before_admission,
       NOT EXISTS (SELECT 1 FROM t_active a WHERE a.encounter_id = e.encounter_id) AS is_empty_encounter,
       coalesce(pr.provider_id IS NOT NULL AND e.specialty_id IS DISTINCT FROM pr.specialty_id, false) AS is_specialty_mismatch,
       m.patient_id IS NULL                                                AS is_unknown_patient,
       pr.provider_id IS NULL                                              AS is_unknown_provider
FROM etl.stg_encounters e
LEFT JOIN dw.map_patient_person__new m ON m.patient_id = e.patient_id
LEFT JOIN etl.stg_providers pr         ON pr.provider_id = e.provider_id
LEFT JOIN dw.dim_provider dp           ON dp.provider_id = e.provider_id
                                      AND e.admission_date >= dp.valid_from AND e.admission_date < dp.valid_to
LEFT JOIN dw.dim_specialty sp          ON sp.specialty_id = e.specialty_id
LEFT JOIN dw.dim_department dd_rec     ON dd_rec.department_id = e.department_id
LEFT JOIN t_provider_depts pd          ON pd.provider_id = e.provider_id
LEFT JOIN dw.dim_department dd_inf     ON dd_inf.department_id = pd.only_department
-- ADR-004 inference rule, written once: no department on the visit, a known provider seen in exactly one
-- department, and a visit on or after the provider's hire date.
CROSS JOIN LATERAL (
    SELECT e.department_id IS NULL AND pd.departments = 1 AND pr.provider_id IS NOT NULL
           AND e.admission_date >= coalesce(pr.hired_at, DATE '1900-01-01') AS inferable
) dept;

SELECT etl.mark_step(:run_id, 'visits: keys and flags') AS s \gset
\echo '      [visits: keys and flags:' :s 's]'

-- Step 2a: readmission, AGREED definition.
-- Index stay: inpatient, valid dates, not died / transferred / planned, discharged 30+ days before the
-- data ends, known person. Readmitted: same PERSON back in a bed after the discharge day, within 30 days.
ALTER TABLE t_enc ADD COLUMN is_readmit_index boolean, ADD COLUMN is_readmit_index_literal boolean;
UPDATE t_enc SET
    is_readmit_index = (visit_type = 'inpatient' AND discharge_date IS NOT NULL
                        AND discharge_date >= admission_date
                        AND coalesce(discharge_disposition, '') NOT IN ('expired', 'transferred', 'planned_readmission')
                        AND discharge_date <= DATE :'data_last_day' - 30
                        AND person_key <> -1),
    is_readmit_index_literal = (discharge_date IS NOT NULL);
CREATE INDEX ON t_enc (person_key, admission_date);
CREATE INDEX ON t_enc (patient_id, admission_date);
ANALYZE t_enc;

CREATE TEMP TABLE t_readmitted ON COMMIT DROP AS
SELECT DISTINCT i.encounter_id
FROM t_enc i
JOIN t_enc n ON n.person_key = i.person_key AND n.encounter_id <> i.encounter_id
            AND n.visit_type = 'inpatient'
            AND n.admission_date >  i.discharge_date
            AND n.admission_date <= i.discharge_date + 30
WHERE i.is_readmit_index;

SELECT etl.mark_step(:run_id, 'readmission: default') AS s \gset
\echo '      [readmission: default:' :s 's]'

-- Step 2b: readmission, LITERAL definition (the brief as written; same as sql/01_baseline/q3).
-- Index: any visit with a discharge date. Readmitted: any other visit of the same patient ID within 30 days.
CREATE TEMP TABLE t_readmitted_literal ON COMMIT DROP AS
SELECT DISTINCT i.encounter_id
FROM t_enc i
JOIN t_enc n ON n.patient_id = i.patient_id AND n.encounter_id <> i.encounter_id
            AND n.admission_date >= i.discharge_date
            AND n.admission_date <= i.discharge_date + 30
WHERE i.is_readmit_index_literal;

SELECT etl.mark_step(:run_id, 'readmission: literal') AS s \gset
\echo '      [readmission: literal:' :s 's]'

INSERT INTO dw.fact_encounter__new
SELECT t.encounter_id, t.patient_id, t.provider_id, t.person_key, t.provider_key, t.specialty_key, t.department_key,
       t.department_basis, t.visit_type, t.admission_date, t.discharge_date, t.admission_date_key, t.discharge_date_key,
       t.admission_source, t.discharge_disposition, t.length_of_stay_days, t.is_open_stay, t.is_never_closed,
       t.is_discharge_before_admission, t.is_empty_encounter, t.is_specialty_mismatch, t.is_unknown_patient,
       t.is_unknown_provider,
       t.is_readmit_index,
       EXISTS (SELECT 1 FROM t_readmitted r WHERE r.encounter_id = t.encounter_id),
       t.is_readmit_index_literal,
       EXISTS (SELECT 1 FROM t_readmitted_literal r WHERE r.encounter_id = t.encounter_id)
FROM t_enc t;
SELECT etl.mark_step(:run_id, 'visits: insert') AS s \gset
\echo '      [visits: insert:' :s 's]'
\echo '   fact_encounter built (data ends' :data_last_day ')'
