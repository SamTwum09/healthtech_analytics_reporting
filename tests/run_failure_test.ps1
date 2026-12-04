# run_failure_test.ps1: a refresh that fails must say so at once, change nothing, and leave no patient
# names behind. Tested through BOTH nightly scripts (run_refresh.ps1 and the Linux run_refresh.sh), on
# throwaway copies; the real databases are not touched.
#   powershell -ExecutionPolicy Bypass -File tests\run_failure_test.ps1   -> evidence/failure_test/
# The failure is forced inside the build with -v test_fail=1, which 04_refresh.sql allows on reporting_test only.

$dir = "evidence/failure_test"
$log = "$dir/failure_test.txt"
. (Join-Path $PSScriptRoot "_test_common.ps1")
"Failure test, $(Get-Date -Format 'yyyy-MM-dd HH:mm')" | Out-File -Encoding utf8 $log

# Indent each output line, write it to the log as UTF-8 (Tee-Object would write UTF-16 here) and show it.
function Write-Logged { process { $line = "   $_"; $line | Out-File -Append -Encoding utf8 $log; Write-Host $line } }

function Read-Checks {   # t_failure_check.sql's name=value lines, as a table
    $values = @{}
    Invoke-SqlStep "   read the run log" "reporting_test" "tests/sql/t_failure_check.sql" |
        ForEach-Object { if ($_ -match "^(\w+)=(.*)$") { $values[$Matches[1]] = $Matches[2] } }
    return $values
}
function Test-FailedRun([string]$wrapper, [int]$code, [string]$page) {
    Assert-Check ($code -ne 0) "${wrapper}: exit code is not 0 (got $code)"
    $c = Read-Checks
    Assert-Check ($c["last_status"] -eq "failed") "${wrapper}: the run is recorded as failed at once (got '$($c["last_status"])')"
    Assert-Check ($c["last_finished_recorded"] -eq "true") "${wrapper}: the failed run has an end time"
    Assert-Check ($c["runs_left_running"] -eq "0") "${wrapper}: no run left marked running"
    Assert-Check ($c["patient_copy_rows"] -eq "0") "${wrapper}: no copied patient names left behind"
    $html = (Get-Content $page) -join "`n"
    Assert-Check ($html -match "USE WITH CARE") "${wrapper}: the trust-check page says USE WITH CARE"
    Assert-Check ($html -match "<li>Last refresh run: run \d+: failed") "${wrapper}: the page names the failed refresh"
    Save-Snapshot "snapshot_after_$wrapper.txt"
    Assert-Check (-not (Compare-Object (Get-NonEmptyLines "$dir/snapshot_good.txt") (Get-NonEmptyLines "$dir/snapshot_after_$wrapper.txt"))) `
        "${wrapper}: reporting tables unchanged (still the last good refresh)"
}
function Save-Snapshot([string]$name) {
    Invoke-SqlStep "   snapshot the reporting tables" "reporting_test" "tests/sql/t_answers_snapshot.sql" |
        Out-File -Encoding utf8 "$dir/$name"
}

New-TestCopies
Invoke-SqlStep "7. A good refresh first" "reporting_test" "sql/03_reporting/04_refresh.sql" | Out-Null
Save-Snapshot "snapshot_good.txt"

Write-Host "8. Windows: run_refresh.ps1, forced to fail inside the build"
& powershell -ExecutionPolicy Bypass -File scripts\run_refresh.ps1 -Database reporting_test -OutDir "$dir/windows" -TestFail |
    Write-Logged
Test-FailedRun "run_refresh.ps1" $LASTEXITCODE "$dir/windows/trust_check.html"

Write-Host "9. Linux: run_refresh.sh, forced to fail inside the build"
& docker compose exec -T -e REPORTING_DB=reporting_test -e "REPORTS_DIR=$dir/linux" -e REFRESH_TEST_FAIL=1 db `
    sh /lab/scripts/run_refresh.sh 2>&1 | Write-Logged
Test-FailedRun "run_refresh.sh" $LASTEXITCODE "$dir/linux/trust_check.html"

Write-Host "10. Linux: run_refresh.sh, normal run (the nightly job on a Linux server)"
& docker compose exec -T -e REPORTING_DB=reporting_test -e "REPORTS_DIR=$dir/linux" db `
    sh /lab/scripts/run_refresh.sh 2>&1 | Write-Logged
$code = $LASTEXITCODE
Assert-Check ($code -eq 0) "run_refresh.sh: a normal run exits 0 (got $code)"
Assert-Check ((Read-Checks)["last_status"] -eq "succeeded") "run_refresh.sh: a normal run is recorded as succeeded"
Save-Snapshot "snapshot_after_linux_success.txt"
Assert-Check (-not (Compare-Object (Get-NonEmptyLines "$dir/snapshot_good.txt") (Get-NonEmptyLines "$dir/snapshot_after_linux_success.txt"))) `
    "run_refresh.sh: same data, same tables as the good refresh"

Remove-TestCopies "11. Delete both test databases"
Test-ClinicalUnchanged "12. Fingerprint the REAL clinical database" "$dir/fingerprint_after_failure_test.txt"
Complete-Checks
