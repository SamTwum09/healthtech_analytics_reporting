# Query latency report — HealthTech Analytics reporting layer

> Every figure below was produced on my machine by the scripts named in **Method**. The raw output of each run is in `evidence/`. No figure is estimated, rounded up or taken from a test copy.

## In one minute

- **The four questions, on the reporting layer:** 1 to 2 milliseconds each (median), at most 50 ms on a first run after a restart. That holds at 4× (about today's size) and at 12× (next year's growth and well beyond), about 40 times inside the 2-second target I assumed.
- **The same questions on the clinical system as it is:** 1.2 to 3.7 seconds at 4× and 5 to 15 seconds at 12× (up to 18 s on a first run). Every one reads whole tables, and three of the four spill their sorts to disk.
- **The team's "just add indexes" idea, tested on a copy:** still 3.4 to 17.5 seconds at 12×. The database used the indexes for at most one question, and at that size not reliably.
- **What the speed costs:** the work moves into a nightly refresh of 1 to 1½ minutes at 4× and about 4½ minutes at 12×, inside an assumed 4-hour night window, plus space for the pre-computed tables.
- **What it does not cover:** a question with no pre-computed table reads the detailed tables (Q5: 0.6 s at 4×, 6.4 s at 12×, over target at 12×). And every figure is from one laptop with one user; busy-hour contention was not measured.

## Target

- **Reports:** each of the four leadership questions must answer **"fast enough to pull up mid-meeting"** (brief). The brief and rubric give no number. I use **under 2 seconds per question, first run included**, the example the programme material gives. This is an assumption, to be confirmed. Each of the four questions is about 40 times inside it on its slowest first run (49.7 ms) and over 850 times inside it on warm runs, so the conclusion does not depend on the exact figure. (Q5, a test of a new question, is not: see Results.)
- **Nightly refresh:** it must finish **inside an overnight window**, assumed to be 02:00–06:00 (4 hours), to be confirmed with the DBA (assumption A9).
- **Scales:** both targets must hold at the default scale-up factor (**4×, 554,752 visits**, about today's size) and at **3× that (12×, 1,664,256 visits**, next year's +20 % growth and well beyond).

## Method

- **Hardware / container spec**
  - Docker container `postgres:16.15`: **1 CPU, 1 GB memory**, PostgreSQL server settings left at their defaults (`docker-compose.yml`).
  - Host: Windows 11 laptop (build 10.0.26100), Intel Core i7-10510U at 1.80 GHz (4 cores, 8 threads), 32 GB RAM; Docker Desktop sees 8 CPUs and 15.5 GB. Disk: 512 GB NVMe SSD (SK hynix PC711). The project folder sits in OneDrive.
  - The container limits, not the laptop, bound every timing: PostgreSQL never had more than 1 CPU and 1 GB, the modest server the brief describes.
  - The refresh session alone sets `work_mem = 64MB` for itself (assumption A11). Server defaults are unchanged and the report queries use them.
- **What was timed, from which event to which event**
  - psql's `\timing`, inside the container: from sending the statement to the last row received.
  - Output is thrown away (`\o /dev/null`), which does not change the plan. The real statement runs: no `count(*)` wrapper, no `LIMIT`, the full answer every time (Q1 864 rows, Q2 300, Q3 12, Q4 312).
  - Per-run limit: 10 minutes.
  - Refresh time: from the refresh starting to its commit, as recorded in `etl.refresh_log` (step times in `etl.refresh_step`).
