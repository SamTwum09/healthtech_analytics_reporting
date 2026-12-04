-- d01_references.sql: does every relationship on the source ERD hold? (F-03, F-08). Read-only, 1x.
-- Per link: rows pointing at a parent that does not exist, and rows with no value. Feeds docs/erd/source_erd.md.
\pset footer off
\echo '== d01 Relationship checks (orphans = value present but parent missing)'
SELECT 'encounters.patient_id -> patients' AS relationship,
       count(*) FILTER (WHERE c.patient_id IS NULL) AS empty,
       count(*) FILTER (WHERE c.patient_id IS NOT NULL AND p.patient_id IS NULL) AS orphans,
       count(*) AS child_rows
FROM clinical.encounters c LEFT JOIN clinical.patients p ON p.patient_id = c.patient_id
UNION ALL
SELECT 'encounters.provider_id -> providers',
       count(*) FILTER (WHERE c.provider_id IS NULL),
       count(*) FILTER (WHERE c.provider_id IS NOT NULL AND p.provider_id IS NULL), count(*)
FROM clinical.encounters c LEFT JOIN clinical.providers p ON p.provider_id = c.provider_id
UNION ALL
SELECT 'encounters.specialty_id -> specialties',
       count(*) FILTER (WHERE c.specialty_id IS NULL),
       count(*) FILTER (WHERE c.specialty_id IS NOT NULL AND s.specialty_id IS NULL), count(*)
FROM clinical.encounters c LEFT JOIN clinical.specialties s ON s.specialty_id = c.specialty_id
UNION ALL
SELECT 'encounters.department_id -> departments',
       count(*) FILTER (WHERE c.department_id IS NULL),
       count(*) FILTER (WHERE c.department_id IS NOT NULL AND d.department_id IS NULL), count(*)
FROM clinical.encounters c LEFT JOIN clinical.departments d ON d.department_id = c.department_id
UNION ALL
SELECT 'diagnoses.encounter_id -> encounters',
       count(*) FILTER (WHERE c.encounter_id IS NULL),
       count(*) FILTER (WHERE c.encounter_id IS NOT NULL AND e.encounter_id IS NULL), count(*)
FROM clinical.diagnoses c LEFT JOIN clinical.encounters e ON e.encounter_id = c.encounter_id
UNION ALL
SELECT 'procedures.encounter_id -> encounters',
       count(*) FILTER (WHERE c.encounter_id IS NULL),
       count(*) FILTER (WHERE c.encounter_id IS NOT NULL AND e.encounter_id IS NULL), count(*)
FROM clinical.procedures c LEFT JOIN clinical.encounters e ON e.encounter_id = c.encounter_id
UNION ALL
SELECT 'procedures.provider_id -> providers',
       count(*) FILTER (WHERE c.provider_id IS NULL),
       count(*) FILTER (WHERE c.provider_id IS NOT NULL AND p.provider_id IS NULL), count(*)
FROM clinical.procedures c LEFT JOIN clinical.providers p ON p.provider_id = c.provider_id
UNION ALL
SELECT 'billing.encounter_id -> encounters',
       count(*) FILTER (WHERE c.encounter_id IS NULL),
       count(*) FILTER (WHERE c.encounter_id IS NOT NULL AND e.encounter_id IS NULL), count(*)
FROM clinical.billing c LEFT JOIN clinical.encounters e ON e.encounter_id = c.encounter_id
UNION ALL
SELECT 'providers.specialty_id -> specialties',
       count(*) FILTER (WHERE c.specialty_id IS NULL),
       count(*) FILTER (WHERE c.specialty_id IS NOT NULL AND s.specialty_id IS NULL), count(*)
FROM clinical.providers c LEFT JOIN clinical.specialties s ON s.specialty_id = c.specialty_id
UNION ALL
SELECT 'providers.department_id -> departments',
       count(*) FILTER (WHERE c.department_id IS NULL),
       count(*) FILTER (WHERE c.department_id IS NOT NULL AND d.department_id IS NULL), count(*)
FROM clinical.providers c LEFT JOIN clinical.departments d ON d.department_id = c.department_id;

\echo '== d01b Orphan money: bills whose encounter does not exist'
SELECT count(*) AS orphan_bills,
       sum(b.charge_amount) AS orphan_charged,
       round(100.0 * sum(b.charge_amount) / (SELECT sum(charge_amount) FROM clinical.billing), 3) AS pct_of_all_charged,
       min(b.encounter_id) AS lowest_id, max(b.encounter_id) AS highest_id
FROM clinical.billing b
LEFT JOIN clinical.encounters e ON e.encounter_id = b.encounter_id
WHERE e.encounter_id IS NULL;

\echo '== d01c Orphan encounters: what do their patient/provider IDs look like?'
SELECT 'patient not found' AS kind, count(*) AS rows, min(c.patient_id) AS lowest, max(c.patient_id) AS highest
FROM clinical.encounters c LEFT JOIN clinical.patients p ON p.patient_id = c.patient_id
WHERE c.patient_id IS NOT NULL AND p.patient_id IS NULL
UNION ALL
SELECT 'provider not found', count(*), min(c.provider_id), max(c.provider_id)
FROM clinical.encounters c LEFT JOIN clinical.providers p ON p.provider_id = c.provider_id
WHERE c.provider_id IS NOT NULL AND p.provider_id IS NULL;
