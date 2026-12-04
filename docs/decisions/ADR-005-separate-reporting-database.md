# ADR-005: The reporting layer is a separate database on the same PostgreSQL server, reading the clinical database at night through a read-only link

- **Status:** Accepted
- **Date:** 2026-12-02
- **Decision owner:** Samuel Twum

## Context

The brief allows "a separate schema or database on existing infrastructure". It also sets two constraints:

- The clinical database must **never be touched**.
- Everything stays on PostgreSQL, with no new products this year.

Today the DBA blocks analysts during business hours because their queries slow bedside systems. The baseline showed every report scanning whole tables and spilling to disk (`evidence/baseline/`).

So the question is not only where the tables live. It is also **who connects to what**:

- If analysts still connect to the clinical database, keeping it untouched depends on everyone behaving correctly.
- If they cannot connect to it at all, keeping it untouched is enforced by how access is set up.

Checked on my container (2026-12-02): `postgres_fdw` 1.1 is available in the PostgreSQL 16.15 image. It is a standard PostgreSQL extension that lets one database read tables from another. It is not a new product.

## Decision

The reporting layer is built in its own database, `reporting`, on the existing PostgreSQL server.

1. **Read-only login.** A dedicated login, `reporting_reader`, is granted **only** `CONNECT` on the clinical database, `USAGE` on schema `clinical` and `SELECT` on its tables. It has no write privilege of any kind. **Disclosure:** this grant is the one change made on the clinical side. It changes permissions only, not data or structure. It is the standard way a DBA gives read access, and it is made by `sql/03_reporting/01_setup.sql`. The fingerprint covers structure, indexes and contents, not permissions, so the grant is recorded here rather than hidden.
2. **Reading the clinical data.** Inside `reporting`, `postgres_fdw` exposes the clinical tables as read-only "foreign tables" in a schema `src`. The nightly refresh (ADR-003, ADR-006) is the only thing that reads them.
3. **Where analysts and reports connect.** Analysts and reports connect only to `reporting`, as a second login, `reporting_analyst`. It can read the reporting tables (schema `dw`) and nothing else: not the working copies and run log (`etl`), not the link to the clinical data (`src`), not any clinical table, and it cannot write anywhere. New tables swapped in each night stay readable through a default privilege. Proved by `tests/sql/t_analyst_probe.sql`. Only the nightly job uses the admin login.
   - **Data minimisation.** The reporting tables keep no patient names and only the year of birth: no report needs more. The full patient record (names, birth date) is copied into the working copy `etl.stg_patients` only for the length of a refresh, because matching duplicate records (F-02) needs it. The refresh empties that copy as soon as the new tables are live, so between refreshes it holds no rows. If a refresh fails, the copy stays until the next successful run; it is readable by the pipeline and admin logins only, never by analysts.
   - **Network.** The database port is published to this computer only (`127.0.0.1`), not to the local network.
   - **The pipeline's own login.** The nightly refresh runs as `reporting_etl`, which owns the reporting tables but is not a superuser, cannot create databases or logins, and reaches clinical data only through the read-only link (`tests/sql/t_etl_probe.sql`). The admin login is used only to set things up.
   - **Where the passwords live.** All six settings are Windows user environment variables, which stay on this computer. A `.env` file still works, but this project folder is in OneDrive, so a `.env` here would be uploaded to the cloud.
4. **Proof that the clinical database is untouched:**
   - `sql/00_setup/source_fingerprint.sql`: its output before the build, after the initial load and after repeated refreshes must be identical.
   - A test in which `reporting_reader` tries to insert into and update a clinical table, and must get "permission denied".
   - Before every refresh, a schema contract check compares the clinical tables' 50 columns and types with what the pipeline expects, and stops the refresh before any data is read if one is missing or has changed (`refresh/05_source_contract.sql`).
5. **Moving to a read replica later** means changing the server address in one setting: the `postgres_fdw` server definition. No table, refresh step or report changes.

## Alternatives considered

### Option 1: a separate schema in the same database

- **How it would work:** a `reporting` schema sits next to `clinical`, and the refresh reads `clinical` directly.
- **Why it is attractive:** it is the simplest build, with no link between databases.
- **Why rejected:** analysts would still log in to the clinical database. Keeping it untouched would rest on permissions inside a shared database, and the DBA's reason for blocking analysts would remain.

### Option 3: a separate server or read replica

- **How it would work:** the reporting database runs on its own machine, fed from a replica of the clinical system.
- **Why it is attractive:** full isolation. The nightly refresh shares no CPU or disk with bedside care.
- **Why rejected for now:** it probably needs new infrastructure, which the brief rules out this year. I also had only one container to test with. It is recorded as the next step in the client memo, and option 2 is built so that switching to it is a one-setting change.

## Consequences

- **What this buys:**
  - Analysts can be unblocked for the four reports, because they never connect to the clinical database (heavy new analysis is limited by the shared machine; see below).
  - Backups, permissions and maintenance of the reporting layer are separate.
  - "Never touched" is backed by access rules and evidence, not by trust. The clinical fingerprint was identical after setup, after the initial load, after the refresh tests and after every refresh at 4× and 12×. The read-only login's write attempts were refused (`evidence/setup_check.txt`).
- **What this costs:**
  - Some extra setup: an extension, a server definition, a user mapping and a read-only login.
  - Reloading the clinical tables removes the login's grant, so setup must be re-run after a reload. `scripts/run_layer_at_scale.ps1` does this automatically.
  - The nightly copy across the link takes 21 s at 4× and 47–83 s at 12×. It runs on the same server's CPU and disk, at night (assumption A9).
  - **Separate database, same machine.** Analysts' queries never reach the clinical tables, but by day they still share the server's CPU and disk with bedside systems. The four reports read tables of under 900 rows and cost almost nothing. A heavier new question on the detailed tables does not: Q5 reads every visit and took about 0.5 s at 4× and 3 to 7 s at 12× on one CPU (`docs/measurement_report.md`). Many of those at once, at busy hours, would compete with bedside care. I did not measure that contention.
  - Must stay true: `reporting_reader` never gains write privileges, and nothing in the build creates, alters or writes any object in the clinical database.
- **What it costs the client if I am wrong:**
  - If the DBA's concern includes any read load at night, the 83-second copy at 12× still touches the clinical server. Moving to a read replica would be the answer.
  - If a later grant gave the login write access, the guarantee would rest on trust again. The setup check would catch it.
  - If analysts run heavy new questions in business hours, the original problem returns in a milder form: the clinical system slowed by reporting load on the same machine. Until the layer moves to its own server or a replica, the four reports can be used at any hour, but heavy new analysis belongs out of hours.
- **What would make me revisit this:** a read replica or a second server becoming available (change one server address), the refresh's nightly read becoming noticeable to bedside systems, or analysts' daytime use of the detailed tables growing. Moving the reporting database to its own machine is the natural next step, and the design already allows it.

## What this survives

- **A request to unblock analysts during business hours:** for the four reports, yes: they use `reporting` only, the clinical tables never see their queries, and each report costs milliseconds. Heavy new analysis shares the same machine, so it waits for out-of-hours or for the move to a separate server (see "What it costs the client if I am wrong").
- **Moving the reporting layer to a replica or another server:** change the `postgres_fdw` server address; nothing else changes.
- **Someone attempting a write through the link:** the read-only login refuses it, as `evidence/setup_check.txt` shows.
- **The clinical schema adding a column:** the foreign table definitions are re-imported; reports are unaffected until they choose to use the new column.
