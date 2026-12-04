-- d03_patients.sql: is the same person registered more than once? (F-02, F-11). Read-only, 1x only:
-- scaled copies inflate name matches.
\pset footer off
\echo '== d03 Suspected duplicates: same first name + last name + birth date (case and spaces ignored)'
WITH keyed AS (
    SELECT patient_id, lower(btrim(first_name)) AS fn, lower(btrim(last_name)) AS ln, date_of_birth, city
    FROM clinical.patients
    WHERE date_of_birth IS NOT NULL
),
groups AS (
    SELECT fn, ln, date_of_birth, count(*) AS ids, count(DISTINCT city) AS cities
    FROM keyed GROUP BY 1, 2, 3 HAVING count(*) > 1
)
SELECT count(*)                                   AS groups,
       sum(ids)                                   AS patient_ids_involved,
       sum(ids) - count(*)                        AS extra_ids_if_duplicates,
       count(*) FILTER (WHERE cities = 1)         AS groups_same_city,
       max(ids)                                   AS largest_group
FROM groups;

\echo '== d03b Same test without lower/trim: how many groups only appear once spelling is normalised?'
SELECT (SELECT count(*) FROM (SELECT 1 FROM clinical.patients WHERE date_of_birth IS NOT NULL
         GROUP BY first_name, last_name, date_of_birth HAVING count(*) > 1) x) AS groups_exact_spelling,
       (SELECT count(*) FROM (SELECT 1 FROM clinical.patients WHERE date_of_birth IS NOT NULL
         GROUP BY lower(btrim(first_name)), lower(btrim(last_name)), date_of_birth HAVING count(*) > 1) y) AS groups_normalised;

\echo '== d03c Five example groups (to judge: same person or coincidence?). Names and birth dates are not printed (data minimisation):'
\echo '   each row says only whether it agrees with the first record of its group'
WITH g AS (
    SELECT lower(btrim(first_name)) fn, lower(btrim(last_name)) ln, date_of_birth,
           row_number() OVER (ORDER BY lower(btrim(first_name)), lower(btrim(last_name)), date_of_birth) AS group_no
    FROM clinical.patients WHERE date_of_birth IS NOT NULL
    GROUP BY 1, 2, 3 HAVING count(*) > 1 ORDER BY 1, 2, 3 LIMIT 5
), m AS (
    SELECT g.group_no, p.*,
           first_value(p.patient_id) OVER w AS first_id,
           first_value(p.first_name || ' ' || p.last_name) OVER w AS first_spelling,
           first_value(concat_ws('|', p.city, p.region, p.registered_at)) OVER w AS first_place
    FROM clinical.patients p
    JOIN g ON g.fn = lower(btrim(p.first_name)) AND g.ln = lower(btrim(p.last_name))
          AND g.date_of_birth = p.date_of_birth
    WINDOW w AS (PARTITION BY g.group_no ORDER BY p.patient_id)
)
SELECT m.group_no, m.patient_id,
       (m.first_name || ' ' || m.last_name) = m.first_spelling                         AS name_spelled_identically,
       extract(year FROM m.date_of_birth)::int                                         AS birth_year,
       coalesce(nullif(btrim(m.sex), ''), '(empty)')                                   AS sex_as_typed,
       concat_ws('|', m.city, m.region, m.registered_at) = m.first_place               AS same_place_and_registration,
       (SELECT count(*) FROM clinical.encounters e WHERE e.patient_id = m.patient_id)  AS encounters
FROM m
ORDER BY m.group_no, m.patient_id;

\echo '== d03g Within each group, where does the later ID sit? (a block of IDs at the end of the range suggests a bulk re-registration)'
WITH g AS (
    SELECT patient_id,
           row_number() OVER (PARTITION BY lower(btrim(first_name)), lower(btrim(last_name)), date_of_birth ORDER BY patient_id) AS nth,
           count(*)     OVER (PARTITION BY lower(btrim(first_name)), lower(btrim(last_name)), date_of_birth) AS n
    FROM clinical.patients WHERE date_of_birth IS NOT NULL
)
SELECT CASE WHEN nth = 1 THEN 'first ID in group' ELSE 'later ID in group' END AS member,
       count(*) AS ids,
       count(*) FILTER (WHERE patient_id > 740000) AS ids_above_740000,
       min(patient_id) AS lowest, max(patient_id) AS highest
FROM g WHERE n > 1 GROUP BY 1 ORDER BY 1;
SELECT count(*) AS all_patient_ids_above_740000 FROM clinical.patients WHERE patient_id > 740000;

\echo '== d03h Do the pairs agree on everything else? (sex, city, region, registration date)'
WITH g AS (
    SELECT p.*, lower(btrim(first_name)) fn, lower(btrim(last_name)) ln
    FROM clinical.patients p WHERE date_of_birth IS NOT NULL
), pairs AS (
    SELECT a.patient_id AS id_a, b.patient_id AS id_b, a.sex sa, b.sex sb, a.city ca, b.city cb,
           a.region ra, b.region rb, a.registered_at ga, b.registered_at gb,
           a.first_name fa, b.first_name fb, a.last_name la, b.last_name lb
    FROM g a JOIN g b ON a.fn = b.fn AND a.ln = b.ln AND a.date_of_birth = b.date_of_birth AND a.patient_id < b.patient_id
)
SELECT count(*) AS pairs,
       count(*) FILTER (WHERE ca = cb AND ra = rb AND ga = gb) AS same_city_region_registration,
       count(*) FILTER (WHERE fa <> fb OR la <> lb)            AS name_spelled_differently,
       count(*) FILTER (WHERE sa IS DISTINCT FROM sb)          AS sex_coded_differently
FROM pairs;

\echo '== d03d How varied are names? (a small pool makes coincidences likely)'
SELECT count(DISTINCT lower(btrim(first_name))) AS distinct_first_names,
       count(DISTINCT lower(btrim(last_name)))  AS distinct_last_names,
       count(*)                                 AS patients,
       count(*) FILTER (WHERE date_of_birth IS NULL) AS no_birth_date
FROM clinical.patients;

\echo '== d03e sex: every value written, and how often'
SELECT coalesce(sex, '(empty)') AS sex_value, count(*) AS patients FROM clinical.patients GROUP BY 1 ORDER BY 2 DESC;

\echo '== d03f Dates that cannot be right'
SELECT count(*) FILTER (WHERE date_of_birth > current_date)           AS born_in_future,
       count(*) FILTER (WHERE date_of_birth > registered_at)          AS born_after_registration,
       count(*) FILTER (WHERE date_of_birth < date '1900-01-01')      AS born_before_1900
FROM clinical.patients;
