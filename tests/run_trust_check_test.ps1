# run_trust_check_test.ps1: prove the trust check works, on throwaway copies.
# Clean data twice -> must say OK. Then damage it (duplicate bills, missing visits, new code spellings)
# -> must say USE WITH CARE and name each problem.
#   powershell -ExecutionPolicy Bypass -File tests\run_trust_check_test.ps1  -> evidence/improvement/

$dir = "evidence/improvement"
$log = "$dir/trust_check_test.txt"
. (Join-Path $PSScriptRoot "_test_common.ps1")
$testStarted = Get-Date -Format "yyyy-MM-dd HH:mm"
"Trust check test, $testStarted" | Out-File -Encoding utf8 $log

# A page must be current, not left over from an earlier run: it must name the latest refresh run and be
# stamped no earlier than this test started (the stamp is to the minute, so text order = time order).
function Assert-PageCurrent([string]$path, [string]$what) {
    $text = ((Get-Content $path) -join " ") -replace "<[^>]+>", " " -replace "\s+", " "   # the page as read
    $latest = Get-SqlValue "reporting_test" "SELECT max(run_id) FROM etl.refresh_log WHERE status <> 'skipped';"
    Assert-Check ($text -match "Last refresh run run ${latest}:") "${what}: page names the latest refresh run (run $latest)"
    $stamp = [regex]::Match($text, "Page made (\d{4}-\d{2}-\d{2} \d{2}:\d{2})").Groups[1].Value
    Assert-Check ($stamp -and $stamp -ge $testStarted) "${what}: page is stamped $stamp, not before this test started ($testStarted)"
}

New-TestCopies
Invoke-SqlStep "7. Refresh A"                                    "reporting_test" "sql/03_reporting/04_refresh.sql" | Out-Null
Invoke-SqlStep "8. Refresh B (nothing changed)"                  "reporting_test" "sql/03_reporting/04_refresh.sql" | Out-Null
Invoke-SqlStep "9. Trust check page after A and B"               "reporting_test" "sql/05_trust_check/trust_check_page.sql" @("-q") |
    Out-File -Encoding utf8 "$dir/trust_check_clean.html"
$v1 = Get-Verdict "$dir/trust_check_clean.html"
Assert-Check ($v1 -eq "OK") "clean data: page says OK (no false alarm)"
Assert-PageCurrent "$dir/trust_check_clean.html" "clean data"
Invoke-SqlStep "10. TEST COPY: break the data on purpose"        "clinical_test"  "tests/sql/h5_damage_test_copy.sql" |
    Select-String "TEST COPY" |
    ForEach-Object { Write-Host "   $_" }
Invoke-SqlStep "11. Refresh C"                                   "reporting_test" "sql/03_reporting/04_refresh.sql" | Out-Null
Invoke-SqlStep "12. Trust check page after C"                    "reporting_test" "sql/05_trust_check/trust_check_page.sql" @("-q") |
    Out-File -Encoding utf8 "$dir/trust_check_damaged.html"
$v2 = Get-Verdict "$dir/trust_check_damaged.html"
Assert-Check ($v2 -eq "USE WITH CARE") "damaged data: page says USE WITH CARE"
Assert-PageCurrent "$dir/trust_check_damaged.html" "damaged data"
$damagedPage = (Get-Content "$dir/trust_check_damaged.html") -join "`n"
$items = [regex]::Matches($damagedPage, "<li>(.*?)</li>")
$items | ForEach-Object { Write-Host "     - $($_.Groups[1].Value)" }
Assert-Check ($items.Count -eq 5) "damaged data: all 5 planted problems named (found $($items.Count))"
$o = Invoke-SqlStep "12b. Code cleaning after the damage"           "reporting_test" "tests/sql/t_code_cleaning_check.sql"
Assert-Check (($o -join "`n") -match "CODES RESULT: PASS") "code spellings: 'i10 ' folded into I10; 'I-10' kept separate (I-1.0) for a person to decide"
Remove-TestCopies "13. Delete both test databases"
Test-ClinicalUnchanged "14. Fingerprint the REAL clinical database" "$dir/fingerprint_after_trust_test.txt"
Write-Host "Open $dir\trust_check_clean.html and $dir\trust_check_damaged.html in a browser to see both pages."
Complete-Checks
