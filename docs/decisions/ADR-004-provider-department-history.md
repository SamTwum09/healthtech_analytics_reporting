# ADR-004: Track provider departments as dated versions from now on, keep the department recorded on each visit, and label older visits as inferred or unknown

- **Status:** Accepted
- **Date:** 2026-12-02
- **Decision owner:** Samuel Twum

## Context

Compliance requires that reports about the past show the department a provider was in **at the time**, not today. The clinical system keeps only the current department (`providers.department_id`: "CURRENT department only. No history is kept."). Efua also asked for a plain answer on how much history can be recovered.

Evidence comes from `sql/02_diagnosis/d11_provider_history_recoverability.sql`, run on the supplied 1× extract on 2026-12-02. The output is in `evidence/recoverability_1x.txt`.

- **Visits from 2025-07-01 record their own department.** That is 81,254 visits (58.6%), and every one has a department. Visits before that date have none: 57,434 visits (41.4%).
- **What each provider's later visits show:**
  - 289 of 318 providers were seen in exactly one department after July 2025, and in every case it is their current department.
  - 29 providers were seen in two or more departments. 23 of these work in both at the same time; they did not simply move (`docs/data_findings.md`, F-10).
- **No provider has a visit before their hire date.**
- **92 visits before July 2025 point at provider IDs that do not exist** (F-08).

## Decision

**1. Department on the visit (option Y).**
- `fact_encounter` stores the department recorded on the visit wherever it exists. This is the most direct answer to "where was the provider at the time". It also handles the 23 providers who work in two departments without dropping either one.
- Each visit carries a label in `department_basis`: `recorded`, `inferred` or `unknown`.

**2. Visits before 2025-07-01 (option C).**
- **Inferred:** if the provider was seen in exactly one department after the upgrade, and the visit is on or after their hire date, that department is carried back and labelled `inferred`.
- **Unknown:** every other visit before July 2025 is labelled `unknown`. Today's department is never used as a silent fill-in.

**3. Provider history from now on (SCD Type 2).**
- `dim_provider` keeps one row per provider per period, with `valid_from`, `valid_to` and `is_current`.
- The first version starts at the hire date, carries the current department, and is marked `basis = 'inferred before 2025-07-01'`.
- Each nightly refresh (ADR-003) compares the clinical `providers` table with the current versions. When the department, specialty or active status has changed, it closes the old version and opens a new one.
- This table is **never rebuilt**. The history exists only here.

**4. Department reports always show the split** between recorded, inferred and unknown, so the reader can see how much of each figure rests on inference.

## How much history is recoverable

| Period | Visits | Share of all visits | Status | Confidence |
|---|---|---|---|---|
| From 2025-07-01 | 81,254 | 58.6% | **Recorded** on each visit | High: recorded at the time |
| Before 2025-07-01, provider seen in one department | 52,035 | 37.5% | **Inferred** | Medium: see back-test |
| Before 2025-07-01, provider in two or more departments | 5,307 | 3.8% | **Unknown** | Not guessed |
| Before 2025-07-01, unknown provider ID | 92 | 0.1% | **Unknown** | Cannot be attached to any provider |
| Department moves before 2025-07-01 | n/a | n/a | **Lost** | No source records them |

**Back-test (d11d–f).** I hid all departments recorded before 2026, inferred July–December 2025 from 2026 data only using the same rule, and compared the result with what was actually recorded:

- The rule inferred a department for 32,783 of 34,811 visits. **32,208 were correct (98.25%)** and 570 were wrong. It declined to guess for 2,033 visits (5.8%).
- Simply using today's department would have been correct for 92.69% of the same visits, with no warning on the wrong ones.

**Why confidence is medium, not high.**
- The back-test covers a six-month gap. The real gap before July 2025 is about ten months, so accuracy there is probably somewhat lower, and it cannot be tested directly.
- For the 289 single-department providers, the inferred department is the same as today's. The rule therefore cannot reveal moves made before July 2025. Its value is that it refuses to guess for the 29 providers who work in two places, and that it labels every guess.

**Plain answer for Efua:** partially recoverable. About three in five visits have their department recorded. About two in five carry a well-tested inferred department. About 4% stay unknown. Any move a provider made before July 2025 is lost.

## Alternatives considered

### Option A: fill the past with today's department

- **How it would work:** every visit, past and present, joins to the provider's current department in the clinical system.
- **Why it is attractive:** it needs no extra columns or labels, and it is what reports do today.
- **Why rejected:** it is the behaviour compliance flagged. It is wrong for 7.3% of visits in the back-test, and nothing tells the reader which ones.

### Option B: mark every visit before July 2025 as unknown

- **How it would work:** visits from July 2025 use the department recorded on the visit; every earlier visit is labelled "department not recorded".
- **Why it is attractive:** it is fully honest.
- **Why rejected:** ten months of department reports would show 41% of visits as Unknown. The evidence supports a labelled, tested inference for most of them.

### Option X: one department per provider version

- **How it would work:** each provider version holds exactly one department, and a visit takes its department only from the version valid on its admission date.
- **Why it is attractive:** it is a textbook Type 2 dimension, and the fact table joins straight to it.
- **Why rejected:** the 23 providers who work in two departments at once would lose one department. Visits in the second department would be reported under the wrong one.

## Consequences

- **What this buys:**
  - Department reports for any period show where care happened and how sure the figure is (recorded 58.6 % / inferred 37.5 % / unknown 3.9 % of visits).
  - From the first refresh onward, every department change is kept with its dates. This is proven on a throwaway copy: a move closed one version and opened another, a same-day second move corrected the open version, and the provider's 434 past visits kept their departments (`evidence/refresh_tests/history_test.txt`).
- **What this costs:**
  - Two related ideas to explain: the department on the visit, and the provider's assigned department.
  - Department reports carry a basis column.
  - The provider history table must be backed up separately, because it cannot be rebuilt from the source.
  - Must stay true: one current version per provider, and no overlaps or gaps. The database enforces both, with a unique index and an exclusion constraint. The refresh never deletes history.
- **What it costs the client if I am wrong:**
  - The inferred departments (37.5 % of visits, all before July 2025) are wrong for roughly 2 % of the visits they cover, if the back-test's 98.25 % holds over the longer gap. A department's figures for late 2024 or early 2025 could be off by that much.
  - A compliance audit that requires recorded rather than inferred history for that period would find it does not exist.
- **What would make me revisit this:**
  - Another source of historical assignments, such as HR or rota records, which could replace inferred versions with recorded ones.
  - A requirement to attribute a visit to more than one department.

## What this survives

- **A provider moving tomorrow:** the next refresh closes the old version and opens a new one; older visits keep their recorded department.
- **A provider working in a third department:** it is recorded on the visits, and nothing is dropped.
- **The clinical system adding department history later:** it can be loaded as `recorded` versions that replace `inferred` ones, without changing the reports.
- **A refresh that fails mid-way:** the transaction rolls back and the stored history is untouched (ADR-003).
- **Someone asking "how sure are you about March 2025?":** the basis column and this ADR's back-test give the answer.
