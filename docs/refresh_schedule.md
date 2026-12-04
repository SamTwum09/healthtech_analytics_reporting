# Nightly refresh: schedule, diagram and rationale

The reporting layer is rebuilt from the clinical data **every night at 02:00**. Anyone can also start it by hand at any time with `powershell -ExecutionPolicy Bypass -File scripts\run_refresh.ps1`. Nothing about it depends on one person.

![Nightly refresh flow](erd/refresh_flow.png)

Diagram source: `docs/erd/refresh_flow.mmd`.

## The schedule

| | |
|---|---|
| **When** | Every night at 02:00, outside business hours. The time is an assumption, to be confirmed with the DBA |
| **What runs it** | Windows Task Scheduler runs `scripts/run_refresh.ps1`. Registering the task takes three lines (README, "Refresh: tests and nightly schedule") |
| **In production** | In this lab the job is scheduled on my laptop, which is only on when I am. In production it belongs on the database server itself, under a service account rather than a person's login, so it runs whether or not anyone is at work. The SQL does not change. Only the wrapper does: `scripts/run_refresh.ps1` is for Windows and reaches the database through Docker Compose; `scripts/run_refresh.sh` is the same job for a Linux server (psql directly, scheduled by cron, the password in the service account's `~/.pgpass`). Both are tested by `tests/run_failure_test.ps1`, the Linux one inside the lab container |
| **What it runs** | `sql/03_reporting/04_refresh.sql`, one readable file per step in `sql/03_reporting/refresh/` |
| **How long it takes** (measured) | 15–33 s on the 1× sample · **58 s to 1 min 24 s at 4×** (today's size) · **4 min 14 s to 4 min 24 s at 12×** (three times that), three runs each with the final code; an earlier version took up to 6 min 34 s at 12× when the laptop was busier, so plan on that |
| **Where to look afterwards** | `reports/trust_check.html` (the morning page) · `logs/refresh_<date>.txt` (full output) · `etl.refresh_log` (every run: succeeded, skipped or failed) · `etl.refresh_step` (time of each step) |

## Why it works this way

| Choice | Rationale | Decision note |
|---|---|---|
| **Read the clinical data once, quickly, through a read-only login** | The clinical system must never be touched. The read-only login cannot change anything (tested: writes refused), and copying all 8 tables in one short read takes a single consistent snapshot, then leaves the clinical system alone | ADR-005 |
| **Rebuild everything, every night** | The clinical system records no "last changed" time, so a refresh that loaded only new rows would silently miss corrections to old ones. A full rebuild always matches the source | ADR-003 |
| **Never rebuild provider history** | Where a doctor worked in the past exists only in the reporting layer. The refresh only closes a version when something changes and opens a new one. Tested on a throwaway copy | ADR-004 |
| **Build alongside, then swap** | Reports keep reading last night's tables while tonight's are built. The swap takes milliseconds. Tested: a report run during the build answered in about 1 ms | ADR-006 |
| **All or nothing** | If any step fails, everything is undone and the live tables are untouched. A half-loaded set of figures can never be seen | ADR-006 |
| **Seven checks before the swap** | Every visit, patient and cent must be accounted for, and each summary must add back to its source. A failed check stops the swap. One caught a real bug during the build | `sql/03_reporting/refresh/80_checks.sql` |
| **One at a time** | A second run started while one is going records "skipped" and stops. Tested without this lock on a throwaway copy: the second run was killed by a deadlock, its log row stuck on "running", and the first run's row became contradictory. The figures stayed right, but the outcome depended on timing (`evidence/race/race_test.txt`) | ADR-006 |
| **Morning trust check** | After every run, a one-page check compares tonight with last night and says OK or USE WITH CARE | `docs/improvement.md` |

## What happens when it goes wrong

| Situation | What the system does | What a person sees and does |
|---|---|---|
| Refresh fails part-way (bad data, server restart) | Everything is undone; the reports keep last night's figures | The nightly job exits with an error code and records the run as failed at once (`sql/03_reporting/06_mark_failed.sql`), so the page built straight after says USE WITH CARE and names the failed run; it also deletes the copy of patient names the run left behind. A run killed outright (server restart) is recorded as failed by the next run, and the page flags data more than 26 hours old or a run stuck as "running". Tested by `tests/run_failure_test.ps1`. Fix the cause and run `scripts\run_refresh.ps1` again: re-running is always safe |
| Someone starts a refresh while one is running | The second one stops and records "skipped" | Nothing to do |
| A data feed breaks (duplicates, missing visits, a new code spelling) | The refresh succeeds, because the data is valid, just wrong | The morning page says USE WITH CARE and names the item. Tell the clinical team before quoting the figure |
| The refresh starts taking much longer | It still finishes | The morning page flags any run twice as long as the previous one, an early warning before the night is outgrown |

## Why this is not another black box

Efua turned down the contractor's solution because it was unreadable stored procedures. This one is also SQL, so the difference has to be visible, not claimed:

| The contractor's version | This version |
|---|---|
| Logic hidden inside procedures stored in the database | Every step is a plain file in the folder, named after what it does (`20_reference_dims.sql`, `30_provider_history.sql`, ... `80_checks.sql`), readable in any text editor. The seven small helper functions that live in the database (clean a code or a sex value, turn a date into a key, swap the tables in, record a step's time, the trust check) are all written out, with comments, in `refresh/00_functions.sql` |
| One analyst runs it | A scheduled job, with one command to run it by hand; re-running is always safe |
| No record of what happened | Every run logged with its outcome (`etl.refresh_log`) and the time of each step (`etl.refresh_step`) |
| Trust the output | Seven checks stop a wrong build before anyone sees it; a reconciliation (`sql/03_reporting/05_reconcile.sql`) accounts for every visit and cent against the source; a morning page says whether the figures are safe to quote |
| No explanation of the choices | Each design choice has a decision note in `docs/decisions/`, with the alternatives and why they were rejected |
| Only its author can run it | Running it needs one person who can read SQL and follow the README: start the database, run one command, read the morning page. Changing it (a new report, a new check) needs someone comfortable with SQL, working one named file at a time. It is a real amount of material (13 refresh steps, three logins, a link to the clinical system), so the handover should be a walk-through of the diagram and one supervised refresh with the owner named in the memo, not a folder sent by email |
