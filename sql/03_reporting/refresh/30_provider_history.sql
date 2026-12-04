-- refresh/30_provider_history.sql: provider department history, SCD Type 2 (ADR-004). Never rebuilt.
-- A change in department, specialty or active closes the current version today and opens a new one.
-- Name, NPI and hire date are corrected in place (no new version).
-- First version starts at the hire date: basis "inferred" on the first load, "observed" after.

SELECT NOT EXISTS (SELECT 1 FROM dw.dim_provider WHERE provider_key <> -1) AS initial_load \gset

CREATE TEMP TABLE t_provider_src ON COMMIT DROP AS
SELECT s.provider_id,
       coalesce(nullif(btrim(s.full_name), ''), 'Provider ' || s.provider_id) AS full_name,
       s.npi, s.active, s.hired_at,
       coalesce(sp.specialty_key, -1)  AS specialty_key,
       coalesce(dp.department_key, -1) AS department_key
FROM etl.stg_providers s
LEFT JOIN dw.dim_specialty  sp ON sp.specialty_id  = s.specialty_id
LEFT JOIN dw.dim_department dp ON dp.department_id = s.department_id;

-- 1. Corrections that do not create history.
UPDATE dw.dim_provider d
SET full_name = s.full_name, npi = s.npi, hired_at = s.hired_at
FROM t_provider_src s
WHERE d.provider_id = s.provider_id AND d.is_current
  AND (d.full_name, d.npi, d.hired_at) IS DISTINCT FROM (s.full_name, s.npi, s.hired_at);

-- 2. Which current versions no longer match the clinical record?
CREATE TEMP TABLE t_provider_changed ON COMMIT DROP AS
SELECT d.provider_key, d.valid_from AS old_valid_from, s.*
FROM t_provider_src s
JOIN dw.dim_provider d ON d.provider_id = s.provider_id AND d.is_current
WHERE (d.specialty_key, d.department_key, d.active) IS DISTINCT FROM (s.specialty_key, s.department_key, s.active);

-- 2a. Version opened today already: overwrite it (a version cannot start and end on the same day).
UPDATE dw.dim_provider d
SET specialty_key = c.specialty_key, department_key = c.department_key, active = c.active
FROM t_provider_changed c
WHERE d.provider_key = c.provider_key AND c.old_valid_from >= current_date;

-- 2b. Otherwise close the current version today ...
UPDATE dw.dim_provider d
SET valid_to = current_date, is_current = false, closed_run_id = :run_id
FROM t_provider_changed c
WHERE d.provider_key = c.provider_key AND c.old_valid_from < current_date;

-- 2c. ... and open a new one from today.
INSERT INTO dw.dim_provider (provider_id, full_name, npi, specialty_key, department_key, active, hired_at,
                             valid_from, valid_to, is_current, history_basis, created_run_id)
SELECT provider_id, full_name, npi, specialty_key, department_key, active, hired_at,
       current_date, DATE '9999-12-31', true, 'observed', :run_id
FROM t_provider_changed
WHERE old_valid_from < current_date;

-- 3. Providers seen for the first time.
INSERT INTO dw.dim_provider (provider_id, full_name, npi, specialty_key, department_key, active, hired_at,
                             valid_from, valid_to, is_current, history_basis, created_run_id)
SELECT s.provider_id, s.full_name, s.npi, s.specialty_key, s.department_key, s.active, s.hired_at,
       least(coalesce(s.hired_at, DATE '1900-01-01'), current_date - 1), DATE '9999-12-31', true,
       CASE WHEN :'initial_load'::boolean THEN 'inferred' ELSE 'observed' END, :run_id
FROM t_provider_src s
WHERE NOT EXISTS (SELECT 1 FROM dw.dim_provider d WHERE d.provider_id = s.provider_id);

SELECT count(*) FILTER (WHERE old_valid_from <  current_date) AS versions_closed,
       count(*) FILTER (WHERE old_valid_from >= current_date) AS versions_overwritten
FROM t_provider_changed \gset
SELECT format('   provider history: initial load = %s , versions closed tonight = %s , same-day versions overwritten = %s',
              :'initial_load', :'versions_closed', :'versions_overwritten') AS history_message \gset
\echo :history_message
