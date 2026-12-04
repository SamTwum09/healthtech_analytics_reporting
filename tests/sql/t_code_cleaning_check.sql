-- t_code_cleaning_check.sql: after h5_damage_test_copy.sql and a refresh, did the cleaning rule (F-04,
-- etl.clean_icd10) treat the two new spellings of I10 as designed? Read-only, on reporting_test.
--   "i10 " (case and spacing): must fold back into I10, leaving no trace in the reporting tables.
--   "I-10" (a different character): must NOT be guessed; it stays a separate code (I-1.0) so the
--          trust check flags it (a new code in use) and a person decides.
\set ON_ERROR_STOP on
\pset footer off
CREATE TEMP TABLE code_cleaning AS
SELECT count(*) FILTER (WHERE icd10_code <> upper(btrim(icd10_code))) AS codes_with_case_or_spacing_left,
       count(*) FILTER (WHERE icd10_code = 'I10')                       AS i10_codes,
       count(*) FILTER (WHERE icd10_code = 'I-1.0')                     AS hyphen_spelling_codes
FROM dw.dim_diagnosis d
WHERE EXISTS (SELECT 1 FROM dw.bridge_encounter_diagnosis b WHERE b.diagnosis_key = d.diagnosis_key);
SELECT * FROM code_cleaning;
SELECT 'CODES RESULT: ' || CASE WHEN codes_with_case_or_spacing_left = 0 AND i10_codes = 1 AND hyphen_spelling_codes = 1
                                THEN 'PASS' ELSE 'FAIL' END AS codes_result
FROM code_cleaning;
DROP TABLE code_cleaning;
