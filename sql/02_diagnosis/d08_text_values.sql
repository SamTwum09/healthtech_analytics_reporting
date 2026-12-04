-- d08_text_values.sql: every value of every free-text column: spellings that split a group? Read-only, 1x.
\pset footer off
\echo '== d08 visit_type'
SELECT coalesce(visit_type, '(empty)') AS value, count(*) FROM clinical.encounters GROUP BY 1 ORDER BY 2 DESC;
\echo '== d08b hospitals as written on departments'
SELECT hospital_id, hospital_name, count(*) AS departments FROM clinical.departments GROUP BY 1, 2 ORDER BY 1, 2;
\echo '== d08c specialty and department names: spaces or case variants?'
SELECT 'specialties' AS tbl, count(*) AS names,
       count(DISTINCT lower(btrim(specialty_name))) AS distinct_normalised FROM clinical.specialties
UNION ALL
SELECT 'departments', count(DISTINCT department_name), count(DISTINCT lower(btrim(department_name))) FROM clinical.departments;
