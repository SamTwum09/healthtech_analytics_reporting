# run_refresh_tests.ps1: on the REAL reporting database, prove the refresh is repeatable (identical
# snapshots), one at a time (second run skipped), never blocks readers, and never changes clinical data.
#   powershell -ExecutionPolicy Bypass -File tests\run_refresh_tests.ps1     -> evidence/refresh_tests/

$dir = "evidence/refresh_tests"
$log = "$dir/summary.txt"
. (Join-Path $PSScriptRoot "_test_common.ps1")
"Refresh tests, $(Get-Date -Format 'yyyy-MM-dd HH:mm')" | Out-File -Encoding utf8 $log

$admin   = @("compose", "exec", "-T", "db", "psql", "-X", "-U", $AdminUser)          # run log and fingerprints
$etl     = @("compose", "exec", "-T", "db", "psql", "-X", "-U", "reporting_etl")     # the pipeline: refreshes
$analyst = @("compose", "exec", "-T", "db", "psql", "-X", "-U", "reporting_analyst") # what analysts see

function Save-Output([string]$name, [string[]]$cmd) {
    $out = & docker @cmd 2>&1 | ForEach-Object { "$_" }
    $out | Out-File -Encoding utf8 "$dir/$name"
    return $out
}

Write-Host "1/4 Re-run test: snapshot, refresh again, snapshot"
Save-Output "snapshot_before.txt" ($analyst + @("-d", "reporting", "-f", "tests/sql/t_answers_snapshot.sql")) | Out-Null
$o = Save-Output "rerun_refresh.txt" ($etl + @("-d", "reporting", "-v", "ON_ERROR_STOP=1", "-f", "sql/03_reporting/04_refresh.sql"))
Assert-Check (($o -join "`n") -match "succeeded") "the re-run refresh succeeds"
Save-Output "snapshot_after.txt"  ($analyst + @("-d", "reporting", "-f", "tests/sql/t_answers_snapshot.sql")) | Out-Null
$d1 = Compare-Object (Get-NonEmptyLines "$dir/snapshot_before.txt") (Get-NonEmptyLines "$dir/snapshot_after.txt")
Assert-Check (-not $d1) "re-run gives identical tables (snapshot_before.txt = snapshot_after.txt)"

Write-Host "2/4 + 3/4 Two refreshes at once, and an analyst's report during the build (about 40 seconds)"
# No double quotes or brackets: PowerShell 5 mangles them.
$script = 'psql -X -U reporting_etl -d reporting -q -f sql/03_reporting/04_refresh.sql > /tmp/first_refresh.txt 2>&1 & ' +
          'sleep 2; echo == SECOND REFRESH, started 2 s after the first:; ' +
          'psql -X -U reporting_etl -d reporting -q -f sql/03_reporting/04_refresh.sql; ' +
          'sleep 5; echo == REPORT DURING THE BUILD, as reporting_analyst:; ' +
          'psql -X -U reporting_analyst -d reporting -f tests/sql/t_reader_probe.sql; ' +
          'wait; echo == FIRST REFRESH, end of its output:; tail -3 /tmp/first_refresh.txt'
$o = Save-Output "concurrency_and_readers.txt" @("compose", "exec", "-T", "db", "sh", "-c", $script)
$o | ForEach-Object { Write-Host "    $_" }
$t = $o -join "`n"
Assert-Check ($t -match "SKIPPED") "a second refresh started during the first is skipped"
Assert-Check ($t -match "q1_visits_in_live_table") "a report during the build gets an answer"
Assert-Check ($t -match "Refresh run \d+ succeeded") "the first refresh still succeeds"
Save-Output "refresh_log.txt" ($admin + @("-d", "reporting", "-f", "tests/sql/t_refresh_log.sql")) | Out-Null

Write-Host "4/4 Clinical database fingerprint"
Test-ClinicalUnchanged "Fingerprint the REAL clinical database" "$dir/fingerprint_after_refresh_tests.txt"
Complete-Checks
