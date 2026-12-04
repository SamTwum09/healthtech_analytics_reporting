# run_history_test.ps1: provider history test (ADR-004), on throwaway clinical_test / reporting_test copies.
# Refresh, move a provider, refresh, move it again the same day, refresh, refresh with no change; check
# after each; delete the copies; fingerprint the real clinical database.
#   powershell -ExecutionPolicy Bypass -File tests\run_history_test.ps1      -> evidence/refresh_tests/history_test.txt

$dir = "evidence/refresh_tests"
$log = "$dir/history_test.txt"
. (Join-Path $PSScriptRoot "_test_common.ps1")
"History test, $(Get-Date -Format 'yyyy-MM-dd HH:mm')" | Out-File -Encoding utf8 $log

New-TestCopies
$o = Step "7. Refresh A (initial load)"                       "reporting_test" "sql/03_reporting/04_refresh.sql"
Expect (($o -join "`n") -match "initial load = t ") "refresh A is the initial load"
$o = Step "8. Check after A"                                  "reporting_test" "tests/sql/h3_check_history.sql"
Expect (($o -join "`n") -match "H3 RESULT: PASS") "integrity after A: one current version, no gaps, visits on the right version"
Step "9. TEST COPY: move provider (1st time)"                 "clinical_test"  "tests/sql/h2_move_provider.sql" |
    Select-String "TEST COPY" |
    ForEach-Object { Write-Host "   $_" }
$o = Step "10. Refresh B (expect 1 version closed)"           "reporting_test" "sql/03_reporting/04_refresh.sql"
Expect (($o -join "`n") -match "versions closed tonight = 1 , same-day versions overwritten = 0") "refresh B closes 1 version"
$o = Step "11. Check after B"                                 "reporting_test" "tests/sql/h3_check_history.sql"
Expect (($o -join "`n") -match "H3 RESULT: PASS") "integrity after B"
Step "12. TEST COPY: move same provider again, same day"      "clinical_test"  "tests/sql/h2_move_provider.sql" |
    Select-String "TEST COPY" |
    ForEach-Object { Write-Host "   $_" }
$o = Step "13. Refresh C (expect 1 same-day overwrite)"       "reporting_test" "sql/03_reporting/04_refresh.sql"
$overwrite = "versions closed tonight = 0 , same-day versions overwritten = 1"
Expect (($o -join "`n") -match $overwrite) "refresh C overwrites the same-day version"
$o = Step "14. Refresh D (no change: expect nothing new)"     "reporting_test" "sql/03_reporting/04_refresh.sql"
Expect (($o -join "`n") -match "versions closed tonight = 0 , same-day versions overwritten = 0") "refresh D changes nothing"
$o = Step "15. Check after C and D"                           "reporting_test" "tests/sql/h3_check_history.sql"
Expect (($o -join "`n") -match "H3 RESULT: PASS") "integrity after C and D"
Remove-TestCopies "16. Delete both test databases"
Test-ClinicalUnchanged "17. Fingerprint the REAL clinical database" "$dir/fingerprint_after_history_test.txt"
Write-Host "Full output: $log"
Finish
