-- Q2 baseline (clinical schema as-is): what conditions and treatments go together?
-- A pair = a diagnosis code and a procedure code on the same visit, counted once per visit.
-- Codes as typed, so a code written two ways counts as two. Every pair, no LIMIT.
SELECT d.icd10_code,
       p.cpt_code,
       count(DISTINCT d.encounter_id) AS encounters_with_pair
FROM clinical.diagnoses  d
JOIN clinical.procedures p ON p.encounter_id = d.encounter_id
GROUP BY d.icd10_code, p.cpt_code
ORDER BY encounters_with_pair DESC, d.icd10_code, p.cpt_code;
