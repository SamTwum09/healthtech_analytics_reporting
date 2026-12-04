-- Q4 baseline (clinical schema as-is): where does the money come from?
-- Sum of charges (paid alongside) by the visit's specialty and billing month.
-- INNER JOIN, as an analyst would write it: bills for missing visits drop out silently (finding F-03).
SELECT date_trunc('month', b.billed_at)::date AS month,
       s.specialty_name,
       count(*)              AS bill_lines,
       sum(b.charge_amount)  AS charged,
       sum(b.paid_amount)    AS paid
FROM clinical.billing b
JOIN clinical.encounters e        ON e.encounter_id = b.encounter_id
LEFT JOIN clinical.specialties s  ON s.specialty_id = e.specialty_id
GROUP BY 1, 2
ORDER BY 1, 2;
