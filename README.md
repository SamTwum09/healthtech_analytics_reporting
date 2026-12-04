# HealthTech Analytics — Reporting Layer Lab

> The supplied bundle (`M04_Resources.zip`) contained only `schema.sql`, `load.sql` and `data/*.csv`. Everything else in this folder (this README, `docker-compose.yml`, `.env.example`, `.gitignore`, `scale_up.py`, and everything under `docs/`, `sql/`, `scripts/`, `tests/` and `evidence/`) I wrote for this project. Paths in every document are written from this folder.

## Deliverables: where to find each one

| What the brief asks for | Where it is |
|---|---|
| The four questions answered on the clinical schema as it stands, with timings | `sql/01_baseline/`, timings in `evidence/baseline/x4` and `x12`, answers in `docs/answers.md` and `evidence/answers/clinical_q*.csv` |
| Findings memo: every problem, how detected, impact, ranked by risk | `docs/data_findings.md` (checks in `sql/02_diagnosis/`, outputs in `evidence/diagnosis_1x.txt` and others) |
| ERD of the source system and of my design | `docs/erd/source_erd.md` / `.png`, `docs/erd/reporting_erd.md` / `.png` |
| DDL on PostgreSQL | `sql/03_reporting/02_ddl_persistent.sql`, `03_ddl_rebuilt.sql` |
| Load logic with refresh behaviour, on a documented schedule | `sql/03_reporting/04_refresh.sql` and `refresh/`; schedule, diagram and rationale in `docs/refresh_schedule.md` and `docs/erd/refresh_flow.png` |
| The four questions re-answered on the layer, with timings at the default scale (4×) and at 3× it (12×), explained for a non-DBA | `docs/measurement_report.md`, `docs/answers.md`, `sql/04_reports/`, `evidence/layer/x4` and `x12` |
| Decision notes (ADRs): grain, diagnosis–procedure many-to-many, pre-computation, provider department history | `docs/decisions/ADR-001` to `ADR-004`, plus `ADR-005` (separate database) and `ADR-006` (refresh concurrency) |
| Provider history: how much is recoverable, with confidence | `docs/decisions/ADR-004-provider-department-history.md`, evidence `evidence/recoverability_1x.txt` |
| NoSQL memo | `docs/decisions/nosql_memo.md` |
| One-page memo to Dr Mensah | `docs/client_memo.md` |
| One improvement beyond the brief | `docs/improvement.md` (trust-check page; evidence in `evidence/improvement/`) |
| Proof the clinical database was never touched | `sql/00_setup/source_fingerprint.sql`; every fingerprint taken on the supplied (1×) data matches `evidence/fingerprint_before.txt`; at 4× and 12× the source holds more rows, so there each `layer/<scale>/fingerprint_compare.txt` shows the clinical data identical before and after the refresh (list in `evidence/README.md`) |
| Tests | `tests/` (PowerShell runners) and `tests/sql/`; results in `evidence/refresh_tests/`, `evidence/race/`, `evidence/improvement/` |

**Check "never touched" yourself** (with the supplied 1× data loaded; `differences: 0` means identical to the fingerprint taken before anything was built):

```powershell
docker compose exec -T db psql -X -U $env:POSTGRES_USER -d $env:POSTGRES_DB -f sql/00_setup/source_fingerprint.sql | Out-File -Encoding utf8 "$env:TEMP\fingerprint_now.txt"
"differences: " + @(Compare-Object (Get-Content evidence\fingerprint_before.txt) (Get-Content "$env:TEMP\fingerprint_now.txt")).Count
```

## What is in this folder

