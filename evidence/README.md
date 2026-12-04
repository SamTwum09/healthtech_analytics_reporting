# evidence/: the evidence behind every figure

This folder holds only **outputs**: every number quoted in `docs/` comes from a file listed here. They were saved on my machine by the scripts in `scripts/` and the tests in `tests/`, named next to each file below. The scaled data they were measured on (`scaled/`) is git-ignored: `scale_up.py` recreates it.

| Produced by | What it writes here |
|---|---|
| `scripts/run_timings.ps1` (with `scripts/time_query.sh`) | `baseline/<scale>/`, and the timings in `layer/<scale>/` |
| `scripts/run_layer_at_scale.ps1` | `layer/<scale>/`: load, setup, refresh, reconciliation, fingerprints, then the timings |
| `scripts/save_answers.ps1` | `answers/*.csv` and `index_sizes.txt` |
| `tests/run_refresh_tests.ps1`, `tests/run_history_test.ps1` | `refresh_tests/` |
| `tests/run_race_test.ps1` | `race/` |
| `tests/run_trust_check_test.ps1` | `improvement/` |
| `tests/run_failure_test.ps1` | `failure_test/` |

## Output files

### Proof the clinical database was never changed

Every fingerprint taken on the supplied (1×) extract must match `fingerprint_before.txt` (8 tables, 50 columns, the same content hashes). The 4× and 12× fingerprints cannot match it, because the scaled source holds 4 and 12 times the rows. There the proof is that the clinical fingerprint is identical before and after the refresh at that scale.

All fingerprint files are UTF-8 with CRLF line endings. To compare two of them, ignore the first section (server version) and trailing spaces; sections 2 to 5 are the fingerprint itself.

| File | Taken | Compared with |
|---|---|---|
| `fingerprint_before.txt` | First load of the supplied extract, before anything was built | (the baseline) |
| `fingerprint_after_setup.txt` | After creating the reporting database and the read-only login | `fingerprint_before.txt`: match |
| `fingerprint_after_load.txt` | After the first full load of the reporting layer | `fingerprint_before.txt`: match |
| `fingerprint_1x_reload.txt` | After reloading the 1× sample following the scale tests | `fingerprint_before.txt`: match |
| `layer/x1/fingerprint_before_refresh.txt`, `fingerprint_after_refresh.txt` | Before and after the refresh at 1× | `fingerprint_before.txt`: match |
| `layer/x4/`, `layer/x12/` `fingerprint_before_refresh.txt`, `fingerprint_after_refresh.txt` | Before and after the refresh at 4× and 12× | each other: match (`fingerprint_compare.txt` says IDENTICAL) |
| `layer/*_before_fk_change/`, `layer/*_before_q2_lift/`, `layer/*_before_review_fixes/` `fingerprint_compare.txt` | Earlier runs at 4× and 12× | IDENTICAL before vs after |
| `refresh_tests/`, `race/`, `improvement/`, `failure_test/` `fingerprint_after_*.txt` | After each test that used throwaway copies | `fingerprint_before.txt`: match |

### Data diagnosis (1× extract)

| File | What it is | Produced by |
|---|---|---|
| `diagnosis_1x.txt` | Every diagnosis check, d01–d08. Patient names and birth dates are not printed (data minimisation) | `sql/02_diagnosis/run_diagnosis.sql` |
| `diagnosis_effects_1x.txt` | How much each finding moves the four answers (d09) | `d09_effects.sql` |
| `diagnosis_reconciliation_1x.txt` | **Diagnosis** reconciliation: where every encounter and bill goes, before any reporting layer existed (d10) | `d10_reconciliation.sql` |
| `recoverability_1x.txt` | How much provider department history can be recovered (d11) | `d11_provider_history_recoverability.sql` |
| `person_merge_check_1x.txt` | Whether the duplicate-patient merge could have joined two different people | `tests/sql/t_person_merge_check.sql` |

### Reporting layer build checks

