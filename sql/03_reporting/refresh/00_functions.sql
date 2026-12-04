-- refresh/00_functions.sql: small helper functions used by the refresh (re-created every run).

-- F-04: one code written two ways (D57.1 / D571). Upper case, no spaces, dot after the 3rd character.
-- On the 1x extract: 37 spellings become 20 codes. Empty becomes UNKNOWN.
CREATE OR REPLACE FUNCTION etl.clean_icd10(code text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE
             WHEN nullif(btrim(code), '') IS NULL THEN 'UNKNOWN'
             WHEN position('.' IN upper(btrim(code))) = 0 AND length(btrim(code)) > 3
                  THEN left(upper(btrim(code)), 3) || '.' || substr(upper(btrim(code)), 4)
             ELSE upper(btrim(code))
           END
$$;

CREATE OR REPLACE FUNCTION etl.clean_cpt(code text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT coalesce(nullif(upper(btrim(code)), ''), 'UNKNOWN')
$$;

-- F-11: sex written 10 ways. 1 = male, 2 = female (ISO/IEC 5218; assumption A10).
CREATE OR REPLACE FUNCTION etl.clean_sex(s text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE upper(btrim(coalesce(s, '')))
             WHEN 'F' THEN 'F' WHEN 'FEMALE' THEN 'F' WHEN '2' THEN 'F'
             WHEN 'M' THEN 'M' WHEN 'MALE'   THEN 'M' WHEN '1' THEN 'M'
             ELSE 'U'
           END
$$;

CREATE OR REPLACE FUNCTION etl.date_key(d date) RETURNS int
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN d BETWEEN DATE '2000-01-01' AND DATE '2035-12-31'
                THEN extract(year FROM d)::int * 10000 + extract(month FROM d)::int * 100 + extract(day FROM d)::int
           END
$$;

-- ADR-006: swap the new "<table>__new" copies in for the live tables, inside the caller's transaction:
-- 1. live names get "__old"; 2. "__new" names lose the suffix; 3. the "__old" tables are dropped.
-- The rename needs a brief lock: give up after 5 s if a report holds it, undo, retry (3 tries).
CREATE OR REPLACE PROCEDURE etl.swap_in(p_tables text[], p_suffix text DEFAULT '__new')
LANGUAGE plpgsql AS $$
DECLARE
    t text; r record; attempt int := 0;
BEGIN
    LOOP
        attempt := attempt + 1;
        BEGIN
            PERFORM set_config('lock_timeout', '5s', true);
            FOREACH t IN ARRAY p_tables LOOP                                      -- step 1
                IF to_regclass('dw.' || t) IS NOT NULL THEN
                    FOR r IN SELECT conname FROM pg_constraint
                             WHERE conrelid = ('dw.' || t)::regclass AND contype IN ('p', 'u', 'f', 'c', 'x') LOOP
                        EXECUTE format('ALTER TABLE dw.%I RENAME CONSTRAINT %I TO %I', t, r.conname, r.conname || '__old');
                    END LOOP;
                    FOR r IN SELECT c.relname FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
                             WHERE i.indrelid = ('dw.' || t)::regclass
                               AND NOT EXISTS (SELECT 1 FROM pg_constraint k
                                               WHERE k.conindid = i.indexrelid AND k.conrelid = i.indrelid) LOOP
                        EXECUTE format('ALTER INDEX dw.%I RENAME TO %I', r.relname, r.relname || '__old');
                    END LOOP;
                    EXECUTE format('ALTER TABLE dw.%I RENAME TO %I', t, t || '__old');
                END IF;
            END LOOP;
            FOREACH t IN ARRAY p_tables LOOP                                      -- step 2
                FOR r IN SELECT conname FROM pg_constraint
                         WHERE conrelid = ('dw.' || t || p_suffix)::regclass AND conname LIKE '%' || p_suffix LOOP
                    EXECUTE format('ALTER TABLE dw.%I RENAME CONSTRAINT %I TO %I', t || p_suffix, r.conname,
                                   left(r.conname, length(r.conname) - length(p_suffix)));
                END LOOP;
                FOR r IN SELECT c.relname FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
                         WHERE i.indrelid = ('dw.' || t || p_suffix)::regclass AND c.relname LIKE '%' || p_suffix
                           AND NOT EXISTS (SELECT 1 FROM pg_constraint k
                                           WHERE k.conindid = i.indexrelid AND k.conrelid = i.indrelid) LOOP
                    EXECUTE format('ALTER INDEX dw.%I RENAME TO %I', r.relname,
                                   left(r.relname, length(r.relname) - length(p_suffix)));
                END LOOP;
                EXECUTE format('ALTER TABLE dw.%I RENAME TO %I', t || p_suffix, t);
            END LOOP;
            FOREACH t IN ARRAY p_tables LOOP                                      -- step 3
                EXECUTE format('DROP TABLE IF EXISTS dw.%I CASCADE', t || '__old');
            END LOOP;
            RETURN;
        EXCEPTION WHEN lock_not_available THEN
            IF attempt >= 3 THEN
                RAISE EXCEPTION 'swap_in: could not get the table locks after % attempts (a long-running query is holding them)', attempt;
            END IF;
            RAISE NOTICE 'swap_in: lock timeout on attempt %, retrying in 5 s', attempt;
            PERFORM pg_sleep(5);
        END;
    END LOOP;
END
$$;

-- Record that a step finished and how long it took since the previous one.
CREATE OR REPLACE FUNCTION etl.mark_step(p_run bigint, p_step text) RETURNS numeric
LANGUAGE plpgsql AS $$
DECLARE prev timestamptz; n int; secs numeric;
BEGIN
    SELECT max(finished_at), coalesce(max(step_no), 0) INTO prev, n FROM etl.refresh_step WHERE run_id = p_run;
    IF prev IS NULL THEN SELECT started_at INTO prev FROM etl.refresh_log WHERE run_id = p_run; END IF;
    secs := round(extract(epoch FROM clock_timestamp() - prev)::numeric, 1);
    INSERT INTO etl.refresh_step VALUES (p_run, n + 1, p_step, clock_timestamp(), secs);
    RETURN secs;
END
$$;

-- Trust check: compare the latest successful run with the one before. One row per check:
-- OK, CHECK (look before quoting) or FIRST RUN. Flags when:
--   refresh   last run failed, running over 2 h, data over 26 h old, or run took over twice as long
--   volume    shrank, or moved more than 10 %
--   problem   rose more than 5 % and more than 10 records; rows left out of a summary: any rise
--   answer    a rate moved more than 1 point, or the pair count changed, or could not be measured
--   codes     a code, specialty or department appeared or disappeared
CREATE OR REPLACE FUNCTION etl.trust_check()
RETURNS TABLE (check_no int, section text, item text, latest text, previous text, status text, what_it_means text)
LANGUAGE sql STABLE AS $$
WITH ok_runs AS (
    SELECT r.run_id, r.started_at, r.finished_at, r.finished_at - r.started_at AS duration,
           row_number() OVER (ORDER BY r.run_id DESC) AS nth
    FROM etl.refresh_log r
    WHERE r.status = 'succeeded' AND EXISTS (SELECT 1 FROM etl.dq_metric m WHERE m.run_id = r.run_id)
),
last_run AS (SELECT * FROM etl.refresh_log ORDER BY run_id DESC LIMIT 1),
cur  AS (SELECT * FROM ok_runs WHERE nth = 1),
prev AS (SELECT * FROM ok_runs WHERE nth = 2),
m AS (
    SELECT c.metric_no, c.metric, c.label, c.kind, c.value AS v_now, p.value AS v_prev
    FROM etl.dq_metric c
    LEFT JOIN etl.dq_metric p ON p.run_id = (SELECT run_id FROM prev) AND p.metric = c.metric
    WHERE c.run_id = (SELECT run_id FROM cur)
)
SELECT 1, 'Refresh', 'Last refresh run',
       (SELECT format('run %s: %s, started %s', run_id, status, to_char(started_at, 'YYYY-MM-DD HH24:MI')) FROM last_run),
       NULL,
       CASE WHEN (SELECT status FROM last_run) = 'failed' THEN 'CHECK'
            WHEN (SELECT status FROM last_run) = 'running' AND (SELECT started_at FROM last_run) < now() - interval '2 hours' THEN 'CHECK'
            ELSE 'OK' END,
       'A failed or stuck refresh means the figures below are from an older run.'
UNION ALL
SELECT 2, 'Refresh', 'Figures are as of',
       (SELECT to_char(finished_at, 'YYYY-MM-DD HH24:MI') FROM cur), NULL,
       CASE WHEN (SELECT finished_at FROM cur) IS NULL THEN 'CHECK'
            WHEN (SELECT finished_at FROM cur) < now() - interval '26 hours' THEN 'CHECK' ELSE 'OK' END,
       'Older than 26 hours means last night''s refresh did not complete.'
UNION ALL
SELECT 3, 'Refresh', 'Time the refresh took',
       (SELECT to_char(duration, 'HH24:MI:SS') FROM cur), (SELECT to_char(duration, 'HH24:MI:SS') FROM prev),
       CASE WHEN (SELECT run_id FROM prev) IS NULL THEN 'FIRST RUN'
            WHEN (SELECT duration FROM cur) > 2 * (SELECT duration FROM prev) THEN 'CHECK' ELSE 'OK' END,
       'Twice as long as last time is an early warning that the nightly window may be outgrown.'
UNION ALL
SELECT 10 + metric_no,
       CASE kind WHEN 'volume' THEN 'How much data' WHEN 'problem' THEN 'Known data problems'
                 WHEN 'answer' THEN 'Headline answers' ELSE 'Code lists' END,
       label,
       coalesce(to_char(v_now, CASE WHEN v_now = trunc(v_now) THEN 'FM999G999G999G990' ELSE 'FM999G999G999G990D00' END),
                'not measured'),
       to_char(v_prev, CASE WHEN v_prev = trunc(v_prev) THEN 'FM999G999G999G990' ELSE 'FM999G999G999G990D00' END),
       CASE WHEN v_now IS NULL THEN 'CHECK'
            WHEN v_prev IS NULL THEN 'FIRST RUN'
            WHEN kind = 'volume'  AND (v_now < v_prev OR abs(v_now - v_prev) > 0.10 * abs(v_prev)) THEN 'CHECK'
            WHEN kind = 'problem' AND metric LIKE 'undated%' AND v_now > v_prev THEN 'CHECK'
            WHEN kind = 'problem' AND v_now - v_prev > greatest(10, 0.05 * v_prev) THEN 'CHECK'
            WHEN kind = 'answer'  AND metric LIKE '%pct' AND abs(v_now - v_prev) > 1 THEN 'CHECK'
            WHEN kind = 'answer'  AND metric NOT LIKE '%pct' AND v_now <> v_prev THEN 'CHECK'
            WHEN kind = 'codes'   AND v_now <> v_prev THEN 'CHECK'
            ELSE 'OK' END,
       CASE kind
            WHEN 'volume'  THEN 'Should grow a little each day. A drop, or a jump of more than 10 %, usually means a feed broke.'
            WHEN 'problem' THEN 'Known problem, flagged in the reports. A rise of more than 5 % means '
                                'something new is going wrong at source.'
            WHEN 'answer'  THEN 'A leadership figure. A move of more than 1 point overnight needs an explanation before it is quoted.'
            ELSE 'A new code, specialty or department, or a new spelling of an old one. Check it is real before reporting by it.' END
FROM m
ORDER BY 1
$$;
