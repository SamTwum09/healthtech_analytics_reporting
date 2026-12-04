# Data findings — HealthTech Analytics

> Every figure below was measured on the **supplied 1× clinical extract**, loaded unchanged into PostgreSQL 16.15 (1 CPU, 1 GB). Checks: `sql/02_diagnosis/d01`–`d09`. Raw output: `evidence/diagnosis_1x.txt` and `evidence/diagnosis_effects_1x.txt` (2026-12-02).
> Scaled copies (4×, 12×) were used for timings only: my scale-up script inflates one name-matching rate, so findings are never counted on scaled data (see `scale_up.py`).
> "What I did about it" describes the treatment as built in the reporting layer, verified on the supplied 1× extract by `sql/03_reporting/05_reconcile.sql` (checks R1–R11, `evidence/layer_reconcile_first_load_1x.txt`) and held at 4× and 12× (`evidence/layer/`).

## Summary

The extract holds 40,520 patients, 318 providers, 138,688 encounters (September 2024 to August 2026), 255,612 diagnoses, 126,377 procedures and 136,612 bill lines. It is not "fine". Thirteen problems were found and ranked by the risk they pose to the four answers leadership needs. Nine more things looked wrong but are not.

Four matter most:

1. **The readmission rate, computed exactly as defined, is about four times too high:** 25.0 % against 6.0 % once clinic follow-ups, deaths, transfers, planned returns, same-day moves and the not-yet-observable last 30 days are handled. Each of those is a definition choice that Dr Mensah must make before the penalty is calculated.
2. **The same people are registered twice:** 463 extra patient IDs, most created in one block, almost all agreeing on city, region and registration date.
3. **Revenue cannot be read off the bills as they stand:** GH₵636,178 of bills point at visits that do not exist and vanish from a naive total; GH₵872,821 is billed twice; and the definition of "revenue" moves the answer by 31 % (only 69 % of what is billed is collected), far more than any data error. The payment status on half the bills contradicts the amount paid (F-13), which on first reading made the written-off figure look three times its real size.
4. **The "what goes together" list is mostly chance:** all 300 possible diagnosis-procedure pairs occur in similar numbers, and 288 of them within 10 % of what chance alone would produce. Only breast cancer with chemotherapy is a strong pairing. A ranking by count would put clinically meaningless pairs in front of leadership.

The source's structure explains most of this: no relationship between tables is enforced, most columns accept anything, and one key fact (specialty) is stored twice.

All thirteen are treated in the reporting layer without changing the clinical database. Nothing is silently dropped: every record is kept, and each problem is a flag that can be counted. The reconciliation check confirms that every visit, patient and cent is accounted for (`evidence/layer_reconcile_first_load_1x.txt`). With duplicate registrations merged, the default readmission rate is **6.05 %**, against the brief's literal **25.04 %**.

## Reconciliation

| Stage | Rows | Delta | Reason |
|---|---|---|---|
| Encounters in the extract | 138,688 | | |
| … with a patient that exists | 138,593 | −95 | patient IDs 999000–999996 are not in `patients` (F-08) |
| … with a provider that exists | 138,448 | −240 | provider IDs 9001–9995 are not in `providers` (F-08) |
| … with at least one bill, diagnosis or procedure | 135,882 | −2,806 | encounters with nothing attached (F-06) |
| Encounters with a discharge date | 138,123 | −565 | open stays (F-05) |
| Bill lines in the extract | 136,612 | | |
| … whose encounter exists (reach a naive revenue total) | 136,301 | −311 | encounter IDs 2,000,451–2,099,463 do not exist; GH₵636,177.56 (F-03) |
| … after removing exact duplicates | 135,882 | −419 | 419 duplicate lines on existing encounters (420 duplicate groups in all, one on a missing encounter); GH₵872,820.60 (F-03) |
| Diagnosis rows | 255,612 | | |
| … distinct code per encounter (code spellings unified) | 253,512 | −2,100 | the same code recorded twice on one encounter (F-09) |

## Findings, ranked by risk

