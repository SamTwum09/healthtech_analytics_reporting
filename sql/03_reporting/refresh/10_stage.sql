-- refresh/10_stage.sql: copy the 8 clinical tables into local working tables, in one short transaction.
-- One transaction = one consistent snapshot of the clinical data, and the clinical side is released fast.
-- UNLOGGED: throwaway copies, not worth writing to the recovery log.

BEGIN;
DROP TABLE IF EXISTS etl.stg_specialties, etl.stg_departments, etl.stg_providers, etl.stg_patients,
                     etl.stg_encounters, etl.stg_diagnoses, etl.stg_procedures, etl.stg_billing;
CREATE UNLOGGED TABLE etl.stg_specialties AS SELECT * FROM src.specialties;
CREATE UNLOGGED TABLE etl.stg_departments AS SELECT * FROM src.departments;
CREATE UNLOGGED TABLE etl.stg_providers   AS SELECT * FROM src.providers;
CREATE UNLOGGED TABLE etl.stg_patients    AS SELECT * FROM src.patients;
CREATE UNLOGGED TABLE etl.stg_encounters  AS SELECT * FROM src.encounters;
CREATE UNLOGGED TABLE etl.stg_diagnoses   AS SELECT * FROM src.diagnoses;
CREATE UNLOGGED TABLE etl.stg_procedures  AS SELECT * FROM src.procedures;
CREATE UNLOGGED TABLE etl.stg_billing     AS SELECT * FROM src.billing;
COMMIT;

ANALYZE etl.stg_specialties, etl.stg_departments, etl.stg_providers, etl.stg_patients,
        etl.stg_encounters, etl.stg_diagnoses, etl.stg_procedures, etl.stg_billing;
\echo '   staged 8 tables'
