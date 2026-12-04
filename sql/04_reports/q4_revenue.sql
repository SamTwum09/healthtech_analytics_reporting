-- Q4 (reporting layer): where does the money come from? Reads the revenue summary.
-- Billed (headline), collected and written off, by specialty and billing month. Duplicates counted once;
-- bills with no visit under Unknown; negative charges included and shown on their own (F-03).
SELECT s.specialty_name, a.month_start AS month,
       a.billed, a.collected, a.written_off, a.negative_charges, a.bill_lines
FROM dw.agg_revenue_month a
JOIN dw.dim_specialty s ON s.specialty_key = a.specialty_key
ORDER BY s.specialty_name, a.month_start;