Ranking criterion: risk to the decisions leadership will take from the four answers. Money and the readmission penalty first, then the number of questions affected, then how silently the problem fails.

### F-01: The readmission definition, as written, overstates the rate about four times — Severity: Critical

- **What it is:** "A discharge followed by a new encounter for the same patient within 30 days" counts every outpatient visit as a discharge, any later visit (including a routine clinic follow-up) as a readmission, and makes no allowance for deaths, transfers, planned returns, same-day moves between units, open stays, or discharges too recent to judge.
- **How I detected it:** `d05_stays.sql` (stay dates by visit type, dispositions, overlaps, what follows a discharge within 30 days, data window); `d09_effects.sql` closes one hole at a time and recomputes the rate.
- **Scale:** 80,676 outpatient visits (80,574 same-day) count as "discharges". Discharge dispositions include 2,690 deaths (`expired`), 8,206 transfers and 4,961 `planned_readmission`. 1,439 encounters start before the patient's previous stay ended, and 1,451 on the same day. 5,611 discharges fall in the last 30 days of the data.
- **Effect on the client's number:** network readmission rate under each definition:

  | Step (each keeps the previous) | Index discharges | Readmissions | Rate |
  |---|---|---|---|
  | Brief as written | 138,123 | 34,589 | **25.04 %** |
  | Index = inpatient stays only | 29,020 | 9,115 | 31.41 % |
  | Return must be inpatient or emergency | 29,020 | 4,091 | 14.10 % |
  | Exclude index stays ending in death or transfer | 26,733 | 3,812 | 14.26 % |
  | Return must start after the discharge day | 26,733 | 3,506 | 13.11 % |
  | Return must be an inpatient stay | 26,733 | 2,169 | 8.11 % |
  | Exclude stays discharged as `planned_readmission` | 25,006 | 1,461 | 5.84 % |
  | Exclude discharges in the last 30 days of data | 23,984 | 1,431 | **5.97 %** |

  The largest single moves are "a clinic follow-up is not a readmission" and "planned returns do not count".
- **What I did about it:** Every visit in the reporting layer carries both definitions' flags (`sql/03_reporting/refresh/50_fact_encounter.sql`), and the Q3 report shows them side by side (`sql/04_reports/q3_readmissions.sql`). The **default** is the agreed one: inpatient index stays; an inpatient return after the discharge day and within 30 days; deaths, transfers and planned returns excluded; the last 30 days of data dropped; matched on the **person**, with duplicate registrations merged (F-02). Result: **6.05 %** (1,448 of 23,931 stays at 1×). The brief's literal figure, **25.04 %**, is reproduced exactly beside it (reconciliation R8). From the diagnosis's 5.97 %: removing 34 impossible stays and 19 unknown patients leaves 5.97 %; matching on the person finds **19 more readmissions** that were split across two registrations, giving 6.05 %. The ranking changes with the definition: literal → Oncology highest (27.80 %); default → General Surgery (6.75 %), Orthopaedics (6.72 %), then Oncology (6.39 %). The definition is put to Dr Mensah in the memo.
- **Residual risk:** the meaning of `planned_readmission` is uncertain: it also appears on 2,371 outpatient and 836 emergency visits. Readmissions to hospitals outside the network are invisible. Duplicate patients (F-02): merging the 424 corroborated pairs recovered 19 readmissions; the 40 uncorroborated pairs may still hide a few.

### F-02: The same person is registered under two patient IDs — Severity: High

