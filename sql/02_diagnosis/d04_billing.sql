-- d04_billing.sql: bills that cannot be trusted, in rows AND money (F-03). Read-only, 1x.
\pset footer off
\echo '== d04 Bills per encounter'
SELECT bills_on_encounter, count(*) AS encounters
FROM (SELECT e.encounter_id, count(b.billing_id) AS bills_on_encounter
      FROM clinical.encounters e LEFT JOIN clinical.billing b ON b.encounter_id = e.encounter_id
      GROUP BY e.encounter_id) x
GROUP BY 1 ORDER BY 1;

\echo '== d04b Exact duplicate bills: every column equal except billing_id'
SELECT count(*)                   AS duplicate_groups,
       sum(n) - count(*)          AS extra_rows,
       sum((n - 1) * charge_amount) AS extra_money_charged
FROM (SELECT encounter_id, charge_amount, billed_at, payer_type, paid_amount, payment_status, count(*) AS n
      FROM clinical.billing GROUP BY 1, 2, 3, 4, 5, 6 HAVING count(*) > 1) d;

\echo '== d04c Amounts that cannot be right'
SELECT count(*) FILTER (WHERE charge_amount IS NULL)               AS charge_empty,
       count(*) FILTER (WHERE charge_amount = 0)                   AS charge_zero,
       count(*) FILTER (WHERE charge_amount < 0)                   AS charge_negative,
       sum(charge_amount) FILTER (WHERE charge_amount < 0)         AS negative_total,
       count(*) FILTER (WHERE paid_amount > charge_amount)         AS paid_more_than_charged,
       count(*) FILTER (WHERE paid_amount IS NULL)                 AS paid_empty,
       min(charge_amount) AS min_charge, max(charge_amount) AS max_charge,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY charge_amount)  AS median_charge
FROM clinical.billing;

\echo '== d04d Very large charges (top 10): data-entry slips or real?'
SELECT b.billing_id, b.encounter_id, b.charge_amount, b.paid_amount, b.payment_status, e.visit_type
FROM clinical.billing b LEFT JOIN clinical.encounters e ON e.encounter_id = b.encounter_id
ORDER BY b.charge_amount DESC NULLS LAST LIMIT 10;

\echo '== d04e payment_status and payer_type values'
SELECT 'payment_status' AS column_name, coalesce(payment_status, '(empty)') AS value, count(*) AS rows, sum(charge_amount) AS charged
FROM clinical.billing GROUP BY 1, 2
UNION ALL
SELECT 'payer_type', coalesce(payer_type, '(empty)'), count(*), sum(charge_amount)
FROM clinical.billing GROUP BY 1, 2
ORDER BY 1, 3 DESC;

\echo '== d04e2 Payment status vs amount paid (F-13): does the status agree with the money?'
SELECT payment_status,
       count(*)                                                        AS lines,
       count(*) FILTER (WHERE coalesce(paid_amount, 0) = 0)            AS paid_nothing,
       count(*) FILTER (WHERE paid_amount > 0 AND paid_amount < charge_amount) AS paid_part,
       count(*) FILTER (WHERE paid_amount >= charge_amount)            AS paid_in_full,
       sum(charge_amount)                                              AS charged,
       sum(paid_amount)                                                AS paid,
       sum(greatest(charge_amount - coalesce(paid_amount, 0), 0))      AS unpaid
FROM clinical.billing GROUP BY ROLLUP (payment_status) ORDER BY 1;

\echo '== d04f Billing date vs visit: billed before admission, or long after discharge'
SELECT count(*) AS bills_with_encounter,
       count(*) FILTER (WHERE b.billed_at < e.admission_date)                          AS billed_before_admission,
       count(*) FILTER (WHERE b.billed_at > coalesce(e.discharge_date, e.admission_date) + 90) AS billed_90_days_after,
       count(*) FILTER (WHERE date_trunc('month', b.billed_at) <> date_trunc('month', e.admission_date)) AS different_month_from_admission
FROM clinical.billing b JOIN clinical.encounters e ON e.encounter_id = b.encounter_id;

\echo '== d04g Negative charges: reversals of a positive bill on the same encounter, or stand-alone?'
SELECT count(*) AS negative_bills,
       count(*) FILTER (WHERE pos.encounter_id IS NOT NULL) AS has_matching_positive,
       count(*) FILTER (WHERE e.encounter_id IS NULL)       AS on_missing_encounter
FROM clinical.billing n
LEFT JOIN clinical.encounters e ON e.encounter_id = n.encounter_id
LEFT JOIN (SELECT DISTINCT encounter_id, charge_amount FROM clinical.billing WHERE charge_amount > 0) pos
       ON pos.encounter_id = n.encounter_id AND pos.charge_amount = -n.charge_amount
WHERE n.charge_amount < 0;

\echo '== d04h Encounters with no bill: are they also the encounters with no diagnosis or procedure?'
SELECT e.visit_type,
       count(*) AS no_bill,
       count(*) FILTER (WHERE d.encounter_id IS NULL) AS also_no_diagnosis,
       count(*) FILTER (WHERE p.encounter_id IS NULL) AS also_no_procedure,
       min(e.admission_date) AS earliest, max(e.admission_date) AS latest
FROM clinical.encounters e
LEFT JOIN (SELECT DISTINCT encounter_id FROM clinical.billing)    b ON b.encounter_id = e.encounter_id
LEFT JOIN (SELECT DISTINCT encounter_id FROM clinical.diagnoses)  d ON d.encounter_id = e.encounter_id
LEFT JOIN (SELECT DISTINCT encounter_id FROM clinical.procedures) p ON p.encounter_id = e.encounter_id
WHERE b.encounter_id IS NULL
GROUP BY ROLLUP (e.visit_type) ORDER BY 1;
