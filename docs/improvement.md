# Improvement beyond the brief: a one-page trust check before every meeting

## The problem it solves

The brief makes the four answers fast. It does not tell Dr Mensah whether **today's** answers are safe to quote.

The reporting layer is rebuilt every night from a clinical system that already carries thirteen kinds of data problem (`docs/data_findings.md`). On any given morning, one of these could happen:

- last night's refresh failed;
- a billing feed sent its lines twice;
- one hospital's visits failed to arrive;
- a new system started writing a diagnosis code a new way.

Each of these would move a leadership figure overnight, and nothing in the four reports would say so. Today, the only way to know is an analyst running checks by hand. That is exactly the one-analyst dependency Efua cancelled the previous contract over. Once the readmission penalty applies, quoting a wrong figure in a board meeting has a direct cost.

## What I built

A page anyone can open before a meeting. It answers one question: **can I quote these numbers today?** It gives a one-line verdict (**OK** or **USE WITH CARE**), a short list of what needs a look, and 29 checks (the 26 measurements plus 3 about the refresh itself), each explained in plain words.

| Piece | File | What it does |
|---|---|---|
| Measurements | `sql/03_reporting/refresh/85_quality_metrics.sql`, table `etl.dq_metric` (`02_ddl_persistent.sql`) | At the end of every **successful** refresh it saves 26 measurements: volumes (visits, people, bill lines, total billed), the known data problems (orphan bills, duplicate copies, negative charges, unknown patients and providers, never-closed and impossible stays, empty visits, specialty disagreements, unknown departments, unmerged namesakes, payment statuses that contradict the amount paid), rows the summaries cannot place in a month (visits with no admission date, bills with no usable billing date), the headline answers (both readmission rates, share written off, number of pairs) and the code lists. A rate that cannot be computed is saved as empty and shown as "not measured", never as 0 |
| The check | `etl.trust_check()` in `sql/03_reporting/refresh/00_functions.sql` | Compares the latest successful refresh with the previous one using plain rules: the refresh failed or is stuck; figures are older than 26 hours; the refresh took twice as long; a volume shrank or moved by more than 10 %; a known problem rose by more than 5 %; any row was newly left out of a summary; a headline rate moved by more than 1 point; a code, specialty or department appeared or disappeared |
| The page | `sql/05_trust_check/trust_check_page.sql`, `scripts/trust_check.ps1` | Writes `reports/trust_check.html` (always the latest) and a dated copy. It prints the verdict, and its exit code is 0 for OK and 2 for USE WITH CARE |
| Automation | `scripts/run_refresh.ps1` | The nightly job rebuilds the page after every run, so it is waiting each morning |
| Proof | `tests/run_trust_check_test.ps1`, evidence in `evidence/improvement/` | On a throwaway copy: two refreshes with nothing changed must give OK; then the copy is broken the way real feeds break, and the page must say USE WITH CARE and name each problem |

**What the test showed** (`tests/run_trust_check_test.ps1`; full output in `evidence/improvement/trust_check_test.txt`, both pages saved beside it):

- **With nothing changed between two refreshes:** all 29 checks OK, no false alarms.
- **After breaking the copy, five checks flagged, each pointing at a real cause:**

| What was broken (test copy only) | What the page flagged |
|---|---|
| One hospital's August visits did not arrive | Visits 138,688 → 136,395. Bills for visits that do not exist 310 → 2,555 (the missing visits' bills became orphans) |
| A billing feed sent 500 lines twice | Duplicate bill copies dropped 420 → 920. Total billed is unchanged, because the duplicates are dropped, so the page shows the cause even though the money figure is protected |
| A new system wrote "I10" as "I-10" | Diagnosis codes in use 20 → 21 and pairs 300 → 315 (the stray code shows up as `I-1.0`) |
| Another wrote it as "i10 " (lower case, trailing space) | Nothing to flag: the cleaning rule already turns it back into `I10` |

## What it is worth to Efua

- **She can quote a figure knowing it was checked that morning.** Without that, a wrong readmission rate or revenue figure could reach the board after a broken feed. The page is the difference between "the system says 6.05 %" and "the system says 6.05 %, and last night's data passed 29 checks".
- **No single analyst is needed to vouch for the numbers.** Anyone can open one page. This removes the one-person dependency she cancelled the previous contract over.
- **Problems are caught at source, while they are small.** A rise in duplicate bills or unknown providers shows up the morning after it starts, not months later in a reconciliation. The clinical team can fix the feed before it distorts a quarter.
- **The nightly window is watched.** If the refresh starts taking twice as long, the page says so before it outgrows the night.

## What it cost

- **Build:** done inside this engagement: one table, one function, one page script and one test. No extra budget was needed.
- **Nightly running cost:** 0.6–2.4 s for the measurements (23 at the time) on the 1× sample, within a refresh of about 30 s (refresh runs 13 and 14: `evidence/improvement/refresh_run13_log.txt`, `refresh_run14_log.txt`). At scale, final code with 26 measurements: **2.9 s at 4×** (of a 1 min 24 s refresh) and **9.9 s at 12×** (of 4 min 24 s), from the step times in `evidence/layer/x4/refresh.txt` and `x12/refresh.txt`. Building the page takes well under a second.
- **New products:** none. It is PostgreSQL plus a PowerShell script that writes an HTML file.
- **Upkeep:** the rules live in one function. If a rule cries wolf (for example, at month-end), changing its percentage is a one-line edit.
- **Limits, stated honestly:**
  - The page compares each night only with the night before. A slow drift of a few percent a night would not trip a rule, so reading the "Previous" column once a week catches it.
  - The rules' thresholds are starting points, not tuned against months of real history.
  - The page is a file, not a website. It works for one team; a shared dashboard would be a next step.