- **What it is:** pairs of patient records with the same name and date of birth, which in almost every case also share city, region and registration date, and differ only in capitalisation or spacing of the name.
- **How I detected it:** `d03_patients.sql`: group on first name + last name + date of birth after lower-casing and trimming; check whether the pair agrees on city, region, registration date; look at where the later ID sits in the ID range.
- **Scale:** 462 groups, 925 patient IDs, **463 extra IDs**. 424 of 464 pairs agree on city, region **and** registration date. 305 pairs differ only in name case or spacing (for example, the same first name in capitals on one record and not on the other); exact-spelling matching finds only 157 of the 462 groups. 424 of the 463 later IDs sit in one block above 740000, which suggests a bulk re-registration.
- **Effect on the client's number:** distinct patients over the two years are over-counted by 463 (40,598 IDs against 40,135 people, 1.1 %). Each duplicate splits one person's visits across two IDs, so a return visit on the second ID is not seen as a readmission (F-01).
- **What I did about it:** The source is not changed. `map_patient_person` maps each of the 40,520 patient IDs to a person (`refresh/40_person.sql`). The **424** pairs that agree on name (case and spaces ignored), birth date, city, region and registration date are merged: 848 IDs become 424 people, so 40,096 people in all. The other 40 same-name, same-birth-date pairs (79 IDs) are flagged as namesakes, not merged. Distinct-patient counts and readmissions use the person (reconciliation R6). Measured effect on readmissions: +19 readmissions found (5.97 % → 6.05 %).
- **Residual risk:** name pool is small (28 first names, 25 last names), so a name + birth date match alone can be coincidence; the 40 pairs without corroboration stay separate and may be the same person. The opposite risk, two different people wrongly merged, was checked afterwards (`tests/sql/t_person_merge_check.sql`, `evidence/person_merge_check_1x.txt`): of the 424 merged people, **0** have records that disagree on sex; **4 of 263** with inpatient stays (1.5 %) had stays under both IDs that overlap in time, close to the 1.0 % rate of overlapping stays inside a single ID (154 of 15,080), which is data noise, not a sign of two people; and **0** pairs of different names share birth date, city, region and registration date, so a full match by coincidence is very unlikely. No evidence of wrong merges; the risk is low but not proven to be zero.

### F-03: Bills that cannot be trusted, and a revenue definition that dwarfs them — Severity: High

- **What it is:** bill lines pointing at visits that do not exist; identical bill lines entered twice; negative charges with no matching original; and no agreed meaning of "revenue".
- **How I detected it:** `d01_references.sql` (orphan bills and their money); `d04_billing.sql` (bills per encounter, exact duplicates (every column equal except the bill ID), negative and inconsistent amounts, reversals, payment status); `d09_effects.sql` (money in each problem).
- **Scale:** 311 orphan bills, encounter IDs 2,000,451–2,099,463, GH₵636,177.56 (0.24 % of all charges). 420 exact duplicate groups, GH₵872,820.60 counted twice (these are all the encounters with two bills). 141 negative charges totalling −GH₵297,981.30, none of which reverses a positive on the same encounter. 577 bills paid more than was charged. Bills marked written off: GH₵53,321,176.76 charged (20.1 % of all charges), of which GH₵36,975,250.27 was in fact paid, leaving GH₵16,500,123.97 unpaid (6.2 %; F-13).
- **Effect on the client's number:** a naive revenue total (GH₵264,638,029.45) silently loses the orphan GH₵636,178 and double-counts GH₵872,821. "Revenue" as billed or as collected (paid) differs by 31 %.
- **What I did about it:** `fact_billing` holds one row per distinct bill line (`refresh/60_bridges_billing.sql`, ADR-001):
  - **Duplicates:** the 420 duplicate groups are counted once, and the number of dropped copies is kept (GH₵872,820.60).
  - **Orphan bills:** kept with no visit, under specialty "Unknown". That is 310 lines, GH₵633,471.79, plus 1 dropped duplicate copy, so they are visible in Q4 instead of vanishing.
  - **Flags:** the 140 negative charges are flagged, included in the billed total and also shown on their own; the 575 overpaid lines are flagged.
  - **Q4 columns:** the report shows **billed** (the agreed headline), **collected** and **written off** (the unpaid part, F-13) side by side.
  - **Reconciliation:** source total − duplicate copies = layer total, to the cent (R3, difference 0.00). At 1× the written-off figure (unpaid part) is GH₵16,439,267.67, 6.2 % of billed.
- **Residual risk:** whether orphan bills belong to another system, and what a negative charge means, cannot be verified from the extract.

### F-13: The payment status contradicts the amount paid on half the bills — Severity: High

