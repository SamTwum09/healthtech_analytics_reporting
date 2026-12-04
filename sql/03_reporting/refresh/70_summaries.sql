-- refresh/70_summaries.sql: the four pre-computed answers, one table per question (ADR-003).

-- Q1: visits and distinct people by specialty, visit type and month. Unknown patients: visits, not people.
-- Visits with no admission date cannot be given a month; they are counted by trust-check measurement 24.
INSERT INTO dw.agg_specialty_month__new
SELECT specialty_key, visit_type, date_trunc('month', admission_date)::date,
       count(*),
       count(DISTINCT person_key) FILTER (WHERE person_key <> -1),
       count(*) FILTER (WHERE is_empty_encounter)
FROM dw.fact_encounter__new
WHERE admission_date IS NOT NULL
GROUP BY 1, 2, 3;

-- Q2: diagnosis x procedure on the same visit, once per visit, with lift against chance (F-12).
WITH pairs AS (
    SELECT d.diagnosis_key, p.procedure_key, count(*) AS encounters
    FROM dw.bridge_encounter_diagnosis__new d
    JOIN dw.bridge_encounter_procedure__new p ON p.encounter_id = d.encounter_id
    GROUP BY 1, 2
), base AS (          -- visits with at least one diagnosis and at least one procedure
    SELECT DISTINCT d.encounter_id
    FROM dw.bridge_encounter_diagnosis__new d
    JOIN dw.bridge_encounter_procedure__new p ON p.encounter_id = d.encounter_id
), n AS (SELECT count(*) AS base_visits FROM base),
dx AS (SELECT d.diagnosis_key, count(*) AS c FROM dw.bridge_encounter_diagnosis__new d JOIN base USING (encounter_id) GROUP BY 1),
px AS (SELECT p.procedure_key, count(*) AS c FROM dw.bridge_encounter_procedure__new p JOIN base USING (encounter_id) GROUP BY 1)
INSERT INTO dw.agg_diagnosis_procedure_pair__new
       (diagnosis_key, procedure_key, encounters, base_visits, diagnosis_visits, procedure_visits, lift,
        expected_visits, z_score)
SELECT pairs.diagnosis_key, pairs.procedure_key, pairs.encounters, n.base_visits, dx.c, px.c,
       round(pairs.encounters::numeric * n.base_visits / (dx.c::numeric * px.c), 3),
       round(dx.c::numeric * px.c / n.base_visits, 1),
       round((pairs.encounters - dx.c::numeric * px.c / n.base_visits) / sqrt(dx.c::numeric * px.c / n.base_visits), 1)
FROM pairs
CROSS JOIN n
JOIN dx ON dx.diagnosis_key = pairs.diagnosis_key
JOIN px ON px.procedure_key = pairs.procedure_key;

-- Q3: by specialty and month of the index discharge, both definitions.
INSERT INTO dw.agg_readmission_month__new
SELECT specialty_key, date_trunc('month', discharge_date)::date,
       count(*) FILTER (WHERE is_readmit_index),
       count(*) FILTER (WHERE is_readmit_index AND is_readmitted_30d),
       count(*) FILTER (WHERE is_readmit_index_literal),
       count(*) FILTER (WHERE is_readmit_index_literal AND is_readmitted_30d_literal)
FROM dw.fact_encounter__new
WHERE is_readmit_index OR is_readmit_index_literal
GROUP BY 1, 2;

-- Q4: by specialty and billing month. Billed = all charges; collected = paid.
-- Written off = the part NOT paid on lines with status written_off (charge - paid, never below 0): on the
-- 1x extract those lines collected GH₵37.0m of the GH₵53.3m charged, so counting the whole charge would
-- count that money twice, once as collected and once as written off (F-13).
-- Bills with no usable billing date cannot be given a month; they are counted by trust-check measurement 25.
INSERT INTO dw.agg_revenue_month__new
SELECT specialty_key, date_trunc('month', d.calendar_date)::date,
       coalesce(sum(charge_amount), 0),
       coalesce(sum(paid_amount), 0),
       coalesce(sum(greatest(charge_amount - coalesce(paid_amount, 0), 0)) FILTER (WHERE payment_status = 'written_off'), 0),
       coalesce(sum(charge_amount) FILTER (WHERE is_negative_charge), 0),
       count(*)
FROM dw.fact_billing__new b
JOIN dw.dim_date d ON d.date_key = b.billed_date_key
GROUP BY 1, 2;
\echo '   summaries built'
