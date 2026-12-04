# ADR-005: The reporting layer is a separate database on the same PostgreSQL server, reading the clinical database at night through a read-only link

- **Status:** Accepted
- **Date:** 2026-12-02 (shortened 2026-12-04; decision unchanged)
- **Decision owner:** Samuel Twum

## Context

The brief allows "a separate schema or database on existing infrastructure", and requires that the clinical database is **never touched** and that everything stays on PostgreSQL. Today the DBA blocks analysts by day because their queries slow bedside systems. So the question is not only where the tables live but **who connects to what**: if analysts still log in to the clinical database, "untouched" depends on everyone behaving; if they cannot log in to it at all, it is enforced. `postgres_fdw`, a standard PostgreSQL extension that lets one database read another's tables, is available in the PostgreSQL 16.15 image (checked 2026-12-02). It is not a new product.

## Decision

A separate database, `reporting`, on the existing server.

1. **Read-only login on the clinical side.** `reporting_reader` gets only `CONNECT`, `USAGE` on schema `clinical` and `SELECT` on its tables. **Disclosure:** this grant is the one change on the clinical side. It changes permissions, not data or structure, so the fingerprint (which covers structure, indexes and contents) does not show it; it is recorded here instead (`sql/03_reporting/01_setup.sql`).
2. **Reading.** Inside `reporting`, the clinical tables appear as read-only foreign tables in schema `src`. Only the nightly refresh reads them (ADR-003, ADR-006).
3. **Who connects where.**
   - Analysts and reports log in to `reporting` only, as `reporting_analyst`: read the reporting tables (`dw`), nothing else, no writes (`tests/sql/t_analyst_probe.sql`).
   - The refresh runs as `reporting_etl`: owns the reporting tables, not a superuser, reaches clinical data only through the link (`tests/sql/t_etl_probe.sql`). The admin login only sets things up.
   - Reporting tables keep no patient names and only the year of birth. Names are copied into `etl.stg_patients` only during a refresh, to match duplicate patients (F-02), and deleted when it ends or fails (a run killed outright: by the next run). Only the pipeline and admin logins can read them.
   - The database port is open to this computer only; passwords are Windows user environment variables, never in the project files.
4. **Proof the clinical database is untouched:** the clinical fingerprint is identical before and after every build, refresh and test; the read-only login's write attempts are refused (`evidence/setup_check.txt`); and before each refresh a contract check compares the clinical tables' 50 columns with what the pipeline expects and stops before reading any data if one changed.
5. **Moving to a read replica later** changes one setting, the link's server address. No table, refresh step or report changes.

## Alternatives considered

| Option | Attractive because | Rejected because |
|---|---|---|
| A separate **schema** in the clinical database | Simplest build, no link | Analysts would still log in to the clinical database; "untouched" would rest on permissions inside a shared database, and the DBA's reason for blocking them would remain |
| A separate **server or read replica** | Full isolation: the refresh shares no CPU or disk with bedside care | Needs new infrastructure, ruled out this year. Recorded as the next step; this design moves there by changing one setting |

## Consequences

- **Buys:** analysts can be unblocked for the four reports, because they never connect to the clinical database; reporting backups, permissions and maintenance are separate; "never touched" rests on access rules and evidence, not trust.
- **Costs:**
  - Extra setup (extension, link, read-only login), re-run automatically after the clinical tables are reloaded (`scripts/run_layer_at_scale.ps1`).
  - The nightly copy across the link takes 21 s at 4× and 47–83 s at 12×, on the same server, at night (assumption A9).
  - **Same machine.** The four reports read tables of under 900 rows and cost almost nothing. A heavier new question on the detailed tables does not: Q5 took about 0.5 s at 4× and 3 to 7 s at 12× on one CPU (`docs/measurement_report.md`). Many of those at busy hours would compete with bedside care. I did not measure that contention.
- **If I am wrong:** if any night-time read load worries the DBA, or heavy daytime analysis grows, the original problem returns in a milder form. The answer is the replica or second server above. Until then, the four reports can run at any hour; heavy new analysis belongs out of hours.
- **Must stay true:** `reporting_reader` never gains write privileges, and nothing in the build creates, changes or writes anything in the clinical database. The setup check catches the first.
- **Revisit when:** a replica or second server becomes available, the nightly read becomes noticeable to bedside systems, or daytime analysis of the detailed tables grows.