- **What it is:** each bill line has a `payment_status` (paid, partially paid, outstanding, written off) and a `paid_amount`. On most lines the two disagree, and the status is spread almost evenly whatever was paid: under every status about 17 % of lines paid nothing, 50 % paid part and 33 % paid in full.
- **How I detected it:** `d04_billing.sql`, check d04e2: lines, amounts paid and unpaid amounts by status (`evidence/diagnosis_1x.txt`). Found during a code review, after the first version of this memo.
- **Scale:** 72,717 of 136,612 lines (53 %) contradict their status: 36,256 "paid" lines paid less than was charged, 22,583 "outstanding" lines have a payment, 13,878 "partially paid" lines paid nothing or in full. The 27,108 "written off" lines were charged GH₵53,321,176.76 and paid GH₵36,975,250.27 (69 %); their unpaid part is GH₵16,500,123.97, 6.2 % of all charges.
- **Effect on the client's number:** counting the whole charge of written-off lines gives GH₵53.3m "written off", a fifth of all charges, and counts GH₵37.0m twice (once as collected, once as written off). The true unpaid amount on those lines is 3.2 times smaller. Any report by status ("what is outstanding?") would be wrong on half its lines.
- **What I did about it:**
  - **Collected** comes from `paid_amount`, never from the status.
  - **Written off** is the unpaid part (charge − paid, never below 0) of lines marked written off (`refresh/70_summaries.sql`): GH₵16,439,267.67 at 1× after duplicates are removed, 6.2 % of billed.
  - **Watched nightly:** trust-check measurement 26 counts the lines whose status contradicts the amount paid (72,491 at 1× in the layer), so a change in how the billing system sets the status shows the next morning.
- **Residual risk:** the extract cannot say which is right, the status or the amount. I trust the amount because it is the money; if the amount is the wrong one, "collected" is wrong instead. The billing team must confirm before "outstanding" or "written off" is reported by status.

### F-04: One diagnosis code is written two ways, which reorders the "what goes together" list — Severity: High

- **What it is:** codes entered by hand in more than one system appear both with and without the dot (`D57.1` and `D571`).
- **How I detected it:** `d06_codes.sql`: group codes after removing the dot and look for groups with more than one spelling; `d09_effects.sql` recomputes the pairs both ways.
- **Scale:** 17 codes appear in both forms; 15,114 rows (5.9 % of diagnoses) use the undotted form. The 37 code spellings are 20 real codes. No other code oddities (no empty codes, spaces or lower case; all procedure codes are 5 digits).
- **Effect on the client's number:** 555 apparent diagnosis-procedure pairs are 300 real pairs. Pairs whose diagnosis code was split lose 3–9 % of their count while pairs with unsplit codes (`I10`, `O80`) are complete, so the ranking order is wrong: as typed, hypertension + office visit (863) ranks above urinary-tract infection + office visit (840), but the true count for the latter is 897.
- **What I did about it:** Each code is mapped to its standard dotted form when loaded (`etl.clean_icd10`, `refresh/00_functions.sql`), so the 37 spellings become 20 codes. Q2 now lists 300 pairs, top pair 1,619 visits, matching the diagnosis (R9). The original spelling stays in the clinical source; the reporting layer keeps only the cleaned code.
- **Residual risk:** low: the variants map one-to-one. A new spelling arriving later (for example lower case or extra spaces) is handled by the same rule; a genuinely new format would need the rule extended.

### F-12: Almost every diagnosis appears with almost every procedure, so "what goes together" is mostly chance — Severity: High

_Numbered last because it was found last; placed here by its risk._

