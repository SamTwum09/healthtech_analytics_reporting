-- trust_check_page.sql: the morning "safe to quote?" page, as HTML. Read-only.
-- Built after every refresh by scripts/trust_check.ps1 into reports/trust_check.html.
\pset footer off
\pset tuples_only on
\pset format unaligned
SELECT CASE WHEN EXISTS (SELECT 1 FROM etl.trust_check() WHERE status = 'CHECK') THEN 'USE WITH CARE' ELSE 'OK' END AS verdict,
       (SELECT count(*) FROM etl.trust_check() WHERE status = 'CHECK') AS n_check \gset
\qecho '<!DOCTYPE html><html><head><meta charset="utf-8"><title>Reporting trust check</title>'
\qecho '<style>body{font-family:Segoe UI,Arial,sans-serif;margin:2em;max-width:1100px;color:#222}'
\qecho 'h1{font-size:1.5em} .v{font-size:1.4em;padding:.6em 1em;border-radius:6px;display:inline-block;font-weight:600}'
\qecho '.OK{background:#e3f4e6;color:#14532d} .CHECK,.USE{background:#fde8e8;color:#7f1d1d} .FIRST{background:#eef2f7;color:#334155}'
\qecho 'table{border-collapse:collapse;width:100%;margin-top:1em}'
\qecho 'th,td{border-bottom:1px solid #ddd;padding:6px 8px;text-align:left;font-size:.92em;vertical-align:top}'
\qecho 'th{background:#f5f5f5} td.n{text-align:right;white-space:nowrap}</style></head><body>'
\qecho '<h1>Reporting trust check: can I quote these numbers today?</h1>'
SELECT format('<p class="v %s">%s</p><p>%s</p>',
              CASE WHEN :'verdict' = 'OK' THEN 'OK' ELSE 'USE' END,
              CASE WHEN :'verdict' = 'OK' THEN 'OK: last night''s refresh worked and nothing moved unexpectedly.'
                   ELSE 'USE WITH CARE: ' || :'n_check' || ' item(s) below need a look before these figures are quoted.' END,
              format('Page made %s. Compares the latest successful refresh with the one before it.',
                     to_char(now(), 'YYYY-MM-DD HH24:MI')));
SELECT CASE WHEN count(*) = 0 THEN ''
            ELSE '<p><b>Needs a look:</b></p><ul>' ||
                 string_agg(format('<li>%s: %s (was %s)</li>', item, latest, coalesce(previous, '-')), '' ORDER BY check_no) || '</ul>'
       END
FROM etl.trust_check() WHERE status = 'CHECK';
\qecho '<table><tr><th>Area</th><th>What is checked</th><th>Latest</th><th>Previous</th><th>Status</th><th>What it means</th></tr>'
SELECT format('<tr><td>%s</td><td>%s</td><td class="n">%s</td><td class="n">%s</td>'
              '<td><span class="v %s" style="font-size:.85em;padding:.15em .5em">%s</span></td><td>%s</td></tr>',
              section, item, coalesce(latest, ''), coalesce(previous, ''), split_part(status, ' ', 1), status, what_it_means)
FROM etl.trust_check() ORDER BY check_no;
\qecho '</table><p style="color:#666;font-size:.85em">Rules: volumes should not shrink or move more than 10 %;'
\qecho 'known problems should not rise more than 5 %; headline rates should not move more than 1 point;'
\qecho 'any new code, specialty or department is flagged for review; figures older than 26 hours mean the refresh'
\qecho 'did not complete. Source: etl.trust_check() in the reporting database.</p></body></html>'
