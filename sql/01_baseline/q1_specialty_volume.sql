-- Q1 baseline (clinical schema as-is): how busy is each specialty, month by month?
-- Taken literally, no cleaning: the visit's own specialty_id, visit_type as typed, month of admission.
-- LEFT JOIN so visits with a missing specialty still show (blank name) instead of disappearing.
SELECT date_trunc('month', e.admission_date)::date AS month,
       s.specialty_name,
       e.visit_type,
       count(*)                      AS encounters,
       count(DISTINCT e.patient_id)  AS distinct_patients
FROM clinical.encounters e
LEFT JOIN clinical.specialties s ON s.specialty_id = e.specialty_id
GROUP BY 1, 2, 3
ORDER BY 1, 2, 3;
