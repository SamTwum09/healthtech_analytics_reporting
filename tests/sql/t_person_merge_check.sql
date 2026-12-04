-- t_person_merge_check.sql: could the person merge (F-02) have joined two DIFFERENT people? Read-only, 1x.
-- Warning signs per merged person: M2 records disagree on sex; M3 both IDs in a bed at the same time;
-- M4 how often different names share every other detail (if almost never, chance matches are unlikely).
--   docker compose exec -T db psql -U reporting_etl -d reporting -f tests/sql/t_person_merge_check.sql
\pset footer off

\echo '== M1. What was merged'
SELECT count(DISTINCT person_key) AS merged_people, count(*) AS patient_ids_in_them
FROM dw.map_patient_person WHERE match_rule = 'merged_corroborated';

\echo '== M2. Merged people whose records disagree on sex (M vs F)'
WITH g AS (
    SELECT m.person_key, array_agg(DISTINCT etl.clean_sex(s.sex)) FILTER (WHERE etl.clean_sex(s.sex) IN ('M','F')) AS sexes
    FROM dw.map_patient_person m JOIN src.patients s USING (patient_id)
    WHERE m.match_rule = 'merged_corroborated' GROUP BY 1)
SELECT count(*) AS merged_people, count(*) FILTER (WHERE cardinality(sexes) > 1) AS sex_conflicts
FROM g;

\echo '== M3. Merged people whose two IDs had overlapping inpatient stays, against the same rate inside one ID'
WITH stays AS (
    SELECT f.person_key, f.patient_id, f.encounter_id, f.admission_date, f.discharge_date, m.match_rule
    FROM dw.fact_encounter f JOIN dw.map_patient_person m USING (patient_id)
    WHERE f.visit_type = 'inpatient' AND f.discharge_date > f.admission_date
      AND NOT f.is_discharge_before_admission),
pairs AS (
    SELECT a.person_key, a.match_rule, (a.patient_id <> b.patient_id) AS across_ids
    FROM stays a JOIN stays b
      ON b.person_key = a.person_key AND b.encounter_id > a.encounter_id
     AND b.admission_date < a.discharge_date AND a.admission_date < b.discharge_date)
SELECT 'merged, across the two IDs' AS where_found, count(DISTINCT person_key) AS people_with_overlap,
       (SELECT count(DISTINCT person_key) FROM stays WHERE match_rule = 'merged_corroborated') AS people_with_stays
FROM pairs WHERE match_rule = 'merged_corroborated' AND across_ids
UNION ALL
SELECT 'single ID (background rate)', count(DISTINCT person_key),
       (SELECT count(DISTINCT person_key) FROM stays WHERE match_rule <> 'merged_corroborated')
FROM pairs WHERE match_rule <> 'merged_corroborated';

\echo '== M4. How rare is the match? Pairs of DIFFERENT names sharing birth date, city, region and registration date'
SELECT count(*) AS different_name_pairs_sharing_all_other_details
FROM src.patients a JOIN src.patients b
  ON a.patient_id < b.patient_id AND a.date_of_birth = b.date_of_birth AND a.city = b.city
 AND a.region = b.region AND a.registered_at = b.registered_at
WHERE lower(btrim(a.first_name)) || '|' || lower(btrim(a.last_name))
   <> lower(btrim(b.first_name)) || '|' || lower(btrim(b.last_name));
