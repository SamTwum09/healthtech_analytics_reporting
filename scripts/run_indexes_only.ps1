<#
run_indexes_only.ps1: measure the team's "just add indexes to the clinical database" proposal, without
touching the clinical database. Builds a throwaway copy (clinical_test) at one scale, times the four baseline
queries on it as it is, adds the indexes in sql/06_alternatives/indexes_only.sql and times them again: back
to back, same day, same data, so the indexes are the only difference. Timing is run_timings.ps1, as for the
baseline: restart, empty caches, 1 cold + 5 warm, plan kept. Then deletes the copy. The real clinical data is
fingerprinted before and after and must be identical.
  powershell -ExecutionPolicy Bypass -File scripts\run_indexes_only.ps1 -Scale x4
Writes evidence/copy_no_indexes/<scale>/ (copy as it is) and evidence/indexes_only/<scale>/ (with the indexes,
plus the load, index and fingerprint files). Scaled data must exist first (README, "Scaling the data").
Like the tests, it recreates the throwaway databases (clinical_test, reporting_test): do not run it while a test runs.
#>
param([Parameter(Mandatory = $true)][ValidateSet("x4", "x12")][string]$Scale)
. (Join-Path $PSScriptRoot "_common.ps1")

$dir = "evidence/indexes_only/$Scale"
New-Item -ItemType Directory -Force $dir | Out-Null
$psql = @("compose", "exec", "-T", "db", "psql", "-X", "-U", $AdminUser, "-v", "ON_ERROR_STOP=1")

function Invoke-Step([string]$label, [string[]]$cmd, [string]$file) {
    Write-Host $label
    $out = & docker @cmd 2>&1 | ForEach-Object { "$_" }
    $code = $LASTEXITCODE
    if ($file) { $out | Out-File -Encoding utf8 "$dir/$file" }
    if ($code -ne 0) { throw "STOPPED: '$label' failed (exit $code). See $dir/$file" }
    return $out
}
function Measure-QuerySet([string]$set) {
    & powershell -ExecutionPolicy Bypass -File scripts\run_timings.ps1 -Scale $Scale -Set $set
    if ($LASTEXITCODE -ne 0) { throw "STOPPED: timing set '$set' failed (exit $LASTEXITCODE)" }
}
function Get-NonEmptyLines([string]$path) { Get-Content $path | ForEach-Object { $_.TrimEnd() } | Where-Object { $_ -ne "" } }

Invoke-Step "1/7 Fingerprint the REAL clinical data (before)" `
    ($psql + @("-d", $ClinicalDb, "-f", "sql/00_setup/source_fingerprint.sql")) "fingerprint_before.txt" | Out-Null
# The copy holds a full copy of the patient data: it is deleted whatever happens (finally), so a failed load or
# index build never leaves patient records behind in clinical_test.
$ok = $false
try {
    Invoke-Step "2/7 Create the throwaway copy clinical_test" `
        ($psql + @("-d", $ClinicalDb, "-f", "tests/sql/h0_create_test_dbs.sql")) "" | Out-Null
    Invoke-Step "3/7 Load it at $Scale (supplied schema.sql and load.sql, unchanged)" `
        ($psql + @("-d", "clinical_test", "-f", "/lab/schema.sql")) "load_schema.txt" | Out-Null
    Invoke-Step "    load.sql from /lab/scaled/$Scale" @("compose", "exec", "-T", "-w", "/lab/scaled/$Scale", "db", "psql", "-X",
        "-U", $AdminUser, "-v", "ON_ERROR_STOP=1", "-d", "clinical_test", "-f", "/lab/load.sql") "load_data.txt" | Out-Null
    Invoke-Step "    fresh statistics (the same VACUUM the index step runs)" `
        ($psql + @("-d", "clinical_test", "-f", "sql/06_alternatives/prepare_copy.sql")) "" | Out-Null

    Write-Host "4/7 Time Q1-Q4 on the copy as it is, no extra indexes (same harness as the baseline)"
    Measure-QuerySet "copy_no_indexes"
    Invoke-Step "5/7 Add the indexes (build time and size recorded)" `
        ($psql + @("-d", "clinical_test", "-f", "sql/06_alternatives/indexes_only.sql")) "indexes.txt" |
        Select-String "Time:|total_added|ix_alt" | ForEach-Object { Write-Host "   $_" }
    Write-Host "6/7 Time Q1-Q4 on the indexed copy"
    Measure-QuerySet "indexes_only"
    $ok = $true
} catch {
    Write-Host $_
} finally {
    Write-Host "7/7 Delete the copy, fingerprint the REAL clinical data again"
    & docker @psql -d $ClinicalDb -f tests/sql/h9_drop_test_dbs.sql 2>&1 | Out-Null
}
Invoke-Step "    fingerprint after" ($psql + @("-d", $ClinicalDb, "-f", "sql/00_setup/source_fingerprint.sql")) "fingerprint_after.txt" | Out-Null
$same = -not (Compare-Object (Get-NonEmptyLines "$dir/fingerprint_before.txt") (Get-NonEmptyLines "$dir/fingerprint_after.txt"))
$verdict = if ($same) { "IDENTICAL" } else { "DIFFERENT" }
"clinical fingerprint before vs after the indexes-only test: $verdict" | Out-File -Encoding utf8 "$dir/fingerprint_compare.txt"
Write-Host "   clinical fingerprint before vs after: $verdict"
if (-not $same -or -not $ok) { exit 1 }
