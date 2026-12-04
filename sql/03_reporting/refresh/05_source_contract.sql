-- refresh/05_source_contract.sql: check the clinical tables still have the expected 50 columns and types,
-- BEFORE copying anything (schema contract).
-- Missing or retyped column: stop the refresh, nothing changed. New column: warning only.
-- Expected list = the supplied schema.sql. Actual list = src.clinical_columns (read through the link).

DROP TABLE IF EXISTS pg_temp.source_contract;
CREATE TEMP TABLE source_contract (table_name text, column_name text, data_type text);
INSERT INTO source_contract VALUES
    ('billing', 'billing_id', 'integer'),
    ('billing', 'encounter_id', 'integer'),
    ('billing', 'charge_amount', 'numeric'),
    ('billing', 'payer_type', 'text'),
    ('billing', 'billed_at', 'date'),
    ('billing', 'paid_amount', 'numeric'),
    ('billing', 'payment_status', 'text'),
    ('departments', 'department_id', 'integer'),
    ('departments', 'department_name', 'text'),
    ('departments', 'hospital_id', 'integer'),
    ('departments', 'hospital_name', 'text'),
    ('diagnoses', 'diagnosis_id', 'integer'),
    ('diagnoses', 'encounter_id', 'integer'),
    ('diagnoses', 'icd10_code', 'text'),
    ('diagnoses', 'icd10_description', 'text'),
    ('diagnoses', 'is_primary', 'boolean'),
    ('diagnoses', 'diagnosed_at', 'date'),
    ('encounters', 'encounter_id', 'integer'),
    ('encounters', 'patient_id', 'integer'),
    ('encounters', 'provider_id', 'integer'),
    ('encounters', 'department_id', 'integer'),
    ('encounters', 'visit_type', 'text'),
    ('encounters', 'admission_date', 'date'),
    ('encounters', 'discharge_date', 'date'),
    ('encounters', 'admission_source', 'text'),
    ('encounters', 'discharge_disposition', 'text'),
    ('encounters', 'specialty_id', 'integer'),
    ('patients', 'patient_id', 'integer'),
    ('patients', 'first_name', 'text'),
    ('patients', 'last_name', 'text'),
    ('patients', 'date_of_birth', 'date'),
    ('patients', 'sex', 'text'),
    ('patients', 'city', 'text'),
    ('patients', 'region', 'text'),
    ('patients', 'registered_at', 'date'),
    ('procedures', 'procedure_id', 'integer'),
    ('procedures', 'encounter_id', 'integer'),
    ('procedures', 'cpt_code', 'text'),
    ('procedures', 'cpt_description', 'text'),
    ('procedures', 'performed_at', 'date'),
    ('procedures', 'provider_id', 'integer'),
    ('providers', 'provider_id', 'integer'),
    ('providers', 'full_name', 'text'),
    ('providers', 'specialty_id', 'integer'),
    ('providers', 'department_id', 'integer'),
    ('providers', 'npi', 'text'),
    ('providers', 'active', 'boolean'),
    ('providers', 'hired_at', 'date'),
    ('specialties', 'specialty_id', 'integer'),
    ('specialties', 'specialty_name', 'text')
;

CREATE TEMP TABLE source_contract_result AS
WITH actual AS (
    SELECT table_name::text AS table_name, column_name::text AS column_name, data_type::text AS data_type
    FROM src.clinical_columns
    WHERE table_schema = 'clinical'
)
SELECT coalesce(e.table_name, a.table_name) || '.' || coalesce(e.column_name, a.column_name) AS column_ref,
       CASE WHEN a.column_name IS NULL THEN 'missing'
            WHEN e.column_name IS NULL THEN 'new'
            WHEN a.data_type <> e.data_type THEN 'type changed: ' || e.data_type || ' -> ' || a.data_type
       END AS problem
FROM source_contract e
FULL JOIN actual a ON a.table_name = e.table_name AND a.column_name = e.column_name
WHERE a.column_name IS NULL OR e.column_name IS NULL OR a.data_type <> e.data_type;

DO $$
DECLARE broken text; added text;
BEGIN
    SELECT string_agg(column_ref || ' (' || problem || ')', '; ' ORDER BY column_ref) INTO broken
    FROM source_contract_result WHERE problem <> 'new';
    SELECT string_agg(column_ref, ', ' ORDER BY column_ref) INTO added
    FROM source_contract_result WHERE problem = 'new';
    IF broken IS NOT NULL THEN
        RAISE EXCEPTION 'SOURCE CONTRACT BROKEN, refresh stopped before reading any data: %', broken;
    END IF;
    IF added IS NOT NULL THEN
        RAISE WARNING 'New clinical columns not used by the reporting layer yet: %', added;
    END IF;
END $$;
DROP TABLE source_contract, source_contract_result;
