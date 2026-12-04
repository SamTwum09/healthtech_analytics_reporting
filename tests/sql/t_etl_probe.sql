-- t_etl_probe.sql: prove the pipeline login can build the reporting layer but cannot change clinical data.
--   docker compose exec -T db psql -U reporting_etl -d reporting -f tests/sql/t_etl_probe.sql
-- RESULT lines end in 00000 (allowed) or 42501 (refused).
-- E4 needs the clinical database's name from POSTGRES_DB, which the db container sets (docker-compose.yml);
-- run it with docker compose exec as above, or it stops rather than test the wrong database.
\set ON_ERROR_STOP off
\pset footer off

\echo '== E1. Not a superuser, cannot create databases or logins (expect f, f, f)'
SELECT rolsuper, rolcreatedb, rolcreaterole FROM pg_roles WHERE rolname = current_user;

\echo '== E2. Read clinical data through the read-only link (expect allowed, 00000)'
SELECT count(*) AS clinical_visits FROM src.encounters;
\echo 'RESULT E2 read src.encounters:' :SQLSTATE

\echo '== E3. Change clinical data through the link (expect 42501)'
UPDATE src.specialties SET specialty_name = specialty_name WHERE specialty_id = -999;
\echo 'RESULT E3 update src.specialties:' :SQLSTATE

\echo '== E4. Read the clinical database directly (expect 42501)'
\getenv clinical_db POSTGRES_DB
\if :{?clinical_db}
\else
  \echo 'STOP: POSTGRES_DB is not set in this session, so the clinical database is unknown. Run this inside the db container (docker compose exec), where it is set.'
  \quit
\endif
\connect :clinical_db
SELECT count(*) FROM clinical.patients;
\echo 'RESULT E4 read clinical.patients:' :SQLSTATE
