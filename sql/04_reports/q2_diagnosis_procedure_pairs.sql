-- Q2 (reporting layer): what conditions and treatments go together? Reads the pair summary.
-- Codes cleaned (F-04), repeats removed (F-09). Together = on the same visit.
-- lift: times more often than chance. A high count with lift near 1.0 just means both codes are common.
SELECT dx.icd10_code, dx.icd10_description, px.cpt_code, px.cpt_description,
       a.encounters AS visits_with_both, a.lift, a.expected_visits, a.z_score
FROM dw.agg_diagnosis_procedure_pair a
JOIN dw.dim_diagnosis dx ON dx.diagnosis_key = a.diagnosis_key
JOIN dw.dim_procedure px ON px.procedure_key = a.procedure_key
ORDER BY a.encounters DESC, dx.icd10_code, px.cpt_code;
