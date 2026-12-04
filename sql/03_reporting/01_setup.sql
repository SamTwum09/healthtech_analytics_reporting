-- 01_setup.sql: create the reporting database, its logins and the read-only link to the clinical data (ADR-005).
-- Run once (safe to re-run), on the CLINICAL database:
--   docker compose exec -T db psql -U $env:POSTGRES_USER -d $env:POSTGRES_DB -v ON_ERROR_STOP=1 -f sql/03_reporting/01_setup.sql
-- Needs REPORTING_READER_PASSWORD, REPORTING_ETL_PASSWORD and REPORTING_ANALYST_PASSWORD (README, Setup).
-- Only change on the clinical side: reporting_reader may CONNECT and SELECT. Nothing else is touched.

\set ON_ERROR_STOP on
-- Reporting database name: "reporting", or "reporting_test" for the throwaway test copies.
\if :{?reporting_db}
\else
  \set reporting_db reporting
\endif
-- Host the link connects to. "db" (the compose service name) is reached over the network, where the server
-- asks for a password; "localhost" would be trusted without one, which non-superuser links may not use.
\if :{?link_host}
\else
  \set link_host db
\endif
\getenv reader_password REPORTING_READER_PASSWORD
\if :{?reader_password}
\else
  \echo 'STOP: REPORTING_READER_PASSWORD is not set (README, Setup step 1). Nothing changed.'
  \quit
\endif
\getenv etl_password REPORTING_ETL_PASSWORD
\if :{?etl_password}
\else
  \echo 'STOP: REPORTING_ETL_PASSWORD is not set (README, Setup step 1). Nothing changed.'
  \quit
\endif
\getenv analyst_password REPORTING_ANALYST_PASSWORD
\if :{?analyst_password}
\else
  \echo 'STOP: REPORTING_ANALYST_PASSWORD is not set (README, Setup step 1). Nothing changed.'
  \quit
\endif

-- Remember the clinical database, so the link points back at it.
SELECT current_database() AS src_db, current_user AS admin_user \gset
SELECT setting AS src_port FROM pg_settings WHERE name = 'port' \gset
\echo '== Clinical database:' :src_db ' port:' :src_port

\echo '== 1. Read-only login reporting_reader (created once, password refreshed every run)'
SELECT format('CREATE ROLE reporting_reader LOGIN PASSWORD %L', :'reader_password')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'reporting_reader') \gexec
SELECT format('ALTER ROLE reporting_reader LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION PASSWORD %L',
              :'reader_password') \gexec

\echo '== 2. Permissions on the clinical side: connect + read only'
SELECT format('GRANT CONNECT ON DATABASE %I TO reporting_reader', :'src_db') \gexec
GRANT USAGE  ON SCHEMA clinical TO reporting_reader;
GRANT SELECT ON ALL TABLES IN SCHEMA clinical TO reporting_reader;

\echo '== 3. Reporting database (created once):' :reporting_db
SELECT format('CREATE DATABASE %I', :'reporting_db')
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = :'reporting_db') \gexec
SELECT format('REVOKE CONNECT ON DATABASE %I FROM PUBLIC', :'reporting_db') \gexec

\connect :reporting_db
\set ON_ERROR_STOP on

\echo '== 4. Link to the clinical database through postgres_fdw, as reporting_reader'
CREATE EXTENSION IF NOT EXISTS postgres_fdw;
DROP SERVER IF EXISTS clinical_src CASCADE;   -- also drops the old user mapping and foreign tables
CREATE SERVER clinical_src FOREIGN DATA WRAPPER postgres_fdw
    OPTIONS (host :'link_host', port :'src_port', dbname :'src_db');
-- Built with format(), like every login above: the password comes from REPORTING_READER_PASSWORD (line 19).
SELECT format('CREATE USER MAPPING FOR CURRENT_USER SERVER clinical_src OPTIONS (user %L, password %L)',
              'reporting_reader', :'reader_password') \gexec

