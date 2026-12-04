# The four answers

Both sets of answers come from the supplied 1× extract (138,688 visits, September 2024 to August 2026), saved by `scripts/save_answers.ps1`:

- **Clinical, as-is:** `evidence/answers/clinical_q1`–`q4.csv`. The baseline queries (`sql/01_baseline/`) run on the clinical schema exactly as it stands, with the brief's definitions taken literally.
- **Reporting layer:** `evidence/answers/layer_q1`–`q4.csv` (plus `evidence/answers/layer_q5.csv`, a new question used to test the design; see `docs/measurement_report.md`). The report queries (`sql/04_reports/`), with the agreed definitions and the data problems treated (`docs/data_findings.md`).

Every difference between the two is explained below by a finding; nothing else differs. Timings for both are in `docs/measurement_report.md`.

## Q1. How busy is each specialty, month by month?

Both give 864 rows (12 specialties × 3 visit types × 24 months) and the same **138,688 visits** in total. Visit counts are identical in every row. Two columns differ:

- **Distinct patients become distinct people.** Duplicate registrations are merged (F-02), so a patient registered twice is counted once.
- **Empty visits are shown.** The layer adds a column for visits with no diagnosis, procedure or bill (F-06): 2,806 in all, shown, not removed.

Example, Cardiology, March 2026:

| Visit type | Visits (both) | Distinct patients, clinical | Distinct people, layer | Of which empty (layer) |
|---|---|---|---|---|
| Emergency | 78 | 77 | 76 | 0 |
| Inpatient | 71 | 70 | 70 | 1 |
| Outpatient | 229 | 227 | 227 | 7 |

## Q2. What conditions and treatments go together?

"Together" means recorded on the same visit; the clinical system does not record which procedure treated which diagnosis.

- **Clinical: 555 pairs**, because the same diagnosis written two ways (`D57.1` / `D571`) is counted as two (F-04).
- **Layer: 300 pairs**, one per real code pair. Repeated codes on one visit are counted once (F-09).

| Rank | Clinical, as-is (codes as typed) | Visits | Layer (codes cleaned) | Visits | Lift (layer) | Expected by chance | z (layer, 1×) |
|---|---|---|---|---|---|---|---|
| 1 | C50.911 breast cancer + 96413 chemotherapy | 1,568 | C50.911 breast cancer + 96413 chemotherapy | 1,619 | **1.73** | 936 | **22.3** |
| 2 | I10 hypertension + 99213 clinic visit | 863 | **N39.0 urinary tract infection + 99213 clinic visit** | 897 | **1.13** | 791 | 3.8 |
| 3 | N39.0 urinary tract infection + 99213 clinic visit | 840 | I10 hypertension + 99213 clinic visit | 863 | 1.08 | 801 | 2.2 |
| 4 | O80 normal delivery + 90837 psychotherapy | 838 | **I50.9 heart failure + 27130 hip replacement** | 843 | 1.07 | 785 | 2.1 |
| 5 | I10 hypertension + 90471 immunisation | 835 | **J44.9 COPD + 99213 clinic visit** | 840 | 1.06 | 790 | 1.8 |

**The order changes**, not just the counts. In the clinical answer, the heart failure and COPD pairs rank 23rd and 41st, because part of their visits sit under the undotted spelling. The diagnosis `I10` was only ever written one way, so its pairs keep their count, and the split codes fall behind it.

**But a ranking by count is the wrong answer to this question (F-12).** All 300 possible pairs of the 20 diagnoses and 15 procedures occur, each on 710 to 1,619 visits. "Heart failure with a hip replacement" and "normal delivery with psychotherapy" sit near the top, which is clinically meaningless. A count mostly says that both codes are common.

The layer therefore also shows **lift**: how many times more often a pair occurs than if diagnoses and procedures were matched at random (1.0 = no link at all):

- **288 of the 300 pairs are within 10 % of chance** (lift 0.9 to 1.1). In this extract they do not "go together"; they just co-occur.
- **Is a difference from chance real or luck?** With 300 pairs, some will drift from 1.0 by luck alone. The layer therefore also stores the count expected by chance and a **z-score**: how many "normal wobbles" the real count is away from it. Because 300 pairs are tested at once, I only call a pair real beyond **|z| 3.76** (the usual 5 % error rate, divided across 300 tests). The z-scores are read on the 1× sample only: the scaled data is cloned, which multiplies every z by the square root of the factor without adding any real evidence.
- **One pairing is real:** breast cancer with chemotherapy, **1.73 times** more often than chance, z = 22.3, far beyond the line.
- **One is on the line:** urinary tract infection with a clinic visit, 1.13 times, z = 3.75 before rounding against 3.76. Plausible clinically, but not proven by this extract.
- **Three pairs fall below chance beyond the line** (z −3.9 to −4.0): breast cancer with lithotripsy, breast cancer with a blood count, and urinary tract infection with chemotherapy. They are the mirror image of the real pairing: breast-cancer visits use up their procedures on chemotherapy, so they show less of everything else, and chemotherapy shows less of every other diagnosis.

So the honest answer to Q2 on this extract is: **one real pairing, one borderline, and no pattern in the rest.** Either the codes in the extract were assigned largely at random, or diagnoses and procedures were recorded by systems that do not refer to each other. The layer will show real pairings, ranked by lift, once real data flows; the method does not change.

## Q3. Which specialties keep readmitting patients?

The clinical answer uses the brief's definition as written: any discharge, then any visit within 30 days, including routine clinic follow-ups. The layer shows that literal rate (identical to the clinical answer) beside the agreed definition: an unplanned return to a hospital bed within 30 days of an inpatient stay, same person, with deaths, transfers, planned returns and stays too recent to judge excluded (F-01).

