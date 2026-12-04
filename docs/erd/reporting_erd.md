# Reporting ERD: `reporting` database (v1.1)

This is the design agreed in ADR-001 to ADR-006 and in the definitions recorded on 2026-12-02. It uses Crow's Foot notation.

**Solid lines are declared foreign keys.** Unlike the clinical source, every relationship inside the reporting layer is enforced by the database. "Unknown" members (key `-1`) mean that no foreign key is ever empty. A record whose patient, provider, specialty or encounter cannot be found points at the Unknown member, and a flag says why.

The diagram has three groups of tables:

- **Dimensions:** who, what, where and when.
- **Facts and link tables:** what happened.
- **Summaries:** one per leadership question. They are rebuilt from the facts every night, so they have no foreign keys. They are listed separately below the diagram.

```mermaid
erDiagram
    DIM_PERSON      ||--o{ MAP_PATIENT_PERSON : "groups registrations of"
    DIM_PERSON      ||--o{ FACT_ENCOUNTER     : "is the patient on"
    DIM_PROVIDER    ||--o{ FACT_ENCOUNTER     : "version valid at admission"
    DIM_SPECIALTY   ||--o{ FACT_ENCOUNTER     : "recorded on the visit"
    DIM_DEPARTMENT  ||--o{ FACT_ENCOUNTER     : "recorded or inferred"
    DIM_DEPARTMENT  ||--o{ DIM_PROVIDER       : "assigned (per version)"
    DIM_SPECIALTY   ||--o{ DIM_PROVIDER       : "of (per version)"
    DIM_DATE        ||--o{ FACT_ENCOUNTER     : "admission / discharge"
    FACT_ENCOUNTER  ||--o{ BRIDGE_ENCOUNTER_DIAGNOSIS : "has"
    DIM_DIAGNOSIS   ||--o{ BRIDGE_ENCOUNTER_DIAGNOSIS : "coded as"
    FACT_ENCOUNTER  ||--o{ BRIDGE_ENCOUNTER_PROCEDURE : "has"
    DIM_PROCEDURE   ||--o{ BRIDGE_ENCOUNTER_PROCEDURE : "coded as"
    FACT_ENCOUNTER  ||--o{ FACT_BILLING       : "is billed by"
    DIM_SPECIALTY   ||--o{ FACT_BILLING       : "of the billed visit"
    DIM_PERSON      ||--o{ FACT_BILLING       : "billed to"
    DIM_DATE        ||--o{ FACT_BILLING       : "billed on"

    DIM_DATE {
        int  date_key PK "yyyymmdd"
        date calendar_date
        date month_start
        int  year
        int  month
    }
    DIM_PERSON {
        int  person_key PK "-1 = Unknown"
        int  birth_year "year only: no names or full birth date (data minimisation)"
        text sex "standardised: F, M, U"
        text city
        text region
        date registered_at "on the kept record"
        int  registrations "how many patient IDs merged"
        bool is_birth_date_suspect "future, after registration, before 1900"
    }
    MAP_PATIENT_PERSON {
        int  patient_id PK "clinical ID"
        int  person_key FK
        text match_rule "single | name+DOB+city+region+registered"
        bool is_uncorroborated_namesake "same name+DOB, not merged"
    }
    DIM_PROVIDER {
        int  provider_key PK "one row per version; -1 = Unknown"
        int  provider_id "clinical ID"
        text full_name
        text npi
        int  specialty_key FK
        int  department_key FK "assigned department"
        bool active
        date hired_at
        date valid_from
        date valid_to "9999-12-31 if current"
        bool is_current
        text history_basis "inferred before 2025-07-01 | observed"
        bigint created_run_id "refresh run that opened this version"
        bigint closed_run_id "refresh run that closed it; null if current"
    }
    DIM_SPECIALTY {
        int  specialty_key PK "-1 = Unknown"
        int  specialty_id
        text specialty_name
    }
    DIM_DEPARTMENT {
        int  department_key PK "-1 = Unknown"
        int  department_id
        text department_name
        int  hospital_id
        text hospital_name
    }
    DIM_DIAGNOSIS {
        int  diagnosis_key PK
        text icd10_code "cleaned, dotted form"
        text icd10_description
    }
    DIM_PROCEDURE {
        int  procedure_key PK
        text cpt_code
        text cpt_description
    }
    FACT_ENCOUNTER {
        int  encounter_id PK "clinical ID (one row per visit)"
        int  patient_id "as recorded (traceability)"
        int  provider_id "as recorded (traceability)"
        int  person_key FK
        int  provider_key FK "version valid at admission"
        int  specialty_key FK "specialty recorded on the visit"
        int  department_key FK
        text department_basis "recorded | inferred | unknown"
        text visit_type "outpatient | emergency | inpatient"
        date admission_date
        date discharge_date "null if open"
        int  admission_date_key FK
        int  discharge_date_key FK "null if open"
        text admission_source
        text discharge_disposition
        int  length_of_stay_days "null if open or impossible"
        bool is_open_stay
        bool is_never_closed "inpatient, open > 30 days"
        bool is_discharge_before_admission
        bool is_empty_encounter "no diagnosis, procedure or bill"
        bool is_specialty_mismatch "visit vs provider specialty"
        bool is_unknown_patient
        bool is_unknown_provider
        bool is_readmit_index "default definition"
        bool is_readmitted_30d "default definition"
        bool is_readmit_index_literal "brief as written"
        bool is_readmitted_30d_literal
    }
    BRIDGE_ENCOUNTER_DIAGNOSIS {
        int  encounter_id PK,FK
        int  diagnosis_key PK,FK
        bool is_primary
    }
    BRIDGE_ENCOUNTER_PROCEDURE {
        int  encounter_id PK,FK
        int  procedure_key PK,FK
    }
    FACT_BILLING {
        int     billing_id PK "kept copy of each distinct bill line"
        int     encounter_id_src "as recorded"
        int     encounter_id FK "null if orphan"
        int     person_key FK
        int     specialty_key FK "-1 for orphan bills"
        int     billed_date_key FK
        text    payer_type
        text    payment_status
        numeric charge_amount
        numeric paid_amount
        int     duplicate_copies "identical copies dropped"
        bool    is_orphan
        bool    is_negative_charge
        bool    is_overpaid
    }
```