\echo '== 5. Schema src: the clinical tables, visible here as read-only foreign tables'
DROP SCHEMA IF EXISTS src CASCADE;
CREATE SCHEMA src;
IMPORT FOREIGN SCHEMA clinical FROM SERVER clinical_src INTO src;
-- The clinical system's own list of columns, for the schema contract check (refresh/05_source_contract.sql).
CREATE FOREIGN TABLE src.clinical_columns (
    table_schema text, table_name text, column_name text, data_type text
) SERVER clinical_src OPTIONS (schema_name 'information_schema', table_name 'columns');
COMMENT ON SCHEMA src IS 'Read-only foreign tables over the clinical database (postgres_fdw, login reporting_reader). '
                         'Used only by the nightly refresh.';

\echo '== 6. Schemas for the reporting layer itself'
CREATE SCHEMA IF NOT EXISTS dw;    -- star schema, link tables, summaries
CREATE SCHEMA IF NOT EXISTS etl;   -- refresh log and working tables

\echo '== 7. Pipeline login reporting_etl: owns the reporting tables and runs the nightly refresh'
-- Least privilege: not a superuser, no access to clinical except through the read-only link.
SELECT format('CREATE ROLE reporting_etl LOGIN PASSWORD %L', :'etl_password')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'reporting_etl') \gexec
SELECT format('ALTER ROLE reporting_etl LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION PASSWORD %L',
              :'etl_password') \gexec
SELECT format('GRANT CONNECT, CREATE, TEMPORARY ON DATABASE %I TO reporting_etl', :'reporting_db') \gexec
ALTER SCHEMA dw  OWNER TO reporting_etl;
ALTER SCHEMA etl OWNER TO reporting_etl;
GRANT USAGE  ON SCHEMA src TO reporting_etl;
GRANT SELECT ON ALL TABLES IN SCHEMA src TO reporting_etl;
GRANT USAGE  ON FOREIGN SERVER clinical_src TO reporting_etl;
SELECT format('CREATE USER MAPPING FOR reporting_etl SERVER clinical_src OPTIONS (user %L, password %L)',
              'reporting_reader', :'reader_password') \gexec
-- An existing install: hand over the tables and functions built before this login existed.
DO $$
DECLARE o record;
BEGIN
    FOR o IN SELECT format('ALTER TABLE %I.%I OWNER TO reporting_etl', n.nspname, c.relname) AS cmd
             FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
             WHERE n.nspname IN ('dw', 'etl') AND c.relkind IN ('r', 'p')
               AND pg_get_userbyid(c.relowner) <> 'reporting_etl'
             UNION ALL
             SELECT format('ALTER ROUTINE %s OWNER TO reporting_etl', p.oid::regprocedure)
             FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
             WHERE n.nspname = 'etl' AND pg_get_userbyid(p.proowner) <> 'reporting_etl'
    LOOP
        EXECUTE o.cmd;
    END LOOP;
END $$;

\echo '== 8. Read-only login for analysts: reporting_analyst (created once, password refreshed every run)'
-- Analysts log in as this: read the reporting tables (dw) only. No etl, no src, no clinical, no writes.
-- Tested by tests/sql/t_analyst_probe.sql.
SELECT format('CREATE ROLE reporting_analyst LOGIN PASSWORD %L', :'analyst_password')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'reporting_analyst') \gexec
SELECT format('ALTER ROLE reporting_analyst LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION PASSWORD %L',
              :'analyst_password') \gexec
SELECT format('GRANT CONNECT ON DATABASE %I TO reporting_analyst', :'reporting_db') \gexec
GRANT USAGE  ON SCHEMA dw TO reporting_analyst;
GRANT SELECT ON ALL TABLES IN SCHEMA dw TO reporting_analyst;
-- Tables swapped in each night are new tables: make them readable automatically.
SELECT format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA dw GRANT SELECT ON TABLES TO reporting_analyst',
              :'admin_user') \gexec
ALTER DEFAULT PRIVILEGES FOR ROLE reporting_etl IN SCHEMA dw GRANT SELECT ON TABLES TO reporting_analyst;
REVOKE ALL ON SCHEMA src, etl FROM PUBLIC;
\echo '== Setup finished. Run sql/03_reporting/01_setup_check.sql next.'
