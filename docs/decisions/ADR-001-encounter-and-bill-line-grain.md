# ADR-001: The central table holds one row per encounter, with bill lines in a second table that shares its dimensions

- **Status:** Accepted
- **Date:** 2026-12-02
- **Decision owner:** Samuel Twum

## Context

Three of the four questions (how busy each specialty is, readmissions, and the diagnosis-procedure pairs that sit inside a visit) are about **encounters**: who came, when, with what, and whether they came back. The fourth (where the money comes from) is about **bill lines**.

In the supplied extract (`docs/data_findings.md`, F-03):

- after exact duplicates are removed, every encounter has **zero or one** bill line;
- **311 bill lines (GH₵636,177.56) belong to no encounter at all**;
- **141 bill lines carry a negative charge** that reverses nothing.

The grain had to be chosen before any table was built, because the load logic and every report depend on it.

## Decision

`fact_encounter` holds one row per visit or admission recorded in the clinical system, with the patient (as a person), the provider and their department at the time, the specialty, visit type, dates and data-quality flags. `fact_billing` holds one row per distinct bill line. Both use the same date, specialty, patient and provider dimensions.

**What this grain cannot answer:** anything finer than a whole encounter, for example the time of day a diagnosis was entered or the order of procedures within a stay.

## Alternatives considered

### Alternative A: one table, one row per encounter, bill amounts on the encounter row

- **How it would work:** charged, paid and payment status copied onto each encounter row; one table answers volume, readmissions and revenue.
- **Why it is attractive:** one table, one load, simplest queries.
- **Why rejected:** the 311 bills with no encounter would need invented "unknown encounter" rows that then inflate visit counts unless every volume report remembers to exclude them; a negative charge disappears into a visit total; and the first time finance bills a long stay in parts (two bill lines on one visit) the central table has to be rebuilt.

### Alternative B: one row per encounter per diagnosis (or per diagnosis and procedure)

- **How it would work:** the central table at the finest clinical level, so the pairs question reads straight from it.
- **Why it is attractive:** no separate structure for diagnoses and procedures.
- **Why rejected:** every encounter appears several times, so encounter counts and revenue are multiplied by the number of diagnoses unless every query de-duplicates. Diagnoses and procedures are handled separately (ADR-002).

### Alternative C: monthly summaries only (one row per specialty per month)

- **How it would work:** store the answers, not the events.
- **Why it is attractive:** smallest and fastest.
- **Why rejected:** readmissions need each patient's sequence of stays, distinct patients cannot be added across months, and any new question below the monthly level would be unanswerable. Summaries are built **from** the encounter table instead (ADR-003).

## Consequences

- **What this buys:** money stays at its own grain, so no bill disappears and no fake visit appears; visits and revenue line up because they share dimensions; one encounter row per visit makes counts, distinct patients and readmission sequences straightforward.
- **What this costs:** a second fact table and a second load step (about 546,000 bill rows at the 4× scale, a few seconds to load).
- **What it costs the client if I am wrong:** if bills were always one per visit and never orphaned, the second table is a small amount of extra work with no benefit.
- **What would make me revisit this:** a requirement below the encounter level (for example ward-to-ward movements within a stay), which would need a finer fact table alongside this one.

## What this survives

- **"Bill long stays in parts":** several bill lines per encounter are already rows in `fact_billing`; no change.
- **"Revenue by payer" or "collected this month":** payer, paid amount and status are columns of `fact_billing`; a new query.
- **"Readmissions by hospital":** the department at the time of the encounter is on `fact_encounter`; a new query.
- **"Average length of stay by specialty":** admission and discharge dates are on `fact_encounter`; a new query.
- **Not survived without a new table:** anything that happens more than once inside an encounter and is not a diagnosis, procedure or bill line.