```
README.md            this map
docs/                every document to read: memo, findings, answers, measurement report, schedule, improvement
  decisions/         the six ADRs and the NoSQL memo
  erd/               source and reporting ERDs, refresh diagram
sql/                 the pipeline, numbered in the order it runs
  00_setup/          fingerprint (proof the clinical data is untouched), scale check
  01_baseline/       the four questions on the clinical schema as it stands
  02_diagnosis/      the data checks behind the findings
  03_reporting/      the reporting layer: setup, tables, refresh (refresh/ = one file per step), reconciliation
  04_reports/        the four questions on the reporting layer (plus q5, a new question used as a test)
  05_trust_check/    the morning trust-check page
  06_alternatives/   the "just add indexes" alternative, measured on a throwaway copy only
scripts/             what you run: nightly refresh, trust check, timing harness, answer export
tests/               test runners; tests/sql/ holds their SQL (anything that changes data runs only on *_test copies)
evidence/            every saved output behind a figure in docs/; evidence/README.md explains each file
schema.sql, load.sql, data/        supplied, unchanged (data/ is not in the repository: patient data)
docker-compose.yml, .env.example   the database server; .env.example lists the six settings (Setup step 1)
scale_up.py                        grows the extract for timing (default 4x)
scaled/, logs/, reports/           generated, git-ignored
```

The supplied files are kept **exactly as received** and are never edited.

## Prerequisites (Windows)

- Docker Desktop with the WSL 2 backend, running (tested with Docker 29.9.2 and Compose v5.6.1).
- Windows PowerShell 5.1, built into Windows: every script was written for and tested with it (5.1.26100). PowerShell 7 was not tested.
- No local PostgreSQL install is needed: `psql` runs inside the container.

## Setup

Run every command from this folder in PowerShell.

**The patient data is not in the repository.** `data/` (the eight supplied CSVs) holds patient names and birth dates, so it is excluded by `.gitignore`. Copy the `data/` folder from the supplied bundle (`M04_Resources.zip`) into this folder before step 4. It must hold these eight files: `billing.csv`, `departments.csv`, `diagnoses.csv`, `encounters.csv`, `patients.csv`, `procedures.csv`, `providers.csv`, `specialties.csv`. To catch a partial copy (prints any missing file; no output means all eight are there):

```powershell
"billing","departments","diagnoses","encounters","patients","procedures","providers","specialties" | Where-Object { -not (Test-Path "data\$_.csv") }
```

```powershell
# 1. Your private settings: six values (listed in .env.example), stored as Windows user environment
#    variables so they stay on this computer (a .env file in this OneDrive folder would be uploaded).
#    Run once, then OPEN A NEW PowerShell window so it sees them.
#    CAUTION: never type a real password inside a command. PowerShell saves every command you type to a
#    history file on disk. The loop below asks for each password at a prompt instead (input hidden, not saved).
[Environment]::SetEnvironmentVariable("POSTGRES_USER", "healthtech", "User")
[Environment]::SetEnvironmentVariable("POSTGRES_DB", "healthtech", "User")
foreach ($name in "POSTGRES_PASSWORD", "REPORTING_READER_PASSWORD", "REPORTING_ETL_PASSWORD", "REPORTING_ANALYST_PASSWORD") {
    $secure = Read-Host "$name (a different password for each)" -AsSecureString
    [Environment]::SetEnvironmentVariable($name, [Net.NetworkCredential]::new("", $secure).Password, "User")
}
#    (PG_PORT is optional: set it only if port 5432 is already taken.)

# 2. Start the server and wait until it reports "healthy"
docker compose up -d
docker compose ps

# 3. Confirm version and limits
docker compose exec db psql -U $env:POSTGRES_USER -d $env:POSTGRES_DB -c "SELECT version();"
docker inspect healthtech_pg --format "CPUs={{.HostConfig.NanoCpus}} Memory={{.HostConfig.Memory}}"

# 4. Create the clinical schema and load the extract (supplied scripts, unchanged)
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 -f schema.sql'
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 -f load.sql'

# 5. Fingerprint the untouched source and keep the output
New-Item -ItemType Directory -Force evidence | Out-Null
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -f sql/00_setup/source_fingerprint.sql' | Out-File -Encoding utf8 evidence/fingerprint_before.txt
Get-Content evidence/fingerprint_before.txt
```

