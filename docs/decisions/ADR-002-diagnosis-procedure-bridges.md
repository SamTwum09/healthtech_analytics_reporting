# ADR-002: Diagnoses and procedures sit in two link tables at encounter level, with cleaned codes and a small pre-computed pair summary

- **Status:** Accepted
- **Date:** 2026-12-02
- **Decision owner:** Samuel Twum

## Context

Question 2 asks which conditions and treatments go together across the network. One encounter can carry several diagnoses and several procedures, so diagnoses and procedures are each in a many-to-many relationship with encounters. They cannot sit on the one-row-per-encounter central table (ADR-001).

What the extract shows (`docs/data_findings.md`):

- **The clinical system never records which procedure treated which diagnosis.** So "go together" can only mean "recorded on the same encounter". A heart-failure admission that also had a routine blood test pairs the two. This is a limit of the source, stated in the client memo.
- **F-04:** 17 diagnosis codes appear both dotted and undotted (e.g. `D57.1` / `D571`), on 15,114 rows. Taken as typed, they produce 555 pairs. Written one way, those become 300 pairs, and the ranking order changes.
- **F-09:** 2,100 diagnosis codes are repeated on the same encounter. Counted as they stand, they would inflate pair counts.
- **Baseline (`evidence/baseline/x4/q2_diagnosis_procedure_pairs_plan.txt`):** at 4× scale, pairing every diagnosis with every procedure on the same encounter produced 948,072 rows. These were sorted on disk and collapsed to 555 pairs. That is the slowest of the four questions: 3.7 s median warm at 4×, 15.2 s at 12×.

## Decision

- **`bridge_encounter_diagnosis`:** one row per encounter per distinct cleaned diagnosis code. Codes are normalised to the dotted form and repeats removed. The `is_primary` flag is kept for reference.
- **`bridge_encounter_procedure`:** one row per encounter per distinct procedure code.
- **`dim_diagnosis` and `dim_procedure`:** the code lists. The spelling as typed is mapped to one cleaned code.
- **`agg_diagnosis_procedure_pair`:** the pre-computed answer to Q2. One row per (diagnosis, procedure) pair, holding the number of distinct encounters on which both appear. All diagnoses count, not only the primary one (my choice). It is rebuilt on every refresh (ADR-003).
- **Rule:** money is never summed through a link table. Revenue always comes from `fact_billing`. A test proves that revenue joined through the bridge, counted once per encounter, equals revenue from the fact table.

## Alternatives considered

### Alternative 1: primary diagnosis only, stored on the encounter row

- **How it would work:** each encounter keeps one diagnosis, which is paired with its procedures.
- **Why it is attractive:** there are no extra tables.
- **Why rejected:** it drops every secondary diagnosis. 1,515 encounters have 2–3 diagnoses marked primary, so even choosing "the one" is ambiguous. It answers a different question from the one asked.

### Alternative 2: a stored pair table (one row per encounter × diagnosis × procedure)

- **How it would work:** the pairs are worked out once at load time; Q2 is a single group-by.
- **Why it is attractive:** the Q2 query is simple.
- **Why rejected:** it is the fastest-growing thing I could store (about 950k rows at 4×, about 2.8M at 12×). It serves only Q2. It invites someone to attach money to it, which would multiply revenue. The small summary gives the same answer from about 300 rows.

## Consequences

- **What this buys:**
  - Q2 reads a 300-row summary instead of a join that builds about 950,000 rows at 4×. Measured: 3,738.9 ms → 2.0 ms at 4×, 15,199.0 ms → 1.8 ms at 12× (median warm, `docs/measurement_report.md`).
  - Code cleaning happens once, in one place.
  - New clinical questions ("top procedures for diabetes patients") use the link tables without a rebuild.
- **What this costs:**
  - Two link tables and one summary to load and refresh. At 12× the link tables and bills are the largest refresh step (108 s).
  - One rule everybody must know: money is never summed through a link table. Reconciliation check R11 proves revenue through the bridge, once per visit, equals the fact table. A naive sum through the diagnosis bridge would report GH₵494.2M instead of GH₵263.8M at 1× (+87 %).
  - Must stay true: one row per visit per cleaned code (enforced by the primary key), and the pair summary is rebuilt in the same refresh as the link tables.
- **What it costs the client if I am wrong:**
  - If leadership reads "go together" as "this procedure treated this diagnosis", they will over-interpret pairs such as heart failure with a routine test. The source records no such link; the memo says so.
  - If the cleaning rule ever merged two genuinely different codes, a pair count would be inflated. On this extract it maps 37 spellings to exactly 20 codes, matching the diagnosis.
- **What would make me revisit this:** the clinical system starting to record which procedure treated which diagnosis (a finer link table could sit alongside), or a need for timing or order within a stay.

## What this survives

- **A new code spelling** (e.g. lower case, extra spaces): it is added to the code mapping, and the bridges and summary pick it up on the next refresh. No query changes.
- **A request for "primary diagnosis only":** a filter on `is_primary` in the bridge, then a new summary or a direct query. No redesign.
- **Growth to 12× and beyond:** the summary stays at about the number of distinct code pairs (300 today). Only the refresh cost grows with the data.
- **The source starting to record which procedure treated which diagnosis:** a new link table at that finer grain could be added beside these. The existing tables would not change.