- **What it is:** all 300 possible pairs of the 20 diagnoses and 15 procedures are recorded on the same visit, each on between 710 and 1,619 visits. Pairs that make no clinical sense rank near the top by count: heart failure with a hip replacement (843 visits), normal delivery with psychotherapy (838 as typed).
- **How I detected it:** comparing each pair with chance. For every pair, **lift** = visits with both × visits with any diagnosis and any procedure ÷ (visits with that diagnosis × visits with that procedure). A lift of 1.0 means the pair occurs exactly as often as random matching would produce. Built into the pair summary (`refresh/70_summaries.sql`) and checked by R9b in `sql/03_reporting/05_reconcile.sql` (`evidence/layer/x1/reconcile.txt`).
- **Is it luck? (significance test, 1× sample).** Lift alone does not say whether a pair's distance from 1.0 is real or chance wobble. The pair summary also stores the visits expected by chance and a **z-score**, (actual − expected) ÷ √expected. Testing 300 pairs at once, I use a Bonferroni cut-off: the 5 % error rate divided by 300, which is **|z| ≥ 3.76**. z is read on the 1× sample only: the scaled data is whole histories cloned, which multiplies z by √factor (37 pairs looked "significant" at 4×) without adding evidence. Lift is unaffected by cloning.
- **Scale:** 288 of 300 pairs have a lift between 0.9 and 1.1, 10 fall below 0.9 (lowest 0.86), and 2 rise above 1.1. Against chance (1×, `evidence/layer/x1/reconcile.txt`, R9b):
  - **Real:** breast cancer + chemotherapy, lift **1.73**, z **22.3** (1,619 visits, 936 expected).
  - **Borderline:** urinary tract infection + clinic visit, lift 1.13, z 3.75 before rounding (897 visits, 791 expected), just under the 3.76 line. R9b counts it, because the stored z is rounded to 3.8. I report it as unproven.
  - **Below chance:** breast cancer + lithotripsy (z −4.0), breast cancer + blood count (−3.9), urinary tract infection + chemotherapy (−3.9). These mirror the real pairing: visits that spend their procedures on chemotherapy show fewer of everything else.
  - Lift is identical at 1×, 4× and 12×, as expected for cloned data.
- **Effect on the client's number:** Q2 answered by count, as the brief's wording invites, puts pairs in front of leadership that only reflect how common each code is. The real answer on this extract is one real pairing, one borderline, and no pattern in the rest. I cannot tell from the extract whether the codes were assigned largely at random or come from systems that do not refer to each other.
- **What I did about it:** the pair summary now carries lift, the expected count and z next to the count, and the Q2 report shows them all (`sql/04_reports/q2_diagnosis_procedure_pairs.sql`, `evidence/answers/layer_q2.csv`). `docs/answers.md` explains how to read them.
- **Residual risk:** medium. Lift is unreliable for rare pairs (a pair on a handful of visits can show a large lift by luck); z guards against that, and here every pair has at least 710 visits. The z-test assumes visits are independent; one patient's repeat visits are not, so z is somewhat optimistic, which matters only for borderline pairs like the urinary one. On real (not cloned) data z can be read at any scale. The diagnosis–procedure link itself does not exist in the source, so "on the same visit" is still the best available meaning of "together" (ADR-002).

### F-05: Open stays and stays that end before they begin — Severity: Medium

- **What it is:** encounters with no discharge date, and encounters discharged before admission.
- **How I detected it:** `d05_stays.sql`.
- **Scale:** 565 open stays: 115 emergency (all admitted in the last 30 days of the data, so still in progress, see "Looked wrong") and 450 inpatient, of which 312 were admitted more than 30 days before the end of the data (never closed). 180 encounters discharged before they were admitted (37 emergency, 41 inpatient, 102 outpatient).
- **Effect on the client's number:** open stays cannot start a 30-day clock and are excluded from the readmission denominator; negative stays corrupt the 30-day window and any length-of-stay figure.
- **What I did about it:** Every visit carries `is_open_stay`, `is_never_closed` (312) and `is_discharge_before_admission` (180), which match the diagnosis exactly (R4). Such stays are excluded from the default readmission index stays: 34 impossible stays were removed from the default denominator (the literal figure keeps them, as the brief wrote it). They are still counted as visits in Q1. Length of stay is left empty for them.
- **Residual risk:** whether a never-closed inpatient stay ended or is a record error cannot be told from the data.

### F-06: Encounters with nothing attached — Severity: Medium

