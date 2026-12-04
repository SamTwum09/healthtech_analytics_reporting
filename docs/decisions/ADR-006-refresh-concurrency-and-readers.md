# ADR-006: Only one refresh runs at a time, and a second one exits and logs that it was skipped; tables are rebuilt alongside the live ones and swapped in at the end

- **Status:** Accepted
- **Date:** 2026-12-02
- **Decision owner:** Samuel Twum
- **Refines:** ADR-003. The nightly rebuild is still all-or-nothing, but it now happens in two steps: build, then switch. Only the switch step has to be a single transaction.

## Context

The reporting layer is fully rebuilt every night (ADR-003). Efua wants the refresh to run on a documented schedule that any analyst can trigger, not something only one person knows how to operate. Two things can go wrong:

1. **Two refreshes overlap.** For example, an analyst runs one by hand while the 02:00 job is still going. They could interleave and leave tables built from different moments.
2. **Someone opens a report during a refresh.** In PostgreSQL, emptying a table (`TRUNCATE`) takes the strongest lock there is. If the refresh emptied and reloaded the live tables inside one transaction, every report would wait for the whole rebuild. Deleting rows instead leaves dead rows behind and slows the rebuild.

## Decision

**One refresh at a time.**
- The refresh starts by calling `pg_try_advisory_lock` with a fixed key. This is a named lock that PostgreSQL keeps for the refresh.
- If another session already holds the lock, the new run writes `skipped: refresh already running` to the refresh log and exits without doing any work.
- PostgreSQL releases the lock automatically when the session ends, including after a crash. It cannot be left stuck.

**Build alongside, swap at the end.**
- **Build.** Each rebuilt table (`dim_person`, `map_patient_person`, both facts, both bridges and the four summaries) is loaded into a new copy, for example `fact_encounter__new`. The copy then gets its indexes and constraints, and is checked against row-count tests. Reports keep reading the live tables during this step.
- **Swap.** One short transaction renames every live table to `__old` and every `__new` table to its live name. Readers switch from last night's data to tonight's all at once, so they never see a mix. Renaming is a catalogue change, not a data copy, so the swap itself is quick.
- **Clean up.** The `__old` tables are dropped after the swap. If anything fails before the swap, the `__new` tables are dropped instead, the live tables are untouched, and the failure is logged.
- **Not swapped:** `dim_provider`, the provider history (ADR-004). It is changed in place with small inserts and updates inside the swap transaction, and is never emptied or rebuilt.

**Implementation note (2026-12-02).** The small reference dimensions (`dim_specialty`, `dim_department`, `dim_diagnosis`, `dim_procedure`) and `dim_date` are **persistent**, not swapped. The refresh adds new rows and corrects names, and never deletes. The reason is that `dim_provider` (the history table, which is never swapped) has foreign keys to specialty and department. A foreign key follows the table it was created against, so swapping those tables would break the link every night.

**How the transactions are arranged (as built, `sql/03_reporting/04_refresh.sql`).**
1. **Staging.** The 8 clinical tables are copied in **one short transaction of their own**. postgres_fdw reads them all from the same consistent snapshot of the clinical database, and committing straight away means nothing is left open on the clinical side.
2. **Build, check and swap.** These run in **one transaction**. Readers are not affected while the `__new` copies are built and checked, because they keep reading the live tables. The exclusive locks are taken only by the final renames, just before the commit. If anything fails, everything is undone, including that night's provider-history changes.
3. **Logging a failure.** A run that stops with an error leaves its log row marked `running`, because that row is written outside the build transaction. The nightly job (`run_refresh.ps1` or `run_refresh.sh`) sees psql's error code and runs `06_mark_failed.sql` straight away: it takes the lock, so it cannot touch a run still going, marks the row `failed` with its end time, and deletes the copy of patient names. A run killed outright (server restart) is still marked `failed` by the next run, which holds the lock and so knows that run is dead. Tested by `tests/run_failure_test.ps1`.