- **Runs, warm or cold, and which figure is reported**
  - For each question: restart the container (this empties PostgreSQL's memory), empty the operating system's file cache, then run the question **6 times**. Run 1 = **cold**, runs 2–6 = **warm**.
  - Reported: the cold run, plus the **median**, **p95** and **worst** of the 5 warm runs. With 5 runs, nearest-rank p95 equals the worst run.
  - Each result has one `EXPLAIN (ANALYZE, BUFFERS)` plan saved next to it.
  - The refresh was run once per scale in each pass.
- **How to reproduce** (from the project folder)
  - Before (clinical schema as it is): load the scale (README, "Scaling the data"), then run `powershell -ExecutionPolicy Bypass -File scripts\run_timings.ps1 -Scale x4 -Set baseline`, and the same with `-Scale x12`.
  - After (reporting layer): `powershell -ExecutionPolicy Bypass -File scripts\run_layer_at_scale.ps1 -Scale x4`, and the same with `-Scale x12`. Each run loads the data, refreshes the layer, reconciles it, fingerprints the clinical data before and after, and times the questions with the same script as the baseline.
  - Results: `evidence/baseline/<scale>/` and `evidence/layer/<scale>/` (`summary.csv`, `*_raw.txt`, `*_plan.txt`, `refresh.txt`).

## Results

Reporting layer, final code (`evidence/layer/x4/summary.csv`, `evidence/layer/x12/summary.csv`; runs of 3 December 2026, 20:28 and 20:38, refresh runs 53 and 54), after the review fixes (written off = the unpaid part; 26 trust-check measurements). Times are milliseconds; the target is 2,000 ms. Two earlier passes that afternoon, before those fixes (refresh runs 26 and 27 at 16:24 and 16:33; runs 29 and 30 at 16:41 and 16:50, kept in `evidence/layer/x4_before_review_fixes/` and `x12_before_review_fixes/`), gave the same picture for Q1–Q4 (0.5–2.7 ms warm, 13–51 ms cold) and are quoted below only where they differ. Earlier runs, before lift was added to Q2, are kept in `evidence/layer/x4_before_q2_lift/` and `x12_before_q2_lift/` (1.1–4.6 ms warm, 20–35 ms cold).

| Scenario | Runs | Median | p95 | Worst | Target met? |
|---|---|---|---|---|---|
| Q1 How busy is each specialty, 4×, warm | 5 | 2.3 | 3.2 | 3.2 | ✅ |
| Q1, 4×, cold | 1 | 24.2 | 24.2 | 24.2 | ✅ |
| Q1, 12×, warm | 5 | 1.9 | 3.1 | 3.1 | ✅ |
| Q1, 12×, cold | 1 | 17.7 | 17.7 | 17.7 | ✅ |
| Q2 What goes together, 4×, warm | 5 | 1.0 | 1.3 | 1.3 | ✅ |
| Q2, 4×, cold | 1 | 33.7 | 33.7 | 33.7 | ✅ |
| Q2, 12×, warm | 5 | 1.0 | 1.1 | 1.1 | ✅ |
| Q2, 12×, cold | 1 | 17.2 | 17.2 | 17.2 | ✅ |
| Q3 Readmissions, 4×, warm | 5 | 0.7 | 0.7 | 0.7 | ✅ |
| Q3, 4×, cold | 1 | 25.1 | 25.1 | 25.1 | ✅ |
| Q3, 12×, warm | 5 | 1.4 | 1.6 | 1.6 | ✅ |
| Q3, 12×, cold | 1 | 49.7 | 49.7 | 49.7 | ✅ |
| Q4 Where the money comes from, 4×, warm | 5 | 1.0 | 1.1 | 1.1 | ✅ |
| Q4, 4×, cold | 1 | 16.3 | 16.3 | 16.3 | ✅ |
| Q4, 12×, warm | 5 | 0.9 | 1.0 | 1.0 | ✅ |
| Q4, 12×, cold | 1 | 15.0 | 15.0 | 15.0 | ✅ |
| Nightly refresh, 4× | 3 | 58 s, 1 min 19 s and 1 min 24 s | — | 1 min 24 s | ✅ (window 4 h) |
| Nightly refresh, 12× | 3 | 4 min 17 s, 4 min 14 s and 4 min 24 s | — | 4 min 24 s | ✅ (window 4 h) |
| *Test, not one of the four:* Q5 a new question read from the detailed visit table, 4×, warm | 5 | 618 | 619 | 619 | ✅ |
| Q5, 4×, cold | 1 | 765 | 765 | 765 | ✅ |
| Q5, 12×, warm | 5 | **6,385** | 6,905 | 6,905 | ❌ |
| Q5, 12×, cold | 1 | 5,328 | 5,328 | 5,328 | ❌ |

**What this means, in plain terms.** Each of the four questions answers in **a few thousandths of a second**, and in **about a twentieth of a second at most** (49.7 ms, the slowest) on the first run after a restart. That is the same at today's size and at three times today's size.

The reason is that the answers are worked out once a night and stored in four small summary tables:

| Summary | Rows |
|---|---|
| Specialty × visit type × month | 864 |
| Diagnosis–procedure pairs | 300 |
| Readmissions, specialty × month | 289 |
| Revenue, specialty × month | 312 |

A question reads one of these tables and looks up the names. It no longer goes through more than a million visit records. The work has moved into the nightly refresh, which took 4 min 14 s to 4 min 24 s at 12× in the final runs (up to 6 min 34 s with an earlier version of the code).

The saved plans confirm it. Each question reads one summary table of 289–864 rows; the baseline read every row of 0.5–3 million-row tables and spilled sorts to disk.

**What a question the summaries were not built for costs (Q5).** The speed above is bought by deciding the four questions in advance. To test what happens with a new one, I timed Q5: inpatient stays, people and average length of stay by hospital, department and month, with how each department is known. It has no summary, so it reads every visit in the detailed table, still without touching the clinical system.

- **4× (today's size): half a second to under a second** (latest run: median 618 ms, first run 765 ms; earlier passes 475 / 567 ms and 583 / 668 ms). Fine mid-meeting.
- **12×: 3 to 7 seconds** (latest run: median 6,385 ms, first run 5,328 ms; earlier passes: medians 6,972 ms and 6,625 ms; a run on 2 December: 2,919 ms). **Over the 2-second target** in every run. The plan (`evidence/layer/x12/q5_new_question_department_stays_plan.txt`) shows why: it reads all 1.66 million visits, and counting distinct people forces sorts that spill about 28 MB to disk (9.8 + 9.4 + 9.1 MB in the latest run). The database also splits the work across two helper processes on a single CPU, which adds overhead without adding speed.
- **Why 3 s one day and 7 s the next.** The saved plans are the same shape as in the 2.9 s run: same scan, same two helpers, same 28 MB of disk sorts; reading the visits takes 0.5–1.1 s of it. The rest is sorting on one CPU shared by three processes, and in every 12× run the cold run was faster than the warm median (latest: 5.3 s against 6.4 s), so disk reads are not the cause. That points to the laptop's load at the time, not to the design. I did not prove it, so I report the range rather than the best figure.
- **What follows:** new questions are an analyst's tool, answered in seconds, not a meeting tool at next year's size. A question that becomes a regular meeting question gets its own summary table, as Q1–Q4 did, which is one more step in the nightly refresh. I did not tune Q5 after measuring it, on purpose. Q5 stands for the next question nobody has asked yet, so making it fast would only hide the cost I set out to show. The fix is known and is the same pattern as Q1–Q4: a summary table of inpatient stays by department and month, built in the nightly refresh. I would add it the day the question becomes a regular meeting question, not before.

**Why refresh times vary.** With the final code, the three 12× refreshes agreed within 4 % (4 min 14 s to 4 min 24 s) and the three 4× refreshes did not (58 s to 1 min 24 s). The latest pair includes the review fixes (three more trust-check measurements, a duplicate test on six columns), which add a second or two, not the spread. On 2 December an earlier version of the same code took 6 min 34 s in one 12× run and 3 min 33 s in the next, with every step, including untouched ones, about twice as fast the second time (copying the clinical data 82.6 s → 46.6 s; link tables and bills 107.8 s → 55.0 s). So the swing is the state of the laptop, not the code. I plan on the slowest figure seen, 6 min 34 s, which is still under 3 % of the 4-hour window. Step times of the latest 12× run (`evidence/layer/x12/refresh.txt`): copy clinical data 48 s, link tables and bills 69 s, summaries 30 s, visits 36 s, readmissions 18 s, the rest 53 s; the source contract check 0.1 s and the trust-check measurements 10 s.

## Before / after

Before = the four questions run against the clinical schema as it stands (`sql/01_baseline/`). After = the same questions against the reporting layer (`sql/04_reports/`). The same machine, harness and scales were used.

| Query / stage | Before | After | Change |
|---|---|---|---|
| Q1, 4×, median warm / cold | 1,302.6 ms / 1,370.9 ms | 2.3 ms / 24.2 ms | about 600× / 60× faster |
| Q2, 4×, median warm / cold | 3,738.9 ms / 4,769.3 ms | 1.0 ms / 33.7 ms | about 4,000× / 140× faster |
| Q3, 4×, median warm / cold | 1,370.8 ms / 1,782.4 ms | 0.7 ms / 25.1 ms | about 2,000× / 70× faster |
| Q4, 4×, median warm / cold | 1,223.2 ms / 1,535.6 ms | 1.0 ms / 16.3 ms | about 1,200× / 90× faster |
| Q1, 12×, median warm / cold | 6,387.0 ms / 10,959.1 ms | 1.9 ms / 17.7 ms | about 3,000× / 600× faster |
| Q2, 12×, median warm / cold | 15,199.0 ms / 18,154.1 ms | 1.0 ms / 17.2 ms | about 16,000× / 1,000× faster |
| Q3, 12×, median warm / cold | 4,955.6 ms / 4,840.7 ms | 1.4 ms / 49.7 ms | about 4,000× / 100× faster |
| Q4, 12×, median warm / cold | 4,985.6 ms / 6,777.8 ms | 0.9 ms / 15.0 ms | about 5,000× / 450× faster |
| Growth of question time from 4× to 12× (data ×3) | ×3.6 to ×4.9 (sorts and joins spill to disk) | flat (0.7–2.3 ms at both scales) | no longer grows with the data |
| Nightly refresh, 4×: foreign keys added after loading, not before (optimisation 1) | 3 min 11 s | 1 min 46 s | 45 % faster, identical tables |
| Nightly refresh, 12×: same change | 14 min 40 s | 6 min 34 s | 55 % faster, identical tables |
| Reconciliation check, 4×: `IN (…)` lists rewritten as joins | > 12 min (stopped) | 17 s | made usable at scale |

The multipliers are rounded on purpose. The "after" times are a millisecond or two, so a few tenths of a millisecond of noise swing them by thousands. The "before" times were measured on 2 December and the "after" times on 3 December, and the Q5 runs show that the laptop's background load alone can change a timing by more than two times between days. Neither effect comes near a gap of sixty to several thousand times, so the plain reading stands: "seconds became milliseconds". No single multiplier should be quoted as exact.

**How the refresh was made faster.** Per-step timing showed most of the time in two inserts: the visits, and the link tables and bills. Every incoming row was being checked against each foreign key one at a time. The fix creates the new tables without their foreign keys, loads them, then adds the keys back so each is checked once over all rows. Before and after produced byte-identical tables: all 11 table checksums match. Step times in that 6 min 34 s run at 12×: copy clinical data 83 s, link tables and bills 108 s, visits 68 s, summaries 30 s, adding and checking keys 25 s, the rest 80 s.

## The simpler alternative, measured: indexes alone

Half of Efua's team proposed adding indexes to the clinical database instead of building a reporting layer. The brief forbids touching that database, so the proposal was tested on a **throwaway copy** (`clinical_test`), loaded with the same data at 4× and 12× by the supplied `schema.sql` and `load.sql`. Five indexes were added, each shaped for one of the four questions and carrying the columns it reads, so the alternative had its best chance (`sql/06_alternatives/indexes_only.sql`).

To isolate the indexes, the four baseline queries were timed on the copy **twice, back to back on the same day (4 December)**: first as loaded, then with the indexes. Both runs had the same fresh statistics, the same harness as every other timing (restart, empty caches, one cold run plus five warm, plan kept) and the same data, so the indexes are the only difference (`scripts/run_indexes_only.ps1`; results in `evidence/copy_no_indexes/<scale>/` and `evidence/indexes_only/<scale>/`). The real clinical data was fingerprinted before and after each run: identical both times.

| Question | Scale | Copy, no extra indexes: median warm / cold | Copy + indexes: median warm / cold | Index used? | Reporting layer: median warm / cold |
|---|---|---|---|---|---|
| Q1 | 4× | 1,690.2 / 2,034.5 ms | 1,479.7 / 1,509.1 ms | No | 2.3 / 24.2 ms |
| Q2 | 4× | 4,601.9 / 4,303.7 ms | 2,719.0 / 2,737.7 ms | Yes | 1.0 / 33.7 ms |
| Q3 | 4× | 2,044.3 / 1,917.3 ms | 1,254.2 / 1,552.2 ms | No | 0.7 / 25.1 ms |
| Q4 | 4× | 1,677.0 / 2,388.1 ms | 2,598.1 / 1,344.2 ms | No | 1.0 / 16.3 ms |
| Q1 | 12× | 4,619.2 / 5,357.9 ms | 6,438.5 / 8,577.4 ms | No | 1.9 / 17.7 ms |
| Q2 | 12× | 23,432.3 / 26,806.8 ms | 17,523.2 / 26,401.0 ms | **No** (see below) | 1.0 / 17.2 ms |
| Q3 | 12× | 3,316.3 / 5,256.0 ms | 3,443.9 / 4,142.1 ms | No | 1.4 / 49.7 ms |
| Q4 | 12× | 2,997.9 / 6,442.7 ms | 6,005.4 / 4,523.2 ms | No | 0.9 / 15.0 ms |

**What the plans show.**
- **Q1, Q3 and Q4: the database ignored the indexes** at both scales and ran exactly the same plan as without them (reading every row, then joining). Each of these questions needs every row, and a straight read is the cheapest way to get them all.
- **Q2 is the only question the indexes can help.** At 4× the database used them (an index-only scan of both sides of the join) and Q2 ran 1.7 times faster: still 2.7 seconds. At 12× it chose **not** to use them in this run, reading both tables in parallel instead; in an earlier run that morning it did use them and took 8.3 seconds. So at next year's size, even the one question that can benefit does not reliably get the benefit.
- **The sorts that spill to disk**, where most of the time goes, are unchanged by the indexes (15 to 72 MB for each of Q1 to Q3).
- **How much timings move on their own.** With the plan identical, back-to-back runs still differed by up to about 2 times (Q4 at 4×: 1.7 s, then 2.6 s; Q1 at 12×: 4.6 s, then 6.4 s), because this laptop's background load changes from minute to minute. So for Q1, Q3 and Q4 the differences between the two columns are noise: neither faster nor slower because of the indexes. The plans, not the timings, show whether an index was used.

**What the indexes cost.** 104 MB of disk at 4× and 312 MB at 12×, built in about 4 and 18 seconds. The second cost was not measured here but is certain: every visit, diagnosis, procedure and bill saved at the bedside would also have to update these indexes, on the database the DBA is protecting.

**Verdict.** Indexes alone do not bring any of the four questions near the 2-second target at next year's size (3.4 to 17.5 seconds median with the indexes), they slow every bedside write, and they fix none of the wrong numbers (the readmission rate would still read 25 % instead of 6 %). The reporting layer answers the same questions in 1 to 2 milliseconds. Measured, not assumed: this is the evidence behind the recommendation to reject the proposal.

## What the speed cost: indexes and space

Fast reads are paid for in disk space and in refresh time. Measured at 1× (`evidence/index_sizes.txt`, from `tests/sql/t_index_sizes.sql`):

| What | Size |
|---|---|
| Reporting tables (16) | 50 MB |
| Their indexes (28) | 33 MB, 39.7 % of tables plus indexes |
| Whole reporting database, including staging copies and the run logs | 149 MB |

What the 28 indexes are:

- **23 enforce a rule.** Each is a primary key or a unique code (one row per visit, per bill line, per code), plus the two indexes that keep provider history honest: no two versions of a provider may overlap in time, and only one may be current. Removing any of them would let a refresh load a wrong row without an error, so they are not optional.
- **5 are for lookups**: visits by person and date, visits by specialty and date, the two link tables by code, and bills by visit. The four timed reports read only the small summary tables, so they do not depend on these five. They are there for the refresh and for the follow-up question that comes after a report ("show me the visits behind this number"). I did not measure what each one saves; that is a gap.

**Build cost.** Indexes on the `__new` tables are filled while rows load, so their cost is inside the refresh step times already reported (`etl.refresh_step`), not separate. I did not time the refresh with and without them.

**At scale.** Sizes were measured at 1× only. Most of the space sits in the visit-level tables, which grow with the visits; the summary tables do not. As a rough guide, not a measurement, the database at 12× should be about twelve times the visit-level part. Disk space is the cheapest resource in this design, and none of it is on the clinical server.

## Caveats

- **The latency target is assumed** (2 s per question). The four questions are 40–133 times inside it on the cold runs and 871–2,950 times on the warm runs, so any reasonable meeting target is met. Q5, a new question read from the detailed table, is not inside it at 12× (see Results). The refresh window (02:00–06:00) is also assumed, and must be confirmed with the DBA.
- **One machine, one user.** No other database users were connected, but the laptop's own background load varied between runs (see "Why refresh times vary" and the Q5 note). They do not show behaviour under many simultaneous users, or while the clinical system is busy. The layer's design (a separate database; reports read small tables) makes contention unlikely, but it was not measured.
- **Five warm runs** make p95 equal to the worst run. More runs would give a finer p95; the spread between median and worst is already small (≤ 1.2 ms).
- **The refresh was timed three times per scale with the final code** (the third after the review fixes), not as a median of many runs. The runs differ by up to 45 % (4×: 58 s to 1 min 24 s), so I quote all three and plan on the slowest figure seen.
- **Cold runs** include the first connection after a container restart reading PostgreSQL's own catalogue from disk. The saved plans show the query itself executing in 0.4–1.6 ms. Even so, the cold figure is the honest "first time after a restart" number, so it is the one compared with the target.
- **Scaled data is cloned**: whole patient histories copied with new IDs (`scale_up.py`). Volumes and proportions are realistic; the variety of codes, specialties and months is not larger. The summary tables therefore stay the same size at 12×. With real growth, new months add about 36 rows a month to the Q1 summary, which changes nothing. The exception is Q2: this extract has only 20 diagnosis and 15 procedure codes, so the pair summary has 300 rows. A real hospital uses thousands of codes, and its pair table could reach tens of thousands of rows. That is still small for a table read by one query, but Q2 is the report whose speed this test proves least, and it should be re-timed on real data.
- **The baseline was not tuned**, by rule: the clinical database may not be changed, so no indexes could be added there. The comparison is "what an analyst can do today" against "what the reporting layer gives". The tuned alternative was measured separately, on a throwaway copy ("The simpler alternative, measured" above).
- **Timings of multi-second queries are noisy on this laptop.** Back-to-back runs with an identical plan differed by up to about 2 times ("The simpler alternative, measured"). That is why every comparison here rests on the plans as well as the times, and why the reporting layer's margin (milliseconds against seconds) matters more than any single figure.
- **Timed inside the container.** The figures exclude network time and the time a reporting tool takes to draw a chart.
- **The project folder is in OneDrive.** The database files live in a Docker volume, not in OneDrive, so syncing does not touch the timed reads.
- **Fast disk.** The laptop has an NVMe SSD. Cold runs read from disk, so on a server with slower disks the cold figures would be higher; warm figures would not change. The container limits (1 CPU, 1 GB) are what bind.
