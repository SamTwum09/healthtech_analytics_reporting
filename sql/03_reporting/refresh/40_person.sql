-- refresh/40_person.sql: patients -> people (F-02). Builds dim_person__new and map_patient_person__new.
-- Two patient IDs are one person only if name (case and spaces ignored), birth date, city, region AND
-- registration date are all present and equal. Same name + birth date alone: kept apart, flagged.
-- person_key = lowest patient ID in the group, so it is stable night to night.

CREATE TEMP TABLE t_patient ON COMMIT DROP AS
SELECT p.*,
       lower(btrim(p.first_name)) AS fn, lower(btrim(p.last_name)) AS ln,
       CASE WHEN p.date_of_birth IS NOT NULL AND p.city IS NOT NULL AND p.region IS NOT NULL
                 AND p.registered_at IS NOT NULL AND btrim(coalesce(p.first_name, '')) <> ''
                 AND btrim(coalesce(p.last_name, '')) <> ''
            THEN min(p.patient_id) OVER (PARTITION BY lower(btrim(p.first_name)), lower(btrim(p.last_name)),
                                                      p.date_of_birth, p.city, p.region, p.registered_at)
            ELSE p.patient_id
       END AS person_key
FROM etl.stg_patients p;

CREATE TEMP TABLE t_person_size ON COMMIT DROP AS
SELECT person_key, count(*) AS registrations FROM t_patient GROUP BY 1;

-- Namesakes: same name + birth date, but not merged by the rule above.
CREATE TEMP TABLE t_namesake ON COMMIT DROP AS
SELECT p.patient_id
FROM t_patient p
JOIN (SELECT fn, ln, date_of_birth FROM t_patient WHERE date_of_birth IS NOT NULL
      GROUP BY 1, 2, 3 HAVING count(DISTINCT person_key) > 1) g
  ON g.fn = p.fn AND g.ln = p.ln AND g.date_of_birth = p.date_of_birth;

-- Keep one record per person: the one whose ID is the person_key.
INSERT INTO dw.dim_person__new (person_key, birth_year, sex, city, region,
                                registered_at, registrations, is_birth_date_suspect)
SELECT p.patient_id, extract(year FROM p.date_of_birth)::int, etl.clean_sex(p.sex),
       p.city, p.region, p.registered_at, s.registrations,
       coalesce(p.date_of_birth > current_date OR p.date_of_birth > p.registered_at
                OR p.date_of_birth < DATE '1900-01-01', false)
FROM t_patient p JOIN t_person_size s ON s.person_key = p.patient_id
WHERE p.patient_id = p.person_key;

INSERT INTO dw.dim_person__new (person_key, birth_year, sex, city, region,
                                registered_at, registrations, is_birth_date_suspect)
VALUES (-1, NULL, 'U', NULL, NULL, NULL, 0, false);

INSERT INTO dw.map_patient_person__new (patient_id, person_key, match_rule, is_uncorroborated_namesake)
SELECT p.patient_id, p.person_key,
       CASE WHEN s.registrations > 1 THEN 'merged_corroborated' ELSE 'single' END,
       EXISTS (SELECT 1 FROM t_namesake n WHERE n.patient_id = p.patient_id)
FROM t_patient p JOIN t_person_size s ON s.person_key = p.person_key;
\echo '   people built'