**Naming rule.** Every swapped table, index and named constraint ends with the suffix (`__new`). The swap can then rename each one by removing the suffix. Index names must be unique across a schema, so a leftover `__new` index would block the next night's build.

## Alternatives considered

### Raise the isolation level to Serializable and retry

- **How it would work:** each refresh runs at `SERIALIZABLE`. When two overlap, PostgreSQL aborts one with error `40001`, and the job catches that and runs it again after the other commits.
- **Why it is attractive:** it is correct for any interleaving, not only the ones anticipated, and needs no separate lock.
- **Why rejected:** it only works if the retry is actually written and tested, which is more code for a case a lock handles more plainly. A full rebuild aborted near the end also wastes minutes of work (6 min 34 s at 12×) before retrying. And it protects only the data, not the run log, which is where the unguarded test actually went wrong.

### Make the writes conflict-free (unique keys + `INSERT … ON CONFLICT`)

- **How it would work:** every reporting table has a real unique key (the grain gives one: one row per visit, per bill line, per visit and code) and the load upserts, so two concurrent loads converge on the same rows instead of duplicating them.
- **Why it is attractive:** it is the strongest protection under concurrency, and the unique keys exist anyway: every rebuilt table has a primary key at its grain.
- **Why rejected:** it suits a load that writes into the live tables. This design builds new copies and swaps them, so there is nothing for two loads to collide on row by row. Two runs would still each do the whole rebuild, and the run log would still be wrong. The primary keys are kept, and would make this the right choice if the design ever moved to incremental loading (ADR-003, "What would make me revisit this").

### Second refresh waits, then runs (`pg_advisory_lock`)

- **How it would work:** the refresh calls `pg_advisory_lock`, which waits until the running refresh releases the lock, then rebuilds everything again.
- **Why it is attractive:** no run is ever lost.
- **Why rejected:** it rebuilds the same data twice. If someone keeps clicking, runs pile up in a queue. Nothing new is gained by running again straight away.

### A "refresh running" flag in a table

- **How it would work:** the refresh sets a "running" row in a control table at the start, clears it at the end, and refuses to start while it is set.
- **Why it is attractive:** it is easy to see and query.
- **Why rejected:** if a refresh crashes, the flag stays set and blocks every later refresh until someone clears it by hand. That is the one-analyst dependency Efua wants to avoid.

### Empty and reload the live tables in one transaction

- **How it would work:** one transaction empties each live table (`TRUNCATE`) and reloads it in place.
- **Why it is attractive:** it is the simplest code.
- **Why rejected:** every report freezes for the whole rebuild. That rebuild will be measured at 4× and 12×, and it grows with the data.

### Delete and re-insert inside the live tables

- **How it would work:** one transaction deletes every row of each live table and inserts the new rows.
- **Why it is attractive:** readers are not blocked.
- **Why rejected:** every night leaves a full table's worth of dead rows behind, so tables grow and slow down until they are vacuumed. The rebuild itself is also slower.

## Evaluation: what the lock protects, what it does not, and why it was chosen

**Tested without the lock** (`tests/run_race_test.ps1`, on a throwaway copy; the lock was bypassed with a test-only switch that the real database refuses). Evidence: `evidence/race/race_test.txt`, plus the server log.

Two refreshes, runs 2 and 3 in the run log, were started a second apart:

| Time (UTC) | What happened |
|---|---|
| 16:35:10 | Run 2 copies the source into the staging tables. |
| 16:35:11 | Run 3 starts. It finds run 2 marked "running", takes it for dead and stamps it *"interrupted"*. It then copies the source into the **same staging tables**, while run 2 is building from them. |
| 16:35:12 | **Deadlock.** Run 3 waits for a row of the specialty table that run 2 holds; run 2 waits for a lock that run 3 holds. PostgreSQL kills run 3 (server log: `ERROR: deadlock detected`, on the insert into `dw.dim_specialty`). |
| 16:35:23 | Run 2 swaps its tables in and records "succeeded". |

What that left behind:

