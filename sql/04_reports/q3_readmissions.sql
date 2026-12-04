-- Q3 (reporting layer): which specialties keep readmitting patients? Reads the monthly summary.
-- Rates come from summed counts, never from averaging monthly rates.
-- Two definitions: agreed (unplanned return to a bed, same person) and literal (the brief, = baseline).
SELECT s.specialty_name,
       sum(a.index_stays)                                                       AS index_stays,
       sum(a.readmissions)                                                      AS readmissions,
       round(100.0 * sum(a.readmissions) / nullif(sum(a.index_stays), 0), 2)   AS readmission_rate_pct,
       sum(a.index_stays_literal)                                               AS index_discharges_literal,
       sum(a.readmissions_literal)                                              AS readmissions_literal,
       round(100.0 * sum(a.readmissions_literal) / nullif(sum(a.index_stays_literal), 0), 2) AS readmission_rate_literal_pct
FROM dw.agg_readmission_month a
JOIN dw.dim_specialty s ON s.specialty_key = a.specialty_key
GROUP BY s.specialty_name
ORDER BY readmission_rate_pct DESC NULLS LAST, s.specialty_name;
