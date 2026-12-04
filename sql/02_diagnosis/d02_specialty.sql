-- d02_specialty.sql: can the specialty stored on a visit be trusted? (F-07). Read-only, 1x.
-- Compares the visit's copy of the specialty with the specialty of the provider who saw the patient.
\pset footer off
\echo '== d02 Encounter specialty vs provider specialty'
SELECT count(*)                                                        AS encounters,
       count(*) FILTER (WHERE pr.provider_id IS NULL)                  AS provider_not_found,
       count(*) FILTER (WHERE e.specialty_id = pr.specialty_id)        AS agree,
       count(*) FILTER (WHERE e.specialty_id <> pr.specialty_id)       AS disagree,
       round(100.0 * count(*) FILTER (WHERE e.specialty_id <> pr.specialty_id) / count(*), 2) AS pct_disagree
FROM clinical.encounters e
LEFT JOIN clinical.providers pr ON pr.provider_id = e.provider_id;

\echo '== d02b Where they disagree: encounter specialty vs provider specialty (top 15)'
SELECT se.specialty_name AS on_encounter, sp.specialty_name AS on_provider, count(*) AS encounters
FROM clinical.encounters e
JOIN clinical.providers pr  ON pr.provider_id = e.provider_id
JOIN clinical.specialties se ON se.specialty_id = e.specialty_id
JOIN clinical.specialties sp ON sp.specialty_id = pr.specialty_id
WHERE e.specialty_id <> pr.specialty_id
GROUP BY 1, 2 ORDER BY 3 DESC LIMIT 15;

\echo '== d02c Disagreement over time (by admission month): steady or sudden?'
SELECT date_trunc('month', e.admission_date)::date AS month,
       count(*) AS encounters,
       count(*) FILTER (WHERE e.specialty_id <> pr.specialty_id) AS disagree
FROM clinical.encounters e
JOIN clinical.providers pr ON pr.provider_id = e.provider_id
GROUP BY 1 ORDER BY 1;

\echo '== d02d After the upgrade: does the encounter department name match the encounter specialty name?'
SELECT count(*) AS encounters_with_department,
       count(*) FILTER (WHERE d.department_name = s.specialty_name)  AS dept_matches_encounter_specialty,
       count(*) FILTER (WHERE d.department_name <> s.specialty_name) AS dept_differs
FROM clinical.encounters e
JOIN clinical.departments d ON d.department_id = e.department_id
JOIN clinical.specialties s ON s.specialty_id = e.specialty_id;

\echo '== d02e Providers: does their current department name match their specialty?'
SELECT count(*) AS providers,
       count(*) FILTER (WHERE d.department_name = s.specialty_name)  AS dept_matches_specialty,
       count(*) FILTER (WHERE d.department_name <> s.specialty_name) AS dept_differs
FROM clinical.providers p
JOIN clinical.departments d ON d.department_id = p.department_id
JOIN clinical.specialties s ON s.specialty_id = p.specialty_id;