- **One run killed.** Run 3's work was undone, but its log row stayed on "running" until the next refresh marked it "failed".
- **A run log that contradicts itself.** Run 2's row says both "succeeded" and "interrupted".
- **The figures were still right**: 138,688 visits, GH₵264,401,386.41 billed, readmission rate 6.05 %, 319 provider versions, all matching the guarded run and the source.

The same test on a second test environment went differently: no deadlock, run 3 waited, then both runs succeeded, so the work was done twice. **Without the lock, the outcome depends on timing.** That is the strongest argument for the lock: a nightly job whose result depends on a race cannot be documented or trusted.

The figures were right this time; I have not shown they always would be. Run 3 was replacing the staging copies one second after run 2 had filled them. Here the deadlock stopped it first, but I cannot rule out a timing where one run builds from copies the other is halfway through replacing.

**With the lock** (runs 4 and 5): run 5 recorded "skipped" and stopped. Run 4 succeeded, the log stayed true, nothing ran twice and nothing was killed. A check that the real clinical database was untouched gave the same fingerprint before and after.

**So the evaluation is this:**

- The **transactions** (build alongside, swap in one step, undo on failure) are what protected the figures in this test.
- The **lock** removes the race altogether. It protects the run log, the staging copies and the night's time, and makes the outcome the same every night.
- **Cost:** a second run started by mistake is skipped, not queued. If someone starts a refresh while the 02:00 run is going, theirs does nothing, and they rerun it afterwards if they need newer data.

**Why that trade:** for Dr Mensah, a late figure costs less than a wrong one. A run log that says a failed night succeeded is how a wrong figure reaches the board unnoticed, because the morning trust check reads that log.

## Consequences

- **What this buys:**
  - Anyone can start a refresh without checking first; the worst outcome is a logged skip. Tested: a second refresh started 2 s into the first was logged `skipped`.
  - Reports never freeze. Tested: a report during a build answered in 1.2 ms, with the previous data.
  - A failed build leaves last night's data in place. Seen during development: two early test runs failed, rolled back, and the next run recorded them as failed.
- **What this costs:**
  - The refresh must create indexes and constraints on each new copy and swap every table together. Foreign keys are added after loading (optimisation 1), which halved the refresh time.
  - For a short time each night, disk space holds two copies of the rebuilt tables.
  - Must stay true: every rebuilt table is swapped in the same transaction, provider history is never in the swap set, and every run writes a row to the refresh log.
- **What it costs the client if I am wrong:**
  - If a very long ad-hoc query is running at swap time, the swap retries 3 times (5 s timeout each) and then fails, so that night's refresh is lost and the data is one day older. The log shows it.
  - A refresh that stops with an error is marked `failed` at once by the nightly job. Only a run that is killed outright, or one started by hand without the nightly job, is left `running` until the next run marks it `failed`; the trust-check page flags it after 2 hours.
- **What would make me revisit this:**
  - The doubled disk space during a refresh becoming a problem at larger scale.
  - A need for more than one refresh a day.
  - A scheduler that can itself record failures immediately.

## What this survives

- **The 02:00 job and a manual run starting together:** one runs, the other logs "skipped" (tested: `evidence/refresh_tests/concurrency_and_readers.txt`).
- **A crash halfway through the build:** the lock is released automatically, the half-built `__new` tables are dropped at the next run, and readers still see last night's data.
- **A report running during the swap:** renaming a table needs a brief exclusive lock. The swap waits for reports already running to finish, and new reports wait for the swap. Reports on the summaries take 0.6–2.1 ms (`docs/measurement_report.md`), and the swap itself took 0.0–0.2 s in every measured run. The swap sets a `lock_timeout`, so a long-running ad-hoc query cannot hold it up: the swap retries, and if it still cannot get the lock, it fails cleanly and logs the reason. Readers see either the old tables or the new ones, never a mix.
- **Growth to 12× and beyond:** the build gets longer, but readers never wait for it. Only the extra disk space grows.