## Summary tables (one per question; rebuilt every night; no foreign keys)

| Table | One row = | Columns |
|---|---|---|
| `agg_specialty_month` (Q1) | specialty × visit type × month | encounters, distinct people, of which empty encounters |
| `agg_diagnosis_procedure_pair` (Q2) | diagnosis × procedure | distinct encounters with both; lift against chance, with the three counts it is computed from (F-12) |
| `agg_readmission_month` (Q3) | specialty × month of index discharge | index stays, readmissions (default); index stays, readmissions (literal) |
| `agg_revenue_month` (Q4) | specialty × billing month | billed, collected, written off, negative charges, bill lines |

## Operational tables

| Table | Purpose |
|---|---|
| `etl_refresh_log` | One row per refresh run: start, end, outcome (`succeeded`, `skipped`, `failed`), row counts and error text (ADR-003, ADR-006) |
| `src.*` (foreign tables) | Read-only view of the clinical tables through `postgres_fdw` (ADR-005). Only the refresh uses them |

## Persistent vs rebuilt tables

- **Persistent:** created once and kept. These are `dim_provider` (history), `dim_date`, `dim_specialty`, `dim_department`, `dim_diagnosis`, `dim_procedure` and `etl.refresh_log`. The nightly refresh only adds rows or corrects names. File: `sql/03_reporting/02_ddl_persistent.sql`.
- **Rebuilt:** built every night as `__new` copies and swapped in (ADR-006). These are `dim_person`, `map_patient_person`, both facts, both link tables and the four summaries. File: `sql/03_reporting/03_ddl_rebuilt.sql`.

**v1.1 change (2026-12-02):** added four traceability columns: `fact_encounter.patient_id`, `provider_id`, `admission_date` and `discharge_date`, and `fact_billing.encounter_id_src`. Each row can now be traced back to the clinical record it came from. No table or relationship changed.

## Reading the diagram

- **One row of `fact_encounter` is one visit** (ADR-001). Bills are in `fact_billing` and are **never** summed through the link tables (ADR-002).
- **`dim_provider` is the only table with history** (ADR-004). A visit joins to the provider version that was valid on its admission date. The department on the visit comes from the visit itself when it was recorded, and `department_basis` says how sure we are.
- **Patients become people:** `map_patient_person` merges the 424 corroborated duplicate pairs: same name ignoring case and spacing, same date of birth, and the same city, region and registration date (F-02). The other 40 same-name, same-birth-date pairs stay separate and are flagged. Distinct-patient counts and readmissions are counted per person.
