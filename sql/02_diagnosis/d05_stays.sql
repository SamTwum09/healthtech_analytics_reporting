-- d05_stays.sql: open or impossible stays, and what the readmission definition rests on (F-01, F-05).
-- Read-only, 1x.
\pset footer off
\echo '== d05 Stay dates by visit type'
SELECT visit_type,
       count(*) AS encounters,
       count(*) FILTER (WHERE admission_date IS NULL)                 AS no_admission_date,
       count(*) FILTER (WHERE discharge_date IS NULL)                 AS no_discharge_date,
       count(*) FILTER (WHERE discharge_date < admission_date)        AS discharge_before_admission,
       count(*) FILTER (WHERE discharge_date = admission_date)        AS same_day,
       round(avg(discharge_date - admission_date) FILTER (WHERE discharge_date >= admission_date), 2) AS avg_days,
       max(discharge_date - admission_date)                           AS max_days
FROM clinical.encounters GROUP BY visit_type ORDER BY visit_type;

\echo '== d05b Open encounters: how old are they? (recent = still in hospital; old = never closed)'
SELECT visit_type,
       count(*) AS open_encounters,
       count(*) FILTER (WHERE admission_date >= (SELECT max(admission_date) FROM clinical.encounters) - 30)
           AS admitted_last_30_days_of_data,
       min(admission_date) AS oldest, max(admission_date) AS newest
FROM clinical.encounters WHERE discharge_date IS NULL GROUP BY 1 ORDER BY 1;

\echo '== d05c discharge_disposition and admission_source values'
SELECT 'discharge_disposition' AS column_name, coalesce(discharge_disposition, '(empty)') AS value, count(*) AS encounters
FROM clinical.encounters GROUP BY 1, 2
UNION ALL
SELECT 'admission_source', coalesce(admission_source, '(empty)'), count(*)
FROM clinical.encounters GROUP BY 1, 2
ORDER BY 1, 3 DESC;

\echo '== d05d Overlaps: a patient admitted again before the previous stay ended'
WITH ordered AS (
    SELECT patient_id, encounter_id, admission_date, discharge_date,
           lag(discharge_date) OVER (PARTITION BY patient_id ORDER BY admission_date, encounter_id) AS prev_discharge
    FROM clinical.encounters
)
SELECT count(*) FILTER (WHERE admission_date < prev_discharge)  AS starts_before_previous_discharge,
       count(*) FILTER (WHERE admission_date = prev_discharge)  AS starts_on_previous_discharge_day
FROM ordered;

\echo '== d05e The brief definition, piece by piece: what kind of encounter follows a discharge within 30 days?'
-- A join, not a subquery per row: that would scan the whole table once per visit.
WITH idx AS (
    SELECT e.encounter_id, e.patient_id, e.visit_type, e.discharge_date
    FROM clinical.encounters e WHERE e.discharge_date IS NOT NULL
),
first_next AS (
    SELECT DISTINCT ON (i.encounter_id) i.encounter_id, n.visit_type AS next_type
    FROM idx i
    JOIN clinical.encounters n
      ON n.patient_id = i.patient_id
     AND n.encounter_id <> i.encounter_id
     AND n.admission_date >= i.discharge_date
     AND n.admission_date <= i.discharge_date + 30
    ORDER BY i.encounter_id, n.admission_date, n.encounter_id
)
SELECT i.visit_type AS index_type, coalesce(f.next_type, '(none within 30 days)') AS next_encounter_type,
       count(*) AS index_discharges
FROM idx i LEFT JOIN first_next f ON f.encounter_id = i.encounter_id
GROUP BY 1, 2 ORDER BY 1, 2;

\echo '== d05f Data window: discharges in the last 30 days cannot yet show a readmission'
SELECT min(admission_date) AS first_admission, max(admission_date) AS last_admission,
       max(discharge_date) AS last_discharge,
       count(*) FILTER (WHERE discharge_date > (SELECT max(admission_date) FROM clinical.encounters) - 30) AS discharges_in_last_30_days
FROM clinical.encounters;