| File | What it is |
|---|---|
| `setup_check.txt` | The read-only login: what it can read, and its write attempts refused |
| `analyst_probe.txt` | The analyst login: reads the reports, refused everything else (`tests/sql/t_analyst_probe.sql`) |
| `etl_probe.txt` | The pipeline login: not a superuser, reads clinical data only through the read-only link, cannot change it (`tests/sql/t_etl_probe.sql`) |
| `ddl_check.txt` | Tables, foreign keys and the provider-history overlap guard after creating the tables |
| `layer_reconcile_first_load_1x.txt` | **Layer** reconciliation after the first load: every visit, patient and cent in the layer against the source (`sql/03_reporting/05_reconcile.sql`). Not the same as `diagnosis_reconciliation_1x.txt` above |
| `index_sizes.txt` | Size of every reporting table and index |
| `scale_check_x4.txt`, `scale_check_x12.txt` | The scaled data keeps the sample's proportions |

### Timings

| Folder | What it holds |
|---|---|
| `baseline/x4/`, `baseline/x12/` | The four questions on the clinical schema as it stands: `summary.csv`, raw runs, plans |
| `layer/x4/`, `layer/x12/` | Final runs on the reporting layer: Q1–Q5 timings, refresh log with step times, reconciliation |
| `layer/x1/` | Back on the 1× sample: refresh and reconciliation only (no timings) |
| `copy_no_indexes/x4/`, `copy_no_indexes/x12/` | The throwaway copy (`clinical_test`) timed as loaded, just before the indexes were added: `summary.csv`, raw runs, plans |
| `indexes_only/x4/`, `indexes_only/x12/` | The "just add indexes" alternative, on the same copy, timed straight after: `indexes.txt` (build time and size), `summary.csv`, raw runs, plans, and `fingerprint_compare.txt` (real clinical data IDENTICAL before and after) |
| Runs 51 and 52 in the run log (`layer/x4/reconcile.txt`) | Two refreshes started at 20:25 on 3 December, while the 4× run was reloading the clinical tables; neither was started by the scale run. Run 52 (`layer/x4/run52_refresh_log.txt`, copied from the git-ignored `logs/`) stopped at the source-contract check because the clinical tables were being recreated, was recorded as failed at once and its copied patient names deleted; run 51 was recorded as interrupted by the next run. Nothing was swapped in; run 53 is the measured 4× refresh |
| `layer/*_before_fk_change/` | Runs before optimisation 1 (foreign keys added after loading). Kept: `refresh.txt`, `summary.csv`, `fingerprint_compare.txt` |
| `layer/*_before_q2_lift/` | Earlier runs, before lift was added to Q2 and Q5 was introduced. Kept: `refresh.txt`, `summary.csv`, `fingerprint_compare.txt` |
| `layer/*_before_review_fixes/` | Refresh runs 29 (4×) and 30 (12×), 3 December 16:41 and 16:50: the runs quoted before the review fixes (written off = unpaid part, 26 trust-check measurements). Kept: `refresh.txt`, `summary.csv`, `fingerprint_compare.txt` |

### Tests

| Folder | What it holds |
|---|---|
| `refresh_tests/` | Refresh re-run identical, concurrent run skipped, readers during a build, provider history test |
| `race/` | Two refreshes without the lock and with it. `race_test.txt`: the run quoted in ADR-006 (unguarded: deadlock; guarded: skipped). `race_test_final.txt`: the same test on the final code, with its pass/fail checks |
| `improvement/` | Trust check: clean, damaged and real-data pages (`.html`, and the test's two pages rendered as `.png` for reading without a browser); `trust_check_test.txt` also checks each page names the latest run and is freshly stamped, and that the planted code spellings were handled as designed (`tests/sql/t_code_cleaning_check.sql`); refresh logs showing its cost |
| `failure_test/` | A refresh forced to fail, through `run_refresh.ps1` and the Linux `run_refresh.sh`: recorded as failed at once, page says USE WITH CARE (`windows/`, `linux/`), tables unchanged (snapshots), no patient names left; then a normal Linux run |
