-- t_reader_probe.sql: run WHILE a refresh builds, as reporting_analyst (what analysts can see: dw only).
-- Expect an answer in milliseconds, from the PREVIOUS data.
\pset footer off
\timing on
SELECT sum(encounters) AS q1_visits_in_live_table FROM dw.agg_specialty_month;
