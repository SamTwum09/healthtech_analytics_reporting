# Memo to Efua

**From:** Samuel Twum
**Date:** 4 December 2026
**Subject:** Your four questions now answer instantly, and four of the numbers were misleading

## What I found

Your four reports now answer within about a twentieth of a second, against up to 18 seconds from the clinical system. Nothing I built changes its records, and the reports no longer read it. The extract is not fine. Four of thirteen problems would have misled leadership:

1. **Readmissions are overstated four times.** Counting every clinic follow-up gives **25 %**; unplanned returns to a hospital bed within 30 days give **6.05 %**, and the worst specialty changes from Oncology to General Surgery.
2. **Patients are registered twice.** 463 duplicate records; merging the 424 confirmed pairs revealed **19 readmissions that were hidden**.
3. **"Revenue" has no agreed meaning.** GH₵0.64m is billed to visits that do not exist, GH₵0.87m twice, and only 69 % of what is billed is collected. Write-offs are GH₵16.4m (6 %), not the fifth the bills' labels suggest, because on half the bills the label disagrees with the amount paid.
4. **"What goes together" is mostly chance.** Every diagnosis appears with every procedure; only breast cancer with chemotherapy occurs together clearly more often than chance would explain.

## What I built

| What you asked for | Status | Evidence |
|---|---|---|
| All four questions, fast enough for a meeting | Done. Each answers within about a twentieth of a second, today and at three times the data | Timing report |
| Readmissions and revenue | Done. Both readmission definitions side by side; billed, collected and written off, to the cent | Findings, reconciliation |
| Clinical system left untouched | Done. Read-only access; checked identical before and after | Check results |
| Where each doctor worked at the time | Done from now on. Past visits: 3 in 5 recorded, 2 in 5 estimated (98 % accurate in testing), 4 % unknown | Decision note 4 |
| A scheduled update anyone can run | Done. Nightly, under 2 minutes today, under 7 at three times; a failure keeps yesterday's figures | Tests |
| *Extra:* a morning "safe to quote?" check | Done. Built nightly; it caught every fault I planted | Improvement note |

## What I recommend

1. **Adopt the unplanned-return readmission definition now**, before the penalty year, and confirm it against the penalty's rules.
2. **Lead with billed revenue and show collected beside it.** Ask the billing team which to trust, a bill's status or its amount paid, before reporting what is outstanding.
3. **Have the clinical team fix the sources:** duplicate patients, bills with no visit, stays left open.
4. **Reopen daytime access to the four reports**, which cost the server almost nothing; keep heavy new analysis out of hours.
5. **Reject both team proposals.** Tuning the clinical system or changing database fixes none of these numbers. I tested the indexes on a copy: still 3 to 18 seconds per question at three times the data.
6. **Name one owner** for the morning page, and confirm the 2 a.m. update with the database team. Running cost: about 2 minutes of computer time a night, no new software.

## What I could not stand behind

- **Heavy use.** Against my assumed 2-second target the four answers are far inside it, on one laptop with one user; a new question takes 3 to 7 seconds at three times the data.
- **Doctors' departments before July 2025:** estimated, not recorded; earlier moves are lost.
- **Four unexplained record types:** bills with no visit, negative charges, "planned readmission" on clinic visits, and payment statuses that contradict the amount paid.
- **Outside the data:** the penalty's own rules (6.05 % is our measure, not yet its figure); the currency (I assumed cedis); readmissions to other hospitals; 40 possible duplicates left apart.
