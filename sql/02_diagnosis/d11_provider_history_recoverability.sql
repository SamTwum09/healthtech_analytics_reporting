-- d11_provider_history_recoverability.sql: how much provider department history can be recovered? (ADR-004)
-- Read-only, 1x. Departments are recorded from 2025-07-01. Rule tested: for an earlier visit, use the
-- department the provider worked in afterwards, ONLY if there was exactly one and the visit is after hire.
\pset footer off

\echo '== d11a Encounters by period: is the department recorded on the visit?'
SELECT CASE WHEN admission_date < DATE '2025-07-01' THEN '1 before 2025-07-01' ELSE '2 from 2025-07-01' END AS period,
       count(*) AS encounters,
       count(department_id) AS department_recorded,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS pct_of_all
FROM clinical.encounters
GROUP BY 1 ORDER BY 1;

\echo '== d11b Providers by what the data remembers about their department'
WITH post AS (
    SELECT provider_id, count(DISTINCT department_id) AS depts, min(department_id) AS only_dept
    FROM clinical.encounters
    WHERE department_id IS NOT NULL
    GROUP BY 1
), anyenc AS (
    SELECT DISTINCT provider_id FROM clinical.encounters
)
SELECT CASE
         WHEN a.provider_id IS NULL                 THEN '1 no encounters at all'
         WHEN p.provider_id IS NULL                 THEN '2 encounters only before the upgrade'
         WHEN p.depts = 1 AND p.only_dept = pr.department_id  THEN '3 one department after upgrade = current'
         WHEN p.depts = 1                           THEN '4 one department after upgrade <> current'
         ELSE '5 two or more departments after upgrade'
       END AS provider_group,
       count(*) AS providers
FROM clinical.providers pr
LEFT JOIN post p   ON p.provider_id = pr.provider_id
LEFT JOIN anyenc a ON a.provider_id = pr.provider_id
GROUP BY 1 ORDER BY 1;

\echo '== d11c Visits before 2025-07-01 under option C: recorded / inferred / unknown, and why'
WITH post AS (
    SELECT provider_id, count(DISTINCT department_id) AS depts, min(department_id) AS only_dept
    FROM clinical.encounters
    WHERE department_id IS NOT NULL
    GROUP BY 1
)
SELECT CASE
         WHEN pr.provider_id IS NULL                       THEN '1 unknown: provider ID not in providers'
         WHEN p.provider_id IS NULL                        THEN '2 unknown: provider never seen after upgrade'
         WHEN p.depts > 1                                  THEN '3 unknown: provider in 2+ departments after upgrade'
         WHEN e.admission_date < pr.hired_at               THEN '4 unknown: visit before provider hire date'
         WHEN p.only_dept = pr.department_id               THEN '5 inferred: matches current department too'
         ELSE                                                   '6 inferred: differs from current department'
       END AS outcome,
       count(*) AS encounters,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS pct_of_pre_upgrade
FROM clinical.encounters e
LEFT JOIN clinical.providers pr ON pr.provider_id = e.provider_id
LEFT JOIN post p ON p.provider_id = e.provider_id
WHERE e.admission_date < DATE '2025-07-01'
GROUP BY 1 ORDER BY 1;

\echo '== d11d Back-test of the inference rule on data where the truth IS recorded'
-- Back-test: pretend departments are known only from 2026-01-01, infer Jul-Dec 2025 with the same rule,
-- compare with what was recorded. A 6-month gap; the real gap before the upgrade is about 10.
WITH later AS (
    SELECT provider_id, count(DISTINCT department_id) AS depts, min(department_id) AS only_dept
    FROM clinical.encounters
    WHERE department_id IS NOT NULL AND admission_date >= DATE '2026-01-01'
    GROUP BY 1
)
SELECT CASE
         WHEN l.provider_id IS NULL OR l.depts > 1 THEN '1 no inference (would be unknown)'
         WHEN l.only_dept = e.department_id        THEN '2 inferred correctly'
         ELSE                                           '3 inferred WRONGLY'
       END AS outcome,
       count(*) AS encounters,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS pct
FROM clinical.encounters e
JOIN clinical.providers pr ON pr.provider_id = e.provider_id
LEFT JOIN later l ON l.provider_id = e.provider_id
WHERE e.department_id IS NOT NULL
  AND e.admission_date >= DATE '2025-07-01' AND e.admission_date < DATE '2026-01-01'
GROUP BY 1 ORDER BY 1;

\echo '== d11e Back-test accuracy among visits where a department WAS inferred'
WITH later AS (
    SELECT provider_id, count(DISTINCT department_id) AS depts, min(department_id) AS only_dept
    FROM clinical.encounters
    WHERE department_id IS NOT NULL AND admission_date >= DATE '2026-01-01'
    GROUP BY 1
)
SELECT count(*) AS inferred,
       count(*) FILTER (WHERE l.only_dept = e.department_id) AS correct,
       round(100.0 * count(*) FILTER (WHERE l.only_dept = e.department_id) / count(*), 2) AS pct_correct
FROM clinical.encounters e
JOIN later l ON l.provider_id = e.provider_id AND l.depts = 1
WHERE e.department_id IS NOT NULL
  AND e.admission_date >= DATE '2025-07-01' AND e.admission_date < DATE '2026-01-01';

\echo '== d11f For comparison: back-test of "use today''s department" (option A) on the same visits'
SELECT count(*) AS visits,
       count(*) FILTER (WHERE e.department_id = pr.department_id) AS correct,
       round(100.0 * count(*) FILTER (WHERE e.department_id = pr.department_id) / count(*), 2) AS pct_correct
FROM clinical.encounters e
JOIN clinical.providers pr ON pr.provider_id = e.provider_id
WHERE e.department_id IS NOT NULL
  AND e.admission_date >= DATE '2025-07-01' AND e.admission_date < DATE '2026-01-01';