- **What it is:** encounters with no bill, no diagnosis and no procedure.
- **How I detected it:** `d04_billing.sql` (d04h), `d06_codes.sql` (d06e, d06f).
- **Scale:** 2,806 encounters (2.0 %), all three visit types, across the whole period; they are exactly the encounters with no primary diagnosis and no bill.
- **Effect on the client's number:** they add 2 % to visit volumes (Q1) without any clinical or financial content, possibly cancellations or no-shows.
- **What I did about it:** Kept, and flagged as `is_empty_encounter` (2,806, R4). The Q1 report shows, for every specialty, visit type and month, how many of the visits were empty, so volumes can be read with or without them.
- **Residual risk:** their meaning (cancelled, no-show, data loss) cannot be verified.

### F-07: The encounter's copy of the specialty sometimes disagrees with the provider's — Severity: Medium

- **What it is:** `encounters.specialty_id` is a copy written by the front end; it can disagree with the specialty of the provider who saw the patient.
- **How I detected it:** `d02_specialty.sql`: compare the two; check over time; `d09_effects.sql` recounts encounters per specialty both ways.
- **Scale:** 1,397 encounters (1.01 %) disagree, steadily every month (39–72), often between unrelated specialties (Neurology vs Oncology). After the upgrade, 2,681 encounters were recorded in a department whose specialty differs from the encounter's.
- **Effect on the client's number:** any one specialty's encounter count moves by at most 60 (≤ 0.8 %) depending on which copy is used. Real, but small.
- **What I did about it:** The visit's own specialty, recorded at the time of care, is used by default; the 1,397 disagreements are flagged as `is_specialty_mismatch` (R4). Q1 visit totals per specialty are identical to the source for all 12 specialties (R10).
- **Residual risk:** which copy is right for a disagreeing encounter cannot be verified.

### F-08: Encounters pointing at patients or providers that do not exist — Severity: Medium

