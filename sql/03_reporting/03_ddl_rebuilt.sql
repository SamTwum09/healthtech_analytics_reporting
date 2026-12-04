-- 03_ddl_rebuilt.sql: tables rebuilt on every refresh, then swapped in (ADR-003, ADR-006).
-- :sfx is a name suffix. The refresh uses __new (build next to the live tables); run alone it is empty
-- and creates the live tables. Every table, index and constraint name ends in :sfx so the swap can
-- rename x__new to x.
--   docker compose exec -T db psql -U reporting_etl -d reporting -v ON_ERROR_STOP=1 -f sql/03_reporting/03_ddl_rebuilt.sql

\set ON_ERROR_STOP on
\if :{?sfx}
\else
  \set sfx ''
\endif

-- ---------------------------------------------------------------- people (F-02: duplicate registrations merged)
CREATE TABLE IF NOT EXISTS dw.dim_person:sfx (
    -- No names or full birth date (data minimisation): no report needs them.
    person_key             int  CONSTRAINT dim_person_pkey:sfx PRIMARY KEY,   -- -1 = Unknown
    birth_year             int,
    sex                    text NOT NULL CONSTRAINT dim_person_sex_chk:sfx CHECK (sex IN ('F', 'M', 'U')),
    city                   text,
    region                 text,
    registered_at          date,
    registrations          int  NOT NULL,        -- clinical patient IDs merged into this person
    is_birth_date_suspect  boolean NOT NULL      -- born in the future, after registration, or before 1900 (F-11)
);

CREATE TABLE IF NOT EXISTS dw.map_patient_person:sfx (
    patient_id                  int  CONSTRAINT map_patient_person_pkey:sfx PRIMARY KEY,   -- clinical ID
    person_key                  int  NOT NULL CONSTRAINT map_patient_person_person_fkey:sfx
                                     REFERENCES dw.dim_person:sfx,
    match_rule                  text NOT NULL CONSTRAINT map_patient_person_rule_chk:sfx
                                     CHECK (match_rule IN ('single', 'merged_corroborated')),
    is_uncorroborated_namesake  boolean NOT NULL   -- same name + birth date as another ID, NOT merged
);

-- ---------------------------------------------------------------- central fact: one row per visit (ADR-001)
CREATE TABLE IF NOT EXISTS dw.fact_encounter:sfx (
    encounter_id                   int  CONSTRAINT fact_encounter_pkey:sfx PRIMARY KEY,
    patient_id                     int,   -- as recorded in the clinical system (traceability)
    provider_id                    int,   -- as recorded
    person_key                     int  NOT NULL CONSTRAINT fact_encounter_person_fkey:sfx     REFERENCES dw.dim_person:sfx,
    provider_key                   int  NOT NULL CONSTRAINT fact_encounter_provider_fkey:sfx   REFERENCES dw.dim_provider,
    specialty_key                  int  NOT NULL CONSTRAINT fact_encounter_specialty_fkey:sfx  REFERENCES dw.dim_specialty,
    department_key                 int  NOT NULL CONSTRAINT fact_encounter_department_fkey:sfx REFERENCES dw.dim_department,
    department_basis               text NOT NULL CONSTRAINT fact_encounter_dept_basis_chk:sfx
                                        CHECK (department_basis IN ('recorded', 'inferred', 'unknown')),
    visit_type                     text NOT NULL CONSTRAINT fact_encounter_visit_type_chk:sfx
                                        CHECK (visit_type IN ('outpatient', 'emergency', 'inpatient', 'unknown')),
    admission_date                 date,
    discharge_date                 date,
    admission_date_key             int  CONSTRAINT fact_encounter_adm_date_fkey:sfx REFERENCES dw.dim_date,
    discharge_date_key             int  CONSTRAINT fact_encounter_dis_date_fkey:sfx REFERENCES dw.dim_date,
    admission_source               text,
    discharge_disposition          text,
    length_of_stay_days            int,          -- NULL if open or discharged before admitted
    is_open_stay                   boolean NOT NULL,
    is_never_closed                boolean NOT NULL,   -- inpatient, open more than 30 days before the data ends (F-05)
    is_discharge_before_admission  boolean NOT NULL,   -- F-05
    is_empty_encounter             boolean NOT NULL,   -- no diagnosis, procedure or bill (F-06)
    is_specialty_mismatch          boolean NOT NULL,   -- visit specialty <> provider specialty (F-07)
    is_unknown_patient             boolean NOT NULL,   -- F-08
    is_unknown_provider            boolean NOT NULL,   -- F-08
    is_readmit_index               boolean NOT NULL,   -- default definition (inpatient, unplanned)
    is_readmitted_30d              boolean NOT NULL,
    is_readmit_index_literal       boolean NOT NULL,   -- brief as written
    is_readmitted_30d_literal      boolean NOT NULL
);
CREATE INDEX IF NOT EXISTS fact_encounter_person_adm_idx:sfx ON dw.fact_encounter:sfx (person_key, admission_date);
CREATE INDEX IF NOT EXISTS fact_encounter_spec_adm_idx:sfx   ON dw.fact_encounter:sfx (specialty_key, admission_date_key);

-- ---------------------------------------------------------------- link tables (ADR-002). Never sum money through these.
CREATE TABLE IF NOT EXISTS dw.bridge_encounter_diagnosis:sfx (
    encounter_id   int NOT NULL CONSTRAINT bridge_enc_dx_encounter_fkey:sfx REFERENCES dw.fact_encounter:sfx,
    diagnosis_key  int NOT NULL CONSTRAINT bridge_enc_dx_diagnosis_fkey:sfx REFERENCES dw.dim_diagnosis,
    is_primary     boolean NOT NULL,
    CONSTRAINT bridge_encounter_diagnosis_pkey:sfx PRIMARY KEY (encounter_id, diagnosis_key)
);
CREATE INDEX IF NOT EXISTS bridge_enc_dx_diagnosis_idx:sfx ON dw.bridge_encounter_diagnosis:sfx (diagnosis_key);

