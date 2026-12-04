-- refresh/85_quality_metrics.sql: save this run's 26 measurements for the trust check (successful runs only).
-- A count over no rows is 0. A rate that cannot be computed (nothing to divide by) stays empty, and the
-- trust check shows it as "not measured" instead of a misleading 0.
INSERT INTO etl.dq_metric (run_id, metric_no, metric, label, kind, value)
SELECT :run_id, n, metric, label, kind, CASE WHEN kind = 'answer' THEN value ELSE coalesce(value, 0) END
FROM (VALUES
  ( 1, 'visits',               'Visits',                                         'volume',
        (SELECT count(*) FROM dw.fact_encounter__new)::numeric),
  ( 2, 'people',               'People (duplicate registrations merged)',        'volume',
        (SELECT count(*) FROM dw.dim_person__new WHERE person_key <> -1)::numeric),
  ( 3, 'bill_lines',           'Bill lines',                                     'volume',
        (SELECT count(*) FROM dw.fact_billing__new)::numeric),
  ( 4, 'billed_total',         'Total billed (GH₵)',                             'volume',
        (SELECT sum(charge_amount) FROM dw.fact_billing__new)),
  ( 5, 'orphan_bills',         'Bills for visits that do not exist',             'problem',
        (SELECT count(*) FROM dw.fact_billing__new WHERE is_orphan)::numeric),
  ( 6, 'duplicate_copies',     'Duplicate bill copies dropped',                  'problem',
        (SELECT sum(duplicate_copies) FROM dw.fact_billing__new)::numeric),
  ( 7, 'negative_charges',     'Bill lines with a negative charge',              'problem',
        (SELECT count(*) FROM dw.fact_billing__new WHERE is_negative_charge)::numeric),
  ( 8, 'unknown_patient',      'Visits by a patient not on the patient list',    'problem',
        (SELECT count(*) FROM dw.fact_encounter__new WHERE is_unknown_patient)::numeric),
  ( 9, 'unknown_provider',     'Visits by a provider not on the provider list',  'problem',
        (SELECT count(*) FROM dw.fact_encounter__new WHERE is_unknown_provider)::numeric),
  (10, 'never_closed',         'Inpatient stays never closed',                   'problem',
        (SELECT count(*) FROM dw.fact_encounter__new WHERE is_never_closed)::numeric),
  (11, 'discharge_before',     'Stays discharged before admitted',               'problem',
        (SELECT count(*) FROM dw.fact_encounter__new WHERE is_discharge_before_admission)::numeric),
  (12, 'empty_visits',         'Visits with no diagnosis, procedure or bill',    'problem',
        (SELECT count(*) FROM dw.fact_encounter__new WHERE is_empty_encounter)::numeric),
  (13, 'specialty_mismatch',   'Visits whose specialty disagrees with the doctor''s', 'problem',
        (SELECT count(*) FROM dw.fact_encounter__new WHERE is_specialty_mismatch)::numeric),
  (14, 'unknown_department',   'Visits with no known department',                'problem',
        (SELECT count(*) FROM dw.fact_encounter__new WHERE department_basis = 'unknown')::numeric),
  (15, 'namesakes',            'Patient IDs sharing a name and birth date, not merged', 'problem',
        (SELECT count(*) FROM dw.map_patient_person__new WHERE is_uncorroborated_namesake)::numeric),
  (16, 'readmit_default_pct',  'Readmission rate, agreed definition (%)',        'answer',
        (SELECT round(100.0 * sum(readmissions) / nullif(sum(index_stays), 0), 2) FROM dw.agg_readmission_month__new)),
  (17, 'readmit_literal_pct',  'Readmission rate, brief as written (%)',         'answer',
        (SELECT round(100.0 * sum(readmissions_literal) / nullif(sum(index_stays_literal), 0), 2) FROM dw.agg_readmission_month__new)),
  (18, 'written_off_pct',      'Share of charges written off, unpaid part (%)',  'answer',
        (SELECT round(100.0 * sum(written_off) / nullif(sum(billed), 0), 2) FROM dw.agg_revenue_month__new)),
  (19, 'pairs',                'Diagnosis-procedure pairs',                      'answer',
        (SELECT count(*) FROM dw.agg_diagnosis_procedure_pair__new)::numeric),
  (20, 'diagnosis_codes',      'Diagnosis codes in use',                         'codes',
        (SELECT count(DISTINCT diagnosis_key) FROM dw.bridge_encounter_diagnosis__new)::numeric),
  (21, 'procedure_codes',      'Procedure codes in use',                         'codes',
        (SELECT count(DISTINCT procedure_key) FROM dw.bridge_encounter_procedure__new)::numeric),
  (22, 'specialties',          'Specialties with visits',                        'codes',
        (SELECT count(DISTINCT specialty_key) FROM dw.fact_encounter__new WHERE specialty_key <> -1)::numeric),
  (23, 'departments',          'Departments with visits',                        'codes',
        (SELECT count(DISTINCT department_key) FROM dw.fact_encounter__new WHERE department_key <> -1)::numeric),
  -- Rows the summaries cannot place in a month: kept in the fact tables, left out of Q1 / Q4 (any rise is flagged).
  (24, 'undated_visits',       'Visits left out of Q1 (no admission date)',      'problem',
        (SELECT count(*) FROM dw.fact_encounter__new WHERE admission_date IS NULL)::numeric),
  (25, 'undated_bills',        'Bill lines left out of Q4 (no usable billing date)', 'problem',
        (SELECT count(*) FROM dw.fact_billing__new WHERE billed_date_key IS NULL)::numeric),
  -- F-13: payment status that contradicts the amount paid.
  (26, 'status_contradicts_paid', 'Bill lines whose payment status contradicts the amount paid', 'problem',
        (SELECT count(*) FROM dw.fact_billing__new
         WHERE (payment_status = 'paid'           AND coalesce(paid_amount, 0) < charge_amount)
            OR (payment_status = 'outstanding'    AND coalesce(paid_amount, 0) > 0)
            OR (payment_status = 'partially_paid' AND (coalesce(paid_amount, 0) <= 0 OR paid_amount >= charge_amount)))::numeric)
) AS m(n, metric, label, kind, value);
\echo '   trust-check measurements saved: 26'
