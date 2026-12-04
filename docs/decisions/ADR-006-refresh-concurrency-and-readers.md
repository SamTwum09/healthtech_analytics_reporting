# ADR-006: Only one refresh runs at a time, and a second one exits and logs that it was skipped; tables are rebuilt alongside the live ones and swapped in at the end

- **Status:** Accepted
- **Date:** 2026-12-02 (shortened 2026-12-04; decision unchanged)
- **Decision owner:** Samuel Twum
- **Refines:** ADR-003. The nightly rebuild is still all-or-nothing, but in two steps: build, then switch.

## Context

The layer is rebuilt every night (ADR-003), and Efua wants any analyst to be able to start a refresh. Two things can go wrong: **two refreshes overlap** (a manual run during the 02:00 job) and interleave, leaving tables built from different moments; and **a report opens during a refresh**: emptying a live table (`TRUNCATE`) takes the strongest lock, so every report would wait for the whole rebuild, while deleting rows leaves dead rows that slow the tables down.

## Decision

- **One refresh at a time.** The refresh first takes a named PostgreSQL lock (`pg_try_advisory_lock`). If another run holds it, the new run logs `skipped: refresh already running` and exits. PostgreSQL releases the lock when the session ends, even after a crash, so it can never be left stuck.
- **Build alongside, swap at the end.** Every rebuilt table (`dim_person`, `map_patient_person`, both facts, both bridges, the four summaries) is loaded into a `__new` copy, indexed and checked while reports keep reading the live tables. One short transaction then renames live → `__old` and `__new` → live, so readers switch from last night's data to tonight's all at once, never a mix. The old copies are dropped; on any failure before the swap, the new ones are dropped and the live tables are untouched.
- **Not swapped:** the provider history `dim_provider` (ADR-004), changed in place inside the swap transaction, and the small reference dimensions (specialty, department, diagnosis, procedure) and `dim_date`, which only gain rows or corrected names. `dim_provider` points to specialty and department by foreign key, and a foreign key follows the table it was created on, so swapping those would break it every night.
- **Transactions** (`sql/03_reporting/04_refresh.sql`): (1) the 8 clinical tables are copied in one short transaction of their own, from one consistent snapshot, leaving nothing open on the clinical side; (2) build, checks and swap are one transaction, with exclusive locks only at the final renames, so any failure undoes everything, including that night's provider-history changes; (3) a run that stops with an error is marked `failed` at once by the nightly job (`06_mark_failed.sql`), which also deletes the copied patient names. A run killed outright is marked `failed` by the next run (`tests/run_failure_test.ps1`).
- **Naming rule:** every swapped table, index and constraint ends in `__new`, so the swap renames by removing the suffix, and no leftover name blocks the next night.

## Alternatives considered

| Option | Attractive because | Rejected because |
|---|---|---|
| `SERIALIZABLE` isolation and retry | Correct for any interleaving, no lock | Needs retry code written and tested; a rebuild aborted near the end wastes minutes (6 min 34 s at 12×); protects the data but not the run log |
| Conflict-free writes (unique keys + `INSERT … ON CONFLICT`) | Strongest protection when loading into live tables | This design builds copies and swaps them, so nothing collides row by row; two runs would still both rebuild and the log would still be wrong. The keys exist anyway and suit a future incremental load |
| Second run waits, then runs (`pg_advisory_lock`) | No run is lost | Rebuilds the same data twice; repeated clicks queue up runs |
| A "running" flag in a table | Easy to see | A crash leaves the flag set and blocks every later refresh until someone clears it by hand: the one-analyst dependency Efua wants gone |
| Empty and reload the live tables | Simplest code | Every report freezes for the whole rebuild |
| Delete and re-insert in the live tables | Readers not blocked | A full table of dead rows every night; slower rebuild |

## Evaluation: the lock was tested, not assumed

`tests/run_race_test.ps1` starts two refreshes a second apart on a throwaway copy, first **without** the lock (bypassed by a test-only switch the real database refuses), then with it (`evidence/race/`).

- **Without the lock, the outcome depended on timing.** In the run quoted in `evidence/race/race_test.txt`, the second run took the first for dead and marked it "interrupted", then replaced the staging copies the first was building from; PostgreSQL detected a deadlock and killed the second run. The run log ended up contradicting itself: one run both "succeeded" and "interrupted". On another environment there was no deadlock: the second run waited, and both rebuilt everything. The figures were right both times, but I cannot rule out a timing where one run builds from copies the other is halfway through replacing.
- **With the lock:** the second run logged "skipped" and stopped; the first succeeded; nothing ran twice, the log stayed true, and the clinical fingerprint was identical before and after.

So the **transactions** protect the figures, and the **lock** removes the race altogether: it protects the run log, which the morning trust check reads, and makes every night the same. For Dr Mensah a late figure costs less than a wrong one, and a log that calls a failed night a success is how a wrong figure reaches the board.

## Consequences

- **Buys:** anyone can start a refresh without checking first (worst case, a logged skip); reports never freeze (tested: a report during a build answers in under 2 ms, on the previous data: `evidence/refresh_tests/concurrency_and_readers.txt`); a failed build leaves last night's data in place.
- **Costs:** a second run started by mistake is skipped, not queued; indexes and constraints are built on every new copy; disk briefly holds two copies of the rebuilt tables.
- **If I am wrong:** a very long ad-hoc query at swap time makes the swap retry 3 times (5 s timeout each) and fail, so that night's data is one day old, and the log and trust check say so.
- **Survives:** the 02:00 job and a manual run together (one skips: `evidence/refresh_tests/concurrency_and_readers.txt`); a crash mid-build (lock released, half-built copies dropped next run, readers on last night's data); a report during the swap (it waits a moment: the swap took 0.0–0.2 s in every measured run); growth to 12× and beyond (the build lengthens; readers never wait for it).
- **Revisit when:** the doubled disk space during a refresh matters, more than one refresh a day is needed, or the scheduler can record failures itself.