| Specialty | Brief as written | Rank | Agreed definition | Rank | Inpatient stays counted | Readmitted |
|---|---|---|---|---|---|---|
| General Surgery | 25.65 % | 2 | **6.75 %** | **1** | 1,334 | 90 |
| Orthopaedics | 24.39 % | 8 | **6.72 %** | **2** | 1,890 | 127 |
| Oncology | 27.80 % | **1** | 6.39 % | 3 | 2,536 | 162 |
| Psychiatry | 24.59 % | 7 | 6.28 % | 4 | 1,912 | 120 |
| Cardiology | 25.05 % | 5 | 6.21 % | 5 | 1,593 | 99 |
| Nephrology | 24.23 % | 11 | 6.07 % | 6 | 2,091 | 127 |
| Pulmonology | 25.07 % | 3 | 6.06 % | 7 | 2,080 | 126 |
| Emergency Medicine | 24.31 % | 10 | 6.04 % | 8 | 2,019 | 122 |
| General Medicine | 25.06 % | 4 | 5.95 % | 9 | 2,891 | 172 |
| Neurology | 24.14 % | 12 | 5.68 % | 10 | 1,567 | 89 |
| Obstetrics and Gynaecology | 24.38 % | 9 | 5.64 % | 11 | 1,683 | 95 |
| Paediatrics | 24.85 % | 6 | 5.10 % | 12 | 2,335 | 119 |
| **Network** | **25.04 %** | | **6.05 %** | | 23,931 | 1,448 |

Under the literal definition every specialty sits between 24 % and 28 %, so the ranking mostly reflects how many clinic follow-ups each one books. Under the agreed definition the spread is 5.1 % to 6.75 %, and the order changes. **Which definition is official decides which specialty the penalty points at.**

**How much rests on one unconfirmed code.** Leaving out stays discharged as "planned readmission" moves the rate from 8.11 % to 5.84 % at that step (`docs/data_findings.md`, F-01). That code also appears on clinic and emergency visits, so its meaning is not confirmed. If it does not mean a planned return, the network rate is nearer 8 % than 6 %. The definition has to be checked against the penalty's rules before either figure is quoted.

## Q4. Where does the money come from?

Amounts are shown in GH₵ on an assumption: the billing data has no currency column. The clinical answer sums charges by specialty and billing month, joining bills to their visits. The layer shows **billed** (the agreed headline), **collected** and **written off** side by side (F-03). **Written off** is the part *not paid* on bills marked written off. Those bills had already collected about two thirds of their charges, so counting their whole charge would count that money twice, once as collected and once as written off (F-13). Two treatments change the total:

- **Bills for visits that do not exist** drop out of the clinical answer silently. The layer keeps them, under "Unknown": GH₵633,471.79, plus one copy already counted as a duplicate.
- **Lines entered twice** are counted twice by the clinical answer. The layer counts them once, removing GH₵872,820.60.

Two years, by specialty (GH₵):

| Specialty | Clinical, as-is: charged | Layer: billed | Layer: collected | Layer: written off |
|---|---|---|---|---|
| General Medicine | 31,466,665.32 | 31,389,123.31 | 21,801,364.38 | 1,824,240.49 |
| Oncology | 29,465,723.59 | 29,383,845.05 | 20,389,649.84 | 1,804,642.19 |
| Paediatrics | 25,254,952.73 | 25,176,760.14 | 17,811,772.33 | 1,557,904.12 |
| Pulmonology | 23,070,846.18 | 23,023,308.41 | 15,893,844.01 | 1,460,134.63 |
| Nephrology | 22,852,454.80 | 22,780,511.11 | 15,748,828.81 | 1,530,024.13 |
| Emergency Medicine | 22,812,377.46 | 22,683,379.96 | 15,831,083.59 | 1,260,880.68 |
| Psychiatry | 21,284,687.93 | 21,187,948.82 | 14,846,938.18 | 1,282,364.52 |
| Orthopaedics | 20,504,295.19 | 20,435,579.49 | 14,219,732.63 | 1,380,991.28 |
| Obstetrics and Gynaecology | 18,678,886.18 | 18,633,146.07 | 12,646,407.24 | 1,133,801.59 |
| Cardiology | 17,325,284.01 | 17,281,594.31 | 11,872,447.45 | 1,196,746.42 |
| Neurology | 17,252,132.14 | 17,159,054.38 | 11,817,414.09 | 1,036,895.18 |
| General Surgery | 14,669,723.92 | 14,633,663.57 | 10,136,665.88 | 970,642.44 |
| Unknown (bills with no visit) | (dropped) | 633,471.79 | 0.00 | 0.00 |
| **Total** | **264,638,029.45** | **264,401,386.41** | **183,016,148.43** | **16,439,267.67** |

The two totals reconcile to the cent: 264,638,029.45 + 636,177.56 (all bills with no visit, including the duplicate copy) − 872,820.60 (duplicate copies) = 264,401,386.41. The bigger number for leadership is not either correction. It is that **only 69 % of what is billed is collected**: GH₵81.4m of GH₵264.4m was never paid. Only GH₵16.4m of that (6.2 % of billed) sits on bills formally written off; the rest is on bills whose status says paid, partly paid or outstanding, and that status cannot be trusted (F-13: on 72,491 of the 136,192 bill lines it contradicts the amount paid). So "revenue" means something very different depending on whether it is billed or collected, and "outstanding" or "written off" cannot yet be read from the status column.
