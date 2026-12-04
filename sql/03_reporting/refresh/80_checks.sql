-- refresh/80_checks.sql: 7 checks before the swap. Any failure undoes the build; reports keep old data.

DO $$
DECLARE
    n_src bigint; n_dw bigint; n_dup bigint; x numeric; y numeric;
BEGIN
    -- 1. Every clinical visit is in the fact table: none lost, none invented.
    SELECT count(*) INTO n_src FROM etl.stg_encounters;
    SELECT count(*) INTO n_dw  FROM dw.fact_encounter__new;
    IF n_src <> n_dw THEN RAISE EXCEPTION 'check 1 failed: % visits in source, % in fact_encounter', n_src, n_dw; END IF;

    -- 2. Every bill line is either loaded or counted as a dropped duplicate copy.
    SELECT count(*) INTO n_src FROM etl.stg_billing;
    SELECT count(*), coalesce(sum(duplicate_copies), 0) INTO n_dw, n_dup FROM dw.fact_billing__new;
    IF n_src <> n_dw + n_dup THEN
        RAISE EXCEPTION 'check 2 failed: % bill lines in source, % loaded + % duplicate copies', n_src, n_dw, n_dup; END IF;

    -- 3. Every clinical patient ID maps to exactly one person.
    SELECT count(*) INTO n_src FROM etl.stg_patients;
    SELECT count(*) INTO n_dw  FROM dw.map_patient_person__new;
    IF n_src <> n_dw THEN RAISE EXCEPTION 'check 3 failed: % patients, % mapped', n_src, n_dw; END IF;

    -- 4. Every clinical provider has exactly one current version (ADR-004).
    SELECT count(*) INTO n_src FROM etl.stg_providers;
    SELECT count(*) INTO n_dw  FROM dw.dim_provider d
    WHERE d.is_current AND d.provider_id IN (SELECT provider_id FROM etl.stg_providers);
    IF n_src <> n_dw THEN RAISE EXCEPTION 'check 4 failed: % providers, % current versions', n_src, n_dw; END IF;

    -- 5. Q1 summary adds back to the visits it summarises.
    SELECT count(*) INTO n_src FROM dw.fact_encounter__new WHERE admission_date IS NOT NULL;
    SELECT coalesce(sum(encounters), 0) INTO n_dw FROM dw.agg_specialty_month__new;
    IF n_src <> n_dw THEN RAISE EXCEPTION 'check 5 failed: % visits, Q1 summary adds to %', n_src, n_dw; END IF;

    -- 6. Q4 summary adds back to the bill lines it summarises (no money lost or created).
    SELECT coalesce(sum(charge_amount), 0) INTO x FROM dw.fact_billing__new WHERE billed_date_key IS NOT NULL;
    SELECT coalesce(sum(billed), 0)        INTO y FROM dw.agg_revenue_month__new;
    IF x <> y THEN RAISE EXCEPTION 'check 6 failed: bill lines total %, Q4 summary total %', x, y; END IF;

    -- 7. Q3 summary adds back to the flagged index stays.
    SELECT count(*) FILTER (WHERE is_readmit_index) INTO n_src FROM dw.fact_encounter__new;
    SELECT coalesce(sum(index_stays), 0)          INTO n_dw  FROM dw.agg_readmission_month__new;
    IF n_src <> n_dw THEN RAISE EXCEPTION 'check 7 failed: % index stays, Q3 summary adds to %', n_src, n_dw; END IF;
END $$;

SELECT jsonb_build_object(
    'stg_encounters',        (SELECT count(*) FROM etl.stg_encounters),
    'stg_billing',           (SELECT count(*) FROM etl.stg_billing),
    'dim_person',            (SELECT count(*) FROM dw.dim_person__new),
    'map_patient_person',    (SELECT count(*) FROM dw.map_patient_person__new),
    'fact_encounter',        (SELECT count(*) FROM dw.fact_encounter__new),
    'bridge_diagnosis',      (SELECT count(*) FROM dw.bridge_encounter_diagnosis__new),
    'bridge_procedure',      (SELECT count(*) FROM dw.bridge_encounter_procedure__new),
    'fact_billing',          (SELECT count(*) FROM dw.fact_billing__new),
    'agg_specialty_month',   (SELECT count(*) FROM dw.agg_specialty_month__new),
    'agg_pairs',             (SELECT count(*) FROM dw.agg_diagnosis_procedure_pair__new),
    'agg_readmission_month', (SELECT count(*) FROM dw.agg_readmission_month__new),
    'agg_revenue_month',     (SELECT count(*) FROM dw.agg_revenue_month__new),
    'dim_provider_versions', (SELECT count(*) FROM dw.dim_provider)
) AS row_counts \gset
\echo '   all 7 pre-swap checks passed'
