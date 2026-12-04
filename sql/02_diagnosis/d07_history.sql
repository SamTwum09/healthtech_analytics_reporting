-- d07_history.sql: what does the data remember about where providers worked? (F-10). Read-only, 1x.
-- encounters.department_id only exists after a system upgrade; when present it records where a visit happened.
\pset footer off
\echo '== d07 When does encounters.department_id start being filled? (by admission month)'
SELECT date_trunc('month', admission_date)::date AS month,
       count(*) AS encounters,
       count(department_id) AS with_department,
       round(100.0 * count(department_id) / count(*), 1) AS pct_filled
FROM clinical.encounters GROUP BY 1 ORDER BY 1;

\echo '== d07b First and last day with / without a department'
SELECT min(admission_date) FILTER (WHERE department_id IS NOT NULL) AS first_with_department,
       max(admission_date) FILTER (WHERE department_id IS NULL)     AS last_without_department
FROM clinical.encounters;

\echo '== d07c After the upgrade: does the encounter department equal the provider''s CURRENT department?'
SELECT count(*) AS encounters_with_department,
       count(*) FILTER (WHERE e.department_id = pr.department_id)  AS same_as_current,
       count(*) FILTER (WHERE e.department_id <> pr.department_id) AS different_from_current
FROM clinical.encounters e JOIN clinical.providers pr ON pr.provider_id = e.provider_id
WHERE e.department_id IS NOT NULL;

\echo '== d07d Providers seen in more than one department after the upgrade (= a recorded move)'
-- Providers on the provider list only (visits also carry unknown provider IDs, F-08).
SELECT departments_seen, count(*) AS providers
FROM (SELECT e.provider_id, count(DISTINCT e.department_id) AS departments_seen
      FROM clinical.encounters e JOIN clinical.providers pr ON pr.provider_id = e.provider_id
      WHERE e.department_id IS NOT NULL GROUP BY 1) x
GROUP BY 1 ORDER BY 1;
SELECT count(*) AS providers_total,
       count(*) FILTER (WHERE NOT EXISTS (SELECT 1 FROM clinical.encounters e
                                          WHERE e.provider_id = pr.provider_id AND e.department_id IS NOT NULL))
           AS no_encounter_after_upgrade
FROM clinical.providers pr;

\echo '== d07e Example providers with more than one department: when did each department appear?'
SELECT e.provider_id, e.department_id, d.department_name, d.hospital_name,
       min(e.admission_date) AS first_seen, max(e.admission_date) AS last_seen, count(*) AS encounters,
       pr.department_id AS current_department
FROM clinical.encounters e
JOIN clinical.departments d ON d.department_id = e.department_id
JOIN clinical.providers pr  ON pr.provider_id = e.provider_id
WHERE e.provider_id IN (SELECT provider_id FROM clinical.encounters WHERE department_id IS NOT NULL
                        GROUP BY 1 HAVING count(DISTINCT department_id) > 1 ORDER BY 1 LIMIT 5)
GROUP BY e.provider_id, e.department_id, d.department_name, d.hospital_name, pr.department_id
ORDER BY e.provider_id, first_seen;

\echo '== d07h Two departments: a MOVE (one period ends before the next starts) or WORKING IN BOTH at once (periods overlap)?'
WITH spans AS (
    SELECT e.provider_id, e.department_id, min(e.admission_date) AS first_seen, max(e.admission_date) AS last_seen
    FROM clinical.encounters e JOIN clinical.providers pr ON pr.provider_id = e.provider_id
    WHERE e.department_id IS NOT NULL GROUP BY 1, 2
), multi AS (
    SELECT provider_id FROM spans GROUP BY 1 HAVING count(*) > 1
), pairs AS (
    SELECT a.provider_id, a.department_id AS dept_a, b.department_id AS dept_b,
           (a.first_seen <= b.last_seen AND b.first_seen <= a.last_seen) AS overlap,
           greatest(0, (least(a.last_seen, b.last_seen) - greatest(a.first_seen, b.first_seen))) AS overlap_days
    FROM spans a JOIN spans b ON a.provider_id = b.provider_id AND a.department_id < b.department_id
    WHERE a.provider_id IN (SELECT provider_id FROM multi)
)
SELECT CASE WHEN NOT overlap THEN 'sequential (clean move)'
            WHEN overlap_days <= 31 THEN 'overlap up to 31 days (handover?)'
            ELSE 'overlap over 31 days (working in both)' END AS pattern,
       count(*) AS provider_department_pairs
FROM pairs GROUP BY 1 ORDER BY 1;

\echo '== d07i Same hospital or different hospital, same specialty name or different?'
WITH spans AS (
    SELECT DISTINCT e.provider_id, e.department_id
    FROM clinical.encounters e JOIN clinical.providers pr ON pr.provider_id = e.provider_id
    WHERE e.department_id IS NOT NULL
), pairs AS (
    SELECT a.provider_id, da.hospital_id = db.hospital_id AS same_hospital, da.department_name = db.department_name AS same_unit_name
    FROM spans a JOIN spans b ON a.provider_id = b.provider_id AND a.department_id < b.department_id
    JOIN clinical.departments da ON da.department_id = a.department_id
    JOIN clinical.departments db ON db.department_id = b.department_id
)
SELECT same_hospital, same_unit_name, count(*) AS pairs FROM pairs GROUP BY 1, 2 ORDER BY 1, 2;

\echo '== d07f Providers: hired after their own encounters? inactive but still seeing patients?'
SELECT count(*) FILTER (WHERE e.admission_date < pr.hired_at) AS encounters_before_hire,
       count(DISTINCT e.provider_id) FILTER (WHERE e.admission_date < pr.hired_at) AS providers_involved,
       count(DISTINCT pr.provider_id) FILTER (WHERE NOT pr.active) AS inactive_providers_with_encounters
FROM clinical.encounters e JOIN clinical.providers pr ON pr.provider_id = e.provider_id;

\echo '== d07g Duplicate providers? same NPI on more than one provider_id'
SELECT count(*) AS npi_shared_groups, coalesce(sum(n), 0) AS provider_ids_involved
FROM (SELECT npi, count(*) n FROM clinical.providers WHERE npi IS NOT NULL GROUP BY npi HAVING count(*) > 1) x;
