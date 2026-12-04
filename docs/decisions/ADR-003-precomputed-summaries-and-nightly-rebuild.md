# ADR-003: One small summary table per leadership question, rebuilt with the star schema in a single nightly transaction

- **Status:** Accepted
- **Date:** 2026-12-02
- **Decision owner:** Samuel Twum

## Context

Efua needs the four answers fast enough to pull up during a meeting. She also wants them refreshed on a documented schedule that more than one analyst can run.

The baseline (`docs/measurement_report.md`, `evidence/baseline/`) measured the clinical schema as it stands. Each question reads every row of its tables and spills to disk. Times grow faster than the data: Q1 grew 4.9×, Q2 4.1×, Q3 3.6× and Q4 4.1× when the data grew 3×. Median warm runs at 12× were 6.4 s, 15.2 s, 5.0 s and 5.0 s.

Two facts about the source shape this decision:

- **The source has no "last changed" column.** `schema.sql` has only business dates: `hired_at`, `registered_at`, `diagnosed_at`, `performed_at`, `billed_at`. Nothing records when a row was inserted or corrected, so a refresh cannot ask "what changed since yesterday?"
- **Distinct patients do not add up.** A patient seen in January and again in February counts once in each month but only once in the quarter. A summary of distinct patients is correct only at the level it was computed at.

## Decision

**What is pre-computed.** The star schema (ADR-001, ADR-002) is the base. On top of it sit four summary tables, one per question:

| Table | One row = | Holds |
|---|---|---|
| `agg_specialty_month` (Q1) | specialty × visit type × month | encounters, distinct people |
| `agg_diagnosis_procedure_pair` (Q2) | diagnosis × procedure | distinct encounters with both |
| `agg_readmission_month` (Q3) | specialty × month of index discharge | index stays, readmissions (the rate is calculated from these two counts, never averaged) |
| `agg_revenue_month` (Q4) | specialty × month | charged, paid, written off, bill lines |

The summaries are plain tables built by the refresh script, not materialized views. They are rebuilt in the same transaction as the tables underneath them, so a summary can never describe different data.

**How it refreshes.**

- Every night outside business hours (proposed 02:00, to be confirmed with the DBA), the facts, link tables and summaries are rebuilt from the clinical source.
- The rebuild runs in **one transaction**, so readers see either the previous night's data or the new data, never a mix.
- A lock lets only one refresh run at a time (ADR-006).
- Each run writes its start and end time, row counts and outcome to a refresh log table, so anyone can check when the data was last refreshed.

**The exception: provider department history (SCD2) is never rebuilt.** The source keeps only each provider's current department, so the history exists only in the reporting layer. Each run compares today's snapshot with the stored history and adds a new version when something has changed (ADR-004).

## Alternatives considered

### Alternative A: star schema only, no summaries

- **How it would work:** facts and dimensions with indexes; each report adds up the fact rows when it runs.
- **Why it is attractive:** there are fewer tables to maintain, and the star schema is already clean and correct.
- **Why rejected:** Q1 and Q4 would still read 550k (4×) to 1.6M (12×) rows each time they run, so report time keeps growing with the data. The brief asks for answers that hold at next year's scale and beyond.

### Alternative C: summaries only, no star schema

- **How it would work:** the refresh computes the four answers straight from the clinical source.
- **Why it is attractive:** it is the fastest possible way to read the answers.
- **Why rejected:** every new question goes back to the clinical database, and the cleaning logic is hidden inside four queries. That is the opaque, one-analyst setup Efua rejected from the previous contractor.

### Refresh alternative: incremental (new rows only)

- **How it would work:** each night, load only encounters admitted after the last load date.
- **Why it is attractive:** each run reads less, so it is faster.
- **Why rejected:** without a "last changed" column, a correction to an old record (a re-coded diagnosis, an adjusted bill) is never picked up. The money report would drift from the source without anyone noticing.

## Consequences

- **What this buys:**
  - Each report reads 289–864 rows, so its speed does not grow with the data. Measured median warm times are 0.6–2.1 ms at both 4× and 12× in the final runs (0.5–4.6 ms in earlier runs), against 1.2–15.2 s before (`docs/measurement_report.md`).
  - The star schema answers new questions without touching the clinical database. Tested with one (Q5: inpatient stays and length of stay by hospital, department and month): about 0.5 s at 4×, but 3 to 7 s at 12× across runs, over the 2-second target, because it reads every visit and sorts on disk. New questions are therefore fast enough for analysis, not guaranteed fast enough for a meeting at next year's size.
  - Corrections in the source always come through on the next refresh.
- **What this costs:**
  - A nightly rebuild whose time grows with the data. Measured with the final code: 58 s to 1 min 24 s at 4× and 4 min 14 s to 4 min 24 s at 12× (three runs each). An earlier version took 3 min 33 s to 6 min 34 s at 12×, depending on the laptop's load; plan on the slowest.
  - Data is as fresh as last night, not live.
  - Distinct-people figures are valid only at specialty × visit type × month, not summed into quarters.
  - Must stay true: summaries are rebuilt in the same transaction as the facts, provider history is never truncated, and every run is logged (`etl.refresh_log`, with step times in `etl.refresh_step`).
- **What it costs the client if I am wrong:**
  - If leadership needs same-day figures (for example, during an outbreak), last night's data is too old.
  - If someone adds quarterly distinct-patient figures by summing months, patients are over-counted. The report text and column comment say so.
- **What would make me revisit this:**
  - The refresh outgrowing the nightly window. At today's growth it is far inside it.
  - A need for intraday data.
  - A new question becoming a regular meeting question: it then gets its own summary table, as Q1–Q4 did.
  - The clinical system gaining a "last changed" column or change capture, which would allow incremental loading.

## What this survives

- **20% yearly growth:** summary sizes depend on the number of specialties, months and codes, not on the number of encounters. Only the nightly rebuild time grows, and it is measured at 3× the default scale.
- **Corrections to old records:** a full rebuild picks them up automatically.
- **A failed refresh:** the transaction rolls back, readers keep the previous night's data, and the failure is recorded in the refresh log.
- **Rebuild outgrowing the nightly window:** move to incremental loading once the clinical system adds a "last changed" column or change capture. The summaries and reports would not change.
- **A new leadership question:** answered from the star schema first; a summary is added only if it is too slow.
