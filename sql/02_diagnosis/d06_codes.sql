-- d06_codes.sql: are diagnosis and procedure codes consistent? (F-04, F-09). Read-only, 1x.
\pset footer off
\echo '== d06 ICD-10 codes: dotted vs undotted, and the same code written two ways'
SELECT icd10_code, replace(icd10_code, '.', '') AS normalised, count(*) AS diagnoses,
       count(DISTINCT icd10_description) AS descriptions
FROM clinical.diagnoses
WHERE replace(icd10_code, '.', '') IN (
    SELECT replace(icd10_code, '.', '') FROM clinical.diagnoses
    GROUP BY 1 HAVING count(DISTINCT icd10_code) > 1)
GROUP BY 1, 2 ORDER BY 2, 1;

\echo '== d06b How much of the diagnoses table uses a non-standard spelling of a code that also exists in standard form'
WITH variants AS (
    SELECT replace(icd10_code, '.', '') AS normalised FROM clinical.diagnoses
    GROUP BY 1 HAVING count(DISTINCT icd10_code) > 1
)
SELECT count(*) FILTER (WHERE d.icd10_code NOT LIKE '%.%') AS undotted_rows_in_split_codes,
       count(*) AS rows_in_split_codes,
       (SELECT count(*) FROM clinical.diagnoses) AS all_diagnoses
FROM clinical.diagnoses d JOIN variants v ON v.normalised = replace(d.icd10_code, '.', '');

\echo '== d06c Other code oddities'
SELECT count(*) FILTER (WHERE icd10_code IS NULL OR btrim(icd10_code) = '') AS icd_empty,
       count(*) FILTER (WHERE icd10_code <> btrim(icd10_code))              AS icd_spaces,
       count(*) FILTER (WHERE icd10_code <> upper(icd10_code))              AS icd_lowercase,
       count(DISTINCT icd10_code)                                           AS icd_distinct
FROM clinical.diagnoses;
SELECT count(*) FILTER (WHERE cpt_code IS NULL OR btrim(cpt_code) = '') AS cpt_empty,
       count(DISTINCT cpt_code) AS cpt_distinct,
       count(*) FILTER (WHERE cpt_code !~ '^[0-9]{5}$') AS cpt_not_5_digits
FROM clinical.procedures;

\echo '== d06d Same diagnosis code twice on one encounter (would double a Q2 pair if not counted once)'
SELECT count(*) AS repeated_pairs, sum(n - 1) AS extra_rows
FROM (SELECT encounter_id, replace(icd10_code, '.', ''), count(*) n FROM clinical.diagnoses GROUP BY 1, 2 HAVING count(*) > 1) x;

\echo '== d06e Primary diagnosis: how many per encounter?'
SELECT primaries, count(*) AS encounters
FROM (SELECT e.encounter_id, count(d.diagnosis_id) FILTER (WHERE d.is_primary) AS primaries
      FROM clinical.encounters e LEFT JOIN clinical.diagnoses d ON d.encounter_id = e.encounter_id
      GROUP BY e.encounter_id) x
GROUP BY 1 ORDER BY 1;

\echo '== d06f Encounters with no diagnosis / no procedure'
SELECT count(*) FILTER (WHERE d.encounter_id IS NULL) AS no_diagnosis,
       count(*) FILTER (WHERE p.encounter_id IS NULL) AS no_procedure,
       count(*) AS encounters
FROM clinical.encounters e
LEFT JOIN (SELECT DISTINCT encounter_id FROM clinical.diagnoses)  d ON d.encounter_id = e.encounter_id
LEFT JOIN (SELECT DISTINCT encounter_id FROM clinical.procedures) p ON p.encounter_id = e.encounter_id;

\echo '== d06g Procedure done by a different provider from the encounter provider'
SELECT count(*) AS procedures,
       count(*) FILTER (WHERE p.provider_id = e.provider_id)  AS same_provider,
       count(*) FILTER (WHERE p.provider_id <> e.provider_id) AS different_provider
FROM clinical.procedures p JOIN clinical.encounters e ON e.encounter_id = p.encounter_id;
