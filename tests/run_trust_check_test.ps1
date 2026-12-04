# run_trust_check_test.ps1: prove the trust check works, on throwaway copies.
# Clean data twice -> must say OK. Then damage it (duplicate bills, missing visits, new code spellings)
# -> must say USE WITH CARE and name each problem.
#   powershell -ExecutionPolicy Bypass -File tests\run_trust_check_test.ps1  -> evidence/improvement/

$dir = "evidence/improvement"
$log = "$dir/trust_check_test.txt"
. (Join-Path $PSScriptRoot "_test_common.ps1")
"Trust check test, $(Get-Date -Format 'yyyy-MM-dd HH:mm')" | Out-File -Encoding utf8 $log

function Get-Verdict([string]$path) {
    $t = (Get-Content $path) -join "`n"
    if ($t -match "USE WITH CARE") { "USE WITH CARE" } else { "OK" }
}

New-TestCopies
Invoke-SqlStep "7. Refresh A"                                    "reporting_test" "sql/03_reporting/04_refresh.sql" | Out-Null
Invoke-SqlStep "8. Refresh B (nothing changed)"                  "reporting_test" "sql/03_reporting/04_refresh.sql" | Out-Null
Invoke-SqlStep "9. Trust check page after A and B"               "reporting_test" "sql/05_trust_check/trust_check_page.sql" @("-q") |
    Out-File -Encoding utf8 "$dir/trust_check_clean.html"
$v1 = Get-Verdict "$dir/trust_check_clean.html"
Assert-Check ($v1 -eq "OK") "clean data: page says OK (no false alarm)"
Invoke-SqlStep "10. TEST COPY: break the data on purpose"        "clinical_test"  "tests/sql/h5_damage_test_copy.sql" |
    Select-String "TEST COPY" |
    ForEach-Object { Write-Host "   $_" }
Invoke-SqlStep "11. Refresh C"                                   "reporting_test" "sql/03_reporting/04_refresh.sql" | Out-Null
Invoke-SqlStep "12. Trust check page after C"                    "reporting_test" "sql/05_trust_check/trust_check_page.sql" @("-q") |
    Out-File -Encoding utf8 "$dir/trust_check_damaged.html"
$v2 = Get-Verdict "$dir/trust_check_damaged.html"
Assert-Check ($v2 -eq "USE WITH CARE") "damaged data: page says USE WITH CARE"
$damagedPage = (Get-Content "$dir/trust_check_damaged.html") -join "`n"
$items = [regex]::Matches($damagedPage, "<li>(.*?)</li>")
$items | ForEach-Object { Write-Host "     - $($_.Groups[1].Value)" }
Assert-Check ($items.Count -eq 5) "damaged data: all 5 planted problems named (found $($items.Count))"
Remove-TestCopies "13. Delete both test databases"
Test-ClinicalUnchanged "14. Fingerprint the REAL clinical database" "$dir/fingerprint_after_trust_test.txt"
Write-Host "Open $dir\trust_check_clean.html and $dir\trust_check_damaged.html in a browser to see both pages."
Complete-Checks
