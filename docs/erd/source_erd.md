# Source ERD — HealthTech clinical system (`clinical` schema)

Drawn from `schema.sql`. Crow's Foot notation.

**Every line is dashed** because the database declares **no foreign keys**: each relationship is implied by column names and by the application, and nothing enforces it. A dashed line is a claim about the data that I test with a query; the measured result is written in the table below the diagram.

```mermaid
erDiagram
    SPECIALTIES ||..o{ PROVIDERS   : "is the specialty of"
    DEPARTMENTS ||..o{ PROVIDERS   : "is the CURRENT department of"
    PATIENTS    ||..o{ ENCOUNTERS  : "has"
    PROVIDERS   ||..o{ ENCOUNTERS  : "handles"
    SPECIALTIES |o..o{ ENCOUNTERS  : "copied onto (front end)"
    DEPARTMENTS |o..o{ ENCOUNTERS  : "recorded on (after upgrade only)"
    ENCOUNTERS  ||..o{ DIAGNOSES   : "has"
    ENCOUNTERS  ||..o{ PROCEDURES  : "has"
    ENCOUNTERS  ||..o{ BILLING     : "is billed by"
    PROVIDERS   |o..o{ PROCEDURES  : "performs"

    SPECIALTIES {
        int  specialty_id PK
        text specialty_name
    }
    DEPARTMENTS {
        int  department_id PK
        text department_name
        int  hospital_id
        text hospital_name "repeated on every row"
    }
    PROVIDERS {
        int  provider_id PK
        text full_name
        int  specialty_id "no FK"
        int  department_id "no FK; current only"
        text npi "not declared unique"
        bool active
        date hired_at
    }
    PATIENTS {
        int  patient_id PK
        text first_name
        text last_name
        date date_of_birth
        text sex "free text"
        text city
        text region
        date registered_at
    }
    ENCOUNTERS {
        int  encounter_id PK
        int  patient_id "no FK"
        int  provider_id "no FK"
        int  department_id "no FK; empty before upgrade"
        text visit_type "free text"
        date admission_date
        date discharge_date "empty if never closed"
        text admission_source
        text discharge_disposition
        int  specialty_id "no FK; denormalised copy"
    }
    DIAGNOSES {
        int  diagnosis_id PK
        int  encounter_id "no FK"
        text icd10_code "hand-entered"
        text icd10_description
        bool is_primary
        date diagnosed_at
    }
    PROCEDURES {
        int  procedure_id PK
        int  encounter_id "no FK"
        text cpt_code
        text cpt_description
        date performed_at
        int  provider_id "no FK"
    }
    BILLING {
        int     billing_id PK
        int     encounter_id "no FK"
        numeric charge_amount
        text    payer_type
        date    billed_at
        numeric paid_amount
        text    payment_status
    }
```

## Read aloud

- A **patient** has zero or more **encounters**; each encounter belongs to one patient.
- A **provider** handles zero or more encounters; each encounter is handled by one provider.
- A provider has one **specialty** and one **current department**; history is not stored.
- An encounter carries its own **copy of a specialty** (written by the front end), and, only after a system upgrade, the **department** where it happened.
- An encounter has zero or more **diagnoses**, zero or more **procedures** and zero or more **bill lines**.
- A procedure is performed by a provider, who may differ from the encounter's provider.
- A **department** is one specialty's unit at one of three hospitals.

## What each line claims, and how it is tested

Measured on the supplied 1× extract, 2026-12-02 (`sql/02_diagnosis/d01_references.sql`, `d02_specialty.sql`; output in `evidence/diagnosis_1x.txt`). Details and treatment in `docs/data_findings.md`.

| Line | Claim | Test | Measured |
|---|---|---|---|
| patients → encounters | every encounter's patient exists | encounters whose `patient_id` has no match in patients | **95** of 138,688 (IDs 999000–999996) |
| providers → encounters | every encounter's provider exists | encounters whose `provider_id` has no match | **240** of 138,688 (IDs 9001–9995) |
| specialties → encounters | the copied specialty exists and agrees with the provider's | missing, unmatched, and disagreeing `specialty_id` | 0 missing, 0 unmatched; **1,397** (1.01 %) disagree with the provider's specialty |
| departments → encounters | after the upgrade, the department exists | unmatched `department_id`; date the column starts being filled | 0 unmatched; empty on 57,434 = every admission before 2025-07-01 |
| encounters → diagnoses | every diagnosis's encounter exists | diagnoses whose `encounter_id` has no match | 0 of 255,612 |
| encounters → procedures | every procedure's encounter exists | procedures whose `encounter_id` has no match | 0 of 126,377 |
| encounters → billing | every bill's encounter exists | bills whose `encounter_id` has no match (rows and money) | **311** of 136,612, GH₵636,177.56 |
| specialties / departments → providers | every provider's specialty and department exist | unmatched `specialty_id`, `department_id` | 0 of 318 for both |
| providers → procedures | every procedure's provider exists | unmatched `procedure.provider_id` | 0 of 126,377 |
