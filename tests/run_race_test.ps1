# run_race_test.ps1: two refreshes at once, without and with the lock (ADR-006), on throwaway copies.
# Checks after each pair: is the data right, and is the run log true? The real databases are not touched.
#   powershell -ExecutionPolicy Bypass -File tests\run_race_test.ps1         -> evidence/race/race_test.txt
# -OutName writes a separate file instead (keeps the earlier run's evidence).
param([string]$OutName = "race_test.txt")

$dir = "evidence/race"
$log = "$dir/$OutName"
. (Join-Path $PSScriptRoot "_test_common.ps1")
"Race test, $(Get-Date -Format 'yyyy-MM-dd HH:mm')" | Out-File -Encoding utf8 $log

# Two refreshes have to start from one shell inside the container (the second 2 s after the first), so this
# cannot call Invoke-SqlStep, which runs one file and waits. The psql command itself comes from Get-PsqlArgs,
# the same builder Invoke-SqlStep uses. No double quotes or brackets in it: PowerShell 5 mangles them.
function Start-Race([string]$label, [string[]]$extra = @()) {
    Write-Host $label
    "`n######## $label" | Out-File -Append -Encoding utf8 $log
    $r = (Get-PsqlArgs "reporting_test" "sql/03_reporting/04_refresh.sql" (@("-q") + $extra)) -join " "
    $script = "$r > /tmp/race_first.txt 2>&1 & sleep 2; $r > /tmp/race_second.txt 2>&1; wait; " +
              "echo == FIRST REFRESH:; tail -2 /tmp/race_first.txt; " +
              "echo == SECOND REFRESH, started 2 s later:; tail -2 /tmp/race_second.txt"
    $out = & docker compose exec -T db sh -c $script 2>&1 | ForEach-Object { "$_" }
    $out | Out-File -Append -Encoding utf8 $log
    $out | ForEach-Object { Write-Host "   $_" }
    return $out
}

New-TestCopies
Invoke-SqlStep "7. Refresh once (normal)"                        "reporting_test" "sql/03_reporting/04_refresh.sql" | Out-Null
Start-Race "8. TWO REFRESHES AT ONCE, WITHOUT THE LOCK"      @("-v", "test_skip_lock=1") | Out-Null
Invoke-SqlStep "9. Check data and log after the unguarded race"  "reporting_test" "tests/sql/h7_race_check.sql" |
    ForEach-Object { Write-Host "   $_" }
# Without the lock the outcome depends on timing, so it is recorded, not asserted. Say what to conclude.
@"

== HOW TO READ THE UNGUARDED RACE (steps 8-9): recorded, not asserted, because the outcome depends on timing.
   - Both runs succeeded: the whole rebuild was done twice, and the log may show a run as both
     "succeeded" and "interrupted" (R3). The figures can still be right (R1) by luck of timing.
   - One run was killed (deadlock or error): its work was undone and it is marked "failed" or "interrupted".
   Either way the conclusion is the same: without the lock, the result of a night depends on a race.
   Steps 10-11 must show the lock removes it: one run succeeds, the other is skipped, the data is right.
"@ | Out-File -Append -Encoding utf8 $log
$o = Start-Race "10. TWO REFRESHES AT ONCE, WITH THE LOCK"
$t = $o -join "`n"
Assert-Check (($t -match "SKIPPED") -and ($t -match "succeeded")) "with the lock: one run succeeds, the other is skipped"
$o = Invoke-SqlStep "11. Check data and log after the guarded race" "reporting_test" "tests/sql/h7_race_check.sql"
$o | ForEach-Object { Write-Host "   $_" }
Assert-Check (($o -join "`n") -match "R1 RESULT: PASS") "after the guarded race the data matches the source"
Remove-TestCopies "12. Delete both test databases"
Test-ClinicalUnchanged "13. Fingerprint the REAL clinical database" "$dir/fingerprint_after_race_test.txt"
Write-Host "Full output: $log"
Complete-Checks