If you chose a different `POSTGRES_USER` / `POSTGRES_DB`, replace `healthtech` in step 3 accordingly (the `sh -c` commands read them from the container automatically). If a value is missing, `docker compose up` stops and names it.

## Scaling the data (for timings)

The supplied CSVs are a sample. Timings are reported at the default factor (4x) and at 3x that (12x).
Data-quality findings are counted on the supplied 1x extract (see the limitation in `scale_up.py`).

```powershell
# 1. Generate (no local Python needed: runs in a throwaway container). ~10-30 s each.
#    Deterministic: scale_up.py uses no randomness (it copies rows with shifted IDs), so there is no seed;
#    regenerating gives byte-identical CSVs (checked 2026-12-04: all eight files identical at 4x).
docker run --rm -v "${PWD}:/lab" -w /lab python:3.12.16-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016 python scale_up.py --factor 4
docker run --rm -v "${PWD}:/lab" -w /lab python:3.12.16-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016 python scale_up.py --factor 12

# 2. Load one scale into the clinical schema (supplied schema.sql and load.sql, unchanged).
#    load.sql reads data/<table>.csv relative to psql's folder, so run it from scaled/x4.
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 -f schema.sql'
docker compose exec -w /lab/scaled/x4 db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 -f /lab/load.sql'

# 3. Check the proportions match the sample (the fingerprint at each scale is taken by
#    scripts\run_layer_at_scale.ps1, into evidence/layer/<scale>/)
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -f sql/00_setup/scale_check.sql' | Out-File -Encoding utf8 evidence/scale_check_x4.txt
```

To go back to the 1x sample: run `schema.sql`, then `load.sql` from the project folder as in Setup step 4.

## Reporting layer

The reporting layer lives in its own database, `reporting`, on the same server (ADR-005). It reads the clinical tables through `postgres_fdw` with a read-only login, `reporting_reader`. The nightly refresh runs as `reporting_etl`, which owns the reporting tables but is not a superuser and cannot change clinical data (`tests/sql/t_etl_probe.sql`); the admin login is used only for setup. Analysts and reports connect to `reporting` only, as `reporting_analyst`: a login that can read the reporting tables and nothing else (not the working copies, not the link to the clinical data, no clinical table) and cannot write anywhere. The reporting tables hold no patient names and only the year of birth. The database port is open to this computer only (`127.0.0.1` in `docker-compose.yml`).

```powershell
# 1. The three login passwords are set in Setup step 1. If you set them later, recreate the container:
docker compose up -d --force-recreate

# 2. Create the reporting database, its three logins and the link (safe to re-run; admin login)
docker compose exec -T db psql -U $env:POSTGRES_USER -d $env:POSTGRES_DB -v ON_ERROR_STOP=1 -f sql/03_reporting/01_setup.sql

# 3. Check it: 9 foreign tables, same row counts, writes refused, SELECT-only permissions
docker compose exec -T db psql -U $env:POSTGRES_USER -d reporting -f sql/03_reporting/01_setup_check.sql | Out-File -Encoding utf8 evidence/setup_check.txt
```

```powershell
# 4. Create the reporting tables (once; safe to re-run) and check them: from here on, the pipeline login
docker compose exec -T db psql -U reporting_etl -d reporting -v ON_ERROR_STOP=1 -f sql/03_reporting/02_ddl_persistent.sql
docker compose exec -T db psql -U reporting_etl -d reporting -v ON_ERROR_STOP=1 -f sql/03_reporting/03_ddl_rebuilt.sql
docker compose exec -T db psql -U reporting_etl -d reporting -f sql/03_reporting/02_ddl_check.sql | Out-File -Encoding utf8 evidence/ddl_check.txt

# 5. Refresh: the first run is the initial load; the nightly job runs the same script
docker compose exec -T db psql -U reporting_etl -d reporting -v ON_ERROR_STOP=1 -f sql/03_reporting/04_refresh.sql

# 6. Reconcile the layer against the clinical data
docker compose exec -T db psql -U reporting_etl -d reporting -f sql/03_reporting/05_reconcile.sql | Out-File -Encoding utf8 evidence/layer_reconcile_first_load_1x.txt
```