- **What it is:** references with no matching parent, in tidy number ranges that look like placeholders.
- **How I detected it:** `d01_references.sql`.
- **Scale:** 95 encounters → patient IDs 999000–999996; 240 encounters → provider IDs 9001–9995. Every other relationship holds (diagnoses, procedures, providers' specialties and departments: 0 orphans).
- **Effect on the client's number:** these visits cannot be linked to a person (distinct patients, readmissions) or to a provider (department history).
- **What I did about it:** Kept and attached to an explicit Unknown patient and Unknown provider (key −1), flagged as `is_unknown_patient` (95) and `is_unknown_provider` (240) (R4). They are counted as visits and are visible instead of silently dropped. They are left out of distinct-people counts and of the default readmission index stays, because they cannot be followed over time (the literal figure, as the brief wrote it, still includes them).
- **Residual risk:** what the placeholder ranges mean is unknown.

### F-09: Diagnosis detail: repeated codes and several "primary" diagnoses — Severity: Low

- **What it is:** the same code entered twice on one encounter; more than one diagnosis marked primary.
- **How I detected it:** `d06_codes.sql`.
- **Scale:** 2,100 repeats; 1,515 encounters with 2–3 primary diagnoses.
- **Effect on the client's number:** none on Q2 when pairs are counted once per encounter, which both the baseline and the reporting layer do. Would matter to any future "primary diagnosis" report.
- **What I did about it:** Each cleaned code is counted once per visit: 255,612 diagnosis rows become 253,512 visit-code links, with 2,100 repeats collapsed (R2). The primary flag is kept, but Q2 counts all diagnoses (agreed), so it does not rely on it.
- **Residual risk:** low.

### F-10: Provider department history exists only from 1 July 2025 — Severity: Medium (compliance)

- **What it is:** providers carry only their current department; encounters record a department only since a system upgrade.
- **How I detected it:** `d07_history.sql`.
- **Scale:** `encounters.department_id` is empty for every admission up to 30 June 2025 and filled for every admission from 1 July 2025. After the upgrade, 3,649 encounters (4.5 %) took place in a department other than the provider's current one. 29 of 318 providers appear in two departments: 23 of these overlap by more than a month (working in both), 4 overlap briefly, 2 are clean moves.
- **Effect on the client's number:** any report by department before July 2025 can only use the current department, which is wrong for providers who moved or work in more than one place.
- **What I did about it:** Provider history is tracked from the first load as dated versions (`dim_provider`, ADR-004). Each visit keeps the department recorded on it (58.6 % of visits). Earlier visits get an inferred department, labelled as inferred, where the provider was seen in only one department after the upgrade (37.5 %); the rest are labelled unknown (3.9 %). The inference rule was back-tested at 98.25 % correct. History tracking was proven on a throwaway copy: a department move closed one version and opened another, and past visits were unchanged (`evidence/refresh_tests/history_test.txt`).
- **Residual risk:** before July 2025 no department was recorded. The inferred departments may be wrong for about 2 % of the visits they cover (back-test over a 6-month gap; the real gap is about 10 months), and any move a provider made before July 2025 is lost.

### F-11: Patient demographics are inconsistently coded — Severity: Low

- **What it is:** sex coded by different systems in different ways; impossible birth dates.
- **How I detected it:** `d03_patients.sql`.
- **Scale:** `sex` has 10 spellings (`F`, `M`, `f`, `m`, `Female`, `Male`, `U`, `1`, `2`, empty). 24 patients born in the future, 1,645 born after their registration date, 70 before 1900.
- **Effect on the client's number:** none of the four questions uses these fields.
- **What I did about it:** Sex is mapped to F / M / U, with 1 = male and 2 = female assumed from the international standard (ISO/IEC 5218); birth dates in the future, after registration or before 1900 are flagged on the person (`is_birth_date_suspect`). Neither is used by Q1–Q4.
- **Residual risk:** what `1` and `2` mean is assumed, not documented.

## Looked wrong, is not wrong

| Apparent problem | Why it looks wrong | Why it is actually fine |
|---|---|---|
| `encounters.department_id` empty on 57,434 rows (41.4 %) | Looks like lost data | Empty for every admission before 1 July 2025 and filled for every one after: the documented system upgrade, a clean cut-over |
| 80,574 outpatient visits discharged the same day | Zero-length stays | Normal for clinic visits |
| 208 procedures performed by a different provider from the encounter's | Looks like a mismatch | Surgeons, radiologists and other specialists perform procedures on other doctors' patients |
| `hospital_name` repeated on every department (a normal-form break) | Two spellings could appear | 3 hospitals, one spelling each; costs nothing today |
| `visit_type`, specialty and department names are free text | Spelling variants expected | Only the 3 documented visit types and clean names exist |
| 115 open emergency encounters | Missing discharge | All admitted in the last 30 days of the extract: still in progress |
| 12 inactive providers with encounters | Inactive yet seeing patients | Visits from before they left; no provider has a visit before their hire date |
| Billing date is independent of the visit date | Revenue could land in another month | Every bill falls in the same month as its admission (0 exceptions), so the month choice does not change revenue in this data |
| NPI not declared unique | The same doctor could exist twice | No NPI is shared |

## Could not verify

- Whether the 311 bills on encounter IDs 2,000,451 and above belong to another system or are errors.
- What a negative charge means (refund, credit note, error): none reverses an existing bill.
- Whether the 40 same-name, same-birth-date pairs that do **not** share city and registration date are the same person.
- What `planned_readmission` means on outpatient (2,371) and emergency (836) visits.
- What the 2,806 empty encounters are (cancelled, no-show, lost data).
- What the placeholder ranges 999000–999996 (patients) and 9001–9995 (providers) stand for.
- Readmissions to hospitals outside this network: not in the data.
- **The currency.** The billing data has no currency column. I show amounts as GH₵ (Ghana cedis) on the assumption that the network bills in cedis; if it does not, every amount keeps its value but needs a different label.
- **Whether my readmission definition matches the penalty's.** The penalty that starts next fiscal year will be calculated by its own published rules (which stays count, which are excluded, which hospital and specialty are charged). I did not have those rules. My 6.05 % is a well-defended internal measure, not yet the penalty figure.
