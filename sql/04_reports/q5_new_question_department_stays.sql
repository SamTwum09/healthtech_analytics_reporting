-- Q5 (a test, not one of the four): a NEW question with no summary, to measure what that costs.
-- Inpatient stays, people and average stay by hospital, department and month, with how the
-- department is known. Reads every visit, so its time grows with the data. Bad stay dates left out (F-05).
SELECT d.hospital_name,
       d.department_name,
       date_trunc('month', f.admission_date)::date AS month,
       f.department_basis,
       count(*)                                     AS inpatient_stays,
       count(DISTINCT f.person_key)                 AS people,
       round(avg(f.length_of_stay_days) FILTER (WHERE NOT f.is_open_stay
                                                  AND NOT f.is_discharge_before_admission), 2) AS avg_length_of_stay_days
FROM dw.fact_encounter f
JOIN dw.dim_department d ON d.department_key = f.department_key
WHERE f.visit_type = 'inpatient'
GROUP BY d.hospital_name, d.department_name, date_trunc('month', f.admission_date), f.department_basis
ORDER BY d.hospital_name, d.department_name, month, f.department_basis;