CREATE TABLE IF NOT EXISTS dw.bridge_encounter_procedure:sfx (
    encounter_id   int NOT NULL CONSTRAINT bridge_enc_px_encounter_fkey:sfx REFERENCES dw.fact_encounter:sfx,
    procedure_key  int NOT NULL CONSTRAINT bridge_enc_px_procedure_fkey:sfx REFERENCES dw.dim_procedure,
    CONSTRAINT bridge_encounter_procedure_pkey:sfx PRIMARY KEY (encounter_id, procedure_key)
);
CREATE INDEX IF NOT EXISTS bridge_enc_px_procedure_idx:sfx ON dw.bridge_encounter_procedure:sfx (procedure_key);

-- ---------------------------------------------------------------- bill lines (ADR-001)
CREATE TABLE IF NOT EXISTS dw.fact_billing:sfx (
    billing_id          int  CONSTRAINT fact_billing_pkey:sfx PRIMARY KEY,   -- kept copy of each distinct bill line
    encounter_id_src    int,              -- as recorded (orphans keep their unknown ID here)
    encounter_id        int  CONSTRAINT fact_billing_encounter_fkey:sfx REFERENCES dw.fact_encounter:sfx,  -- NULL if orphan
    person_key          int  NOT NULL CONSTRAINT fact_billing_person_fkey:sfx    REFERENCES dw.dim_person:sfx,
    specialty_key       int  NOT NULL CONSTRAINT fact_billing_specialty_fkey:sfx REFERENCES dw.dim_specialty,
    billed_date_key     int  CONSTRAINT fact_billing_billed_date_fkey:sfx REFERENCES dw.dim_date,
    payer_type          text,
    payment_status      text,
    charge_amount       numeric(12,2),
    paid_amount         numeric(12,2),
    duplicate_copies    int  NOT NULL,    -- identical copies of this line dropped (F-03)
    is_orphan           boolean NOT NULL, -- encounter does not exist (F-03)
    is_negative_charge  boolean NOT NULL,
    is_overpaid         boolean NOT NULL
);
CREATE INDEX IF NOT EXISTS fact_billing_encounter_idx:sfx ON dw.fact_billing:sfx (encounter_id);

-- ---------------------------------------------------------------- summaries: one per question (ADR-003). No foreign keys.
CREATE TABLE IF NOT EXISTS dw.agg_specialty_month:sfx (          -- Q1
    specialty_key     int  NOT NULL,
    visit_type        text NOT NULL,
    month_start       date NOT NULL,
    encounters        int  NOT NULL,
    distinct_people   int  NOT NULL,   -- valid at THIS level only: do not add across months
    empty_encounters  int  NOT NULL,   -- of which no diagnosis, procedure or bill (F-06)
    CONSTRAINT agg_specialty_month_pkey:sfx PRIMARY KEY (specialty_key, visit_type, month_start)
);

CREATE TABLE IF NOT EXISTS dw.agg_diagnosis_procedure_pair:sfx ( -- Q2
    diagnosis_key  int NOT NULL,
    procedure_key  int NOT NULL,
    encounters     int NOT NULL,       -- distinct encounters on which both were recorded
    -- Lift (F-12): times more often than chance. 1.0 = no link.
    -- lift = encounters x base_visits / (diagnosis_visits x procedure_visits)
    base_visits      int NOT NULL,     -- same value on every row
    diagnosis_visits int NOT NULL,     -- base visits carrying this diagnosis
    procedure_visits int NOT NULL,     -- base visits carrying this procedure
    lift             numeric(6,3) NOT NULL,
    -- Is the difference from chance real? expected = visits if matched at random; z = (actual - expected) /
    -- sqrt(expected). With 300 pairs tested, only |z| above about 3.8 is beyond chance (Bonferroni, 5 %).
    -- Read z at 1x only: cloned scale-up data multiplies z by the square root of the factor.
    expected_visits  numeric(10,1) NOT NULL,
    z_score          numeric(6,1)  NOT NULL,
    CONSTRAINT agg_diagnosis_procedure_pair_pkey:sfx PRIMARY KEY (diagnosis_key, procedure_key)
);

CREATE TABLE IF NOT EXISTS dw.agg_readmission_month:sfx (        -- Q3
    specialty_key          int  NOT NULL,
    month_start            date NOT NULL,   -- month of the index discharge
    index_stays            int  NOT NULL,   -- default definition
    readmissions           int  NOT NULL,
    index_stays_literal    int  NOT NULL,   -- brief as written
    readmissions_literal   int  NOT NULL,
    CONSTRAINT agg_readmission_month_pkey:sfx PRIMARY KEY (specialty_key, month_start)
);

CREATE TABLE IF NOT EXISTS dw.agg_revenue_month:sfx (            -- Q4
    specialty_key     int           NOT NULL,   -- -1 = Unknown (orphan bills)
    month_start       date          NOT NULL,   -- billing month
    billed            numeric(14,2) NOT NULL,
    collected         numeric(14,2) NOT NULL,
    written_off       numeric(14,2) NOT NULL,   -- unpaid part (charge - paid) of lines with status written_off
    negative_charges  numeric(14,2) NOT NULL,   -- included in billed, shown separately (F-03)
    bill_lines        int           NOT NULL,
    CONSTRAINT agg_revenue_month_pkey:sfx PRIMARY KEY (specialty_key, month_start)
);

\echo '== Rebuilt tables ready (suffix:' :'sfx' ')'
