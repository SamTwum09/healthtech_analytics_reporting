-- Q1 (reporting layer): how busy is each specialty, month by month? Reads the Q1 summary.
-- distinct_people: duplicates merged (F-02), valid per row only, never add across months.
-- empty_visits: visits with no diagnosis, procedure or bill (F-06).
SELECT s.specialty_name, a.visit_type, a.month_start AS month,
       a.encounters, a.distinct_people, a.empty_encounters AS empty_visits
FROM dw.agg_specialty_month a
JOIN dw.dim_specialty s ON s.specialty_key = a.specialty_key
ORDER BY s.specialty_name, a.visit_type, a.month_start;
