-- Q3 baseline (clinical schema as-is): which specialties keep readmitting patients?
-- The brief taken literally: any visit with a discharge date is an index; readmitted if ANY other visit
-- of the same patient ID starts within 30 days. Its holes are finding F-01; this query keeps them.
WITH index_discharges AS (
    SELECT e.encounter_id, e.patient_id, e.specialty_id, e.discharge_date
    FROM clinical.encounters e
    WHERE e.discharge_date IS NOT NULL
),
readmitted AS (
    SELECT i.encounter_id
    FROM index_discharges i
    WHERE EXISTS (
        SELECT 1
        FROM clinical.encounters n
        WHERE n.patient_id     = i.patient_id
          AND n.encounter_id  <> i.encounter_id
          AND n.admission_date >= i.discharge_date
          AND n.admission_date <= i.discharge_date + 30
    )
)
SELECT s.specialty_name,
       count(*)                                       AS index_discharges,
       count(r.encounter_id)                          AS readmissions,
       round(100.0 * count(r.encounter_id) / count(*), 2) AS readmission_rate_pct
FROM index_discharges i
LEFT JOIN readmitted r         ON r.encounter_id = i.encounter_id
LEFT JOIN clinical.specialties s ON s.specialty_id = i.specialty_id
GROUP BY s.specialty_name
ORDER BY readmission_rate_pct DESC;