The refresh steps are separate, readable files in `sql/03_reporting/refresh/` (stage, reference dimensions, provider history, people, visits, link tables and bills, summaries, checks). Every run is recorded in `etl.refresh_log`.

The only change on the clinical side is a permission grant (connect + read) for `reporting_reader`. No clinical data or structure changes; `sql/00_setup/source_fingerprint.sql` proves it.

## Refresh: tests and nightly schedule

```powershell
# Re-runnable, one-at-a-time, readers never frozen, clinical DB untouched (about 2 minutes)
powershell -ExecutionPolicy Bypass -File tests\run_refresh_tests.ps1

# Provider department history (SCD2) on a THROWAWAY copy (clinical_test + reporting_test, deleted at the end)
powershell -ExecutionPolicy Bypass -File tests\run_history_test.ps1

# A refresh that fails: recorded as failed at once, page says USE WITH CARE, nothing changed, no patient
# names left behind. Through both nightly scripts (Windows and Linux), on a THROWAWAY copy (about 2 minutes)
powershell -ExecutionPolicy Bypass -File tests\run_failure_test.ps1

# The nightly job, run by hand (output in logs/, every run also in etl.refresh_log)
powershell -ExecutionPolicy Bypass -File scripts\run_refresh.ps1
```

**Schedule, diagram and rationale:** see `docs/refresh_schedule.md`. **Schedule:** every night at 02:00, outside business hours (assumption A9: to be confirmed with the DBA). Register it once in Windows Task Scheduler (Docker Desktop must be running and the machine awake):

```powershell
$action  = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$PWD\scripts\run_refresh.ps1`""
$trigger = New-ScheduledTaskTrigger -Daily -At 2:00am
# Stop the job if it runs longer than 2 hours; if the laptop was off at 02:00, run as soon as it is on.
$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Hours 2) -StartWhenAvailable
Register-ScheduledTask -TaskName "HealthTech reporting refresh" -Action $action -Trigger $trigger `
    -Settings $settings -Description "Nightly rebuild of the reporting layer (ADR-003)"
```

What protects the night: each step inside the refresh is limited to 30 minutes (the longest measured is 108 s at 12×), the whole job to 2 hours, and the job waits up to 10 minutes for the database before giving up with exit code 4. Logs older than 90 days are deleted automatically. If the refresh stops with an error, the job records the failure at once (`sql/03_reporting/06_mark_failed.sql`) and the trust-check page built straight after says USE WITH CARE; the reports keep the last good data.

Check it: Task Scheduler shows "Last Run Result" (0 = succeeded or skipped, 4 = database not reachable, 5 = settings from Setup step 1 missing), `logs/` holds each run's output, and `etl.refresh_log` lists every run including skipped and failed ones. Remove it with `Unregister-ScheduledTask -TaskName "HealthTech reporting refresh"`.

**On a Linux server** the same job is `scripts/run_refresh.sh` (psql directly, no Docker or PowerShell), scheduled by cron: `0 2 * * * sh /path/to/project/scripts/run_refresh.sh`. The `reporting_etl` password goes in the service account's `~/.pgpass`. It is tested by `tests/run_failure_test.ps1`, inside the lab container.

## Timing the reporting layer

The four questions are answered from the reporting layer by `sql/04_reports/q1`-`q4` (`q5` is a new question, used to test what a question without a summary costs) and timed with the same harness as the baseline (`scripts/run_timings.ps1 -Set layer`). One command per scale loads the data, renews the read-only access, refreshes the layer (and records how long that took), reconciles, fingerprints and times:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_layer_at_scale.ps1 -Scale x4
powershell -ExecutionPolicy Bypass -File scripts\run_layer_at_scale.ps1 -Scale x12
powershell -ExecutionPolicy Bypass -File scripts\run_layer_at_scale.ps1 -Scale x1    # back to the sample
```

Results: `evidence/layer/<scale>/` (summary.csv, raw timings, plans, refresh output, reconciliation, fingerprints).

## Timing the simpler alternative: indexes alone

The team's proposal to add indexes to the clinical database is measured without touching it: a throwaway copy (`clinical_test`) is loaded at the given scale, the four baseline queries are timed on it as loaded (`scripts/run_timings.ps1 -Set copy_no_indexes`), the indexes in `sql/06_alternatives/indexes_only.sql` are added and the queries are timed again (`-Set indexes_only`), back to back, the copy is deleted, and the real clinical data is fingerprinted before and after (must be IDENTICAL):

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_indexes_only.ps1 -Scale x4
powershell -ExecutionPolicy Bypass -File scripts\run_indexes_only.ps1 -Scale x12
```

Results: `evidence/copy_no_indexes/<scale>/` (before the indexes) and `evidence/indexes_only/<scale>/` (after); the comparison is in `docs/measurement_report.md` ("The simpler alternative, measured").

## Trust check: can I quote these numbers today? (improvement beyond the brief)

Every successful refresh saves 26 measurements; `etl.trust_check()` compares the latest refresh with the previous one and a one-page HTML file gives the verdict (OK / USE WITH CARE). The nightly job (`scripts/run_refresh.ps1`) rebuilds it after every run. See `docs/improvement.md`. To see the page without running anything: `evidence/improvement/trust_check_clean.png` (OK) and `trust_check_damaged.png` (USE WITH CARE, five problems named), rendered from the test's own pages.

```powershell
# Build the page now (also run automatically after every refresh); then open reports\trust_check.html
powershell -ExecutionPolicy Bypass -File scripts\trust_check.ps1

# Prove it works on a THROWAWAY copy: no false alarm on clean data; every planted problem caught (about 2 minutes)
powershell -ExecutionPolicy Bypass -File tests\run_trust_check_test.ps1
```

## Useful commands

```powershell
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"'   # interactive psql (admin)
docker compose exec db psql -U reporting_analyst -d reporting                # as an analyst: reports only
docker compose stop                                                          # stop, keep data
docker compose restart db                                                    # restart (used for cold runs)
docker compose down -v                                                       # DELETE everything and start over
```

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `port is already allocated` | Something already uses 5432 | Set the `PG_PORT` user variable to 5433 (Setup step 1), open a new window, `docker compose up -d` |
| `required variable ... is missing a value` | A setting from Setup step 1 is not set in this window | Set it, open a NEW PowerShell window, run the command again |
| A `docker compose` command fails in a window although the database is healthy | The window was opened before the settings were saved, so it does not have them. (The nightly job loads them itself, and stops with exit code 5 naming any that are missing.) | Open a new PowerShell window, or load them into this one: `"POSTGRES_USER","POSTGRES_PASSWORD","POSTGRES_DB","REPORTING_READER_PASSWORD","REPORTING_ETL_PASSWORD","REPORTING_ANALYST_PASSWORD" \| ForEach-Object { [Environment]::SetEnvironmentVariable($_, [Environment]::GetEnvironmentVariable($_, "User"), "Process") }` |
| `could not open file "data/…csv"` | psql not running in `/lab` | Use the `docker compose exec db sh -c …` form above; check the folder is shared with Docker Desktop |
| `could not resize shared memory segment` | Docker shared memory too small | Already raised to 256 MB in `docker-compose.yml`; restart the container |

## Notes

- Save command output with `Out-File -Encoding utf8` rather than `Tee-Object`: Windows PowerShell 5 writes UTF-16 by default, which other tools read badly.
- The project folder is inside OneDrive. Large generated files (scaled data) go in git-ignored folders; consider pausing OneDrive sync while generating them.

## Status

Complete (last verified 2026-12-04). Every phase was run and verified on my container at 1×, 4× and 12×; the evidence for each deliverable is listed in "Deliverables: where to find each one" above.
