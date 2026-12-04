<#
run_layer_at_scale.ps1: measure the reporting layer at one scale (x1, x4 or x12).
Loads the data, renews setup (reloading removes the read-only login's access), fingerprints the clinical
data, refreshes, reconciles, fingerprints again (must match), then times Q1-Q5 with run_timings.ps1.
  powershell -ExecutionPolicy Bypass -File scripts\run_layer_at_scale.ps1 -Scale x4      (x1 = no timings)
Writes evidence/layer/<scale>/. Scaled data must exist first (README, "Scaling the data").
#>
param([Parameter(Mandatory = $true)][ValidateSet("x1", "x4", "x12")][string]$Scale)
. (Join-Path $PSScriptRoot "_common.ps1")

$dir = "evidence/layer/$Scale"
New-Item -ItemType Directory -Force $dir | Out-Null
$loadDir = if ($Scale -eq "x1") { "/lab" } else { "/lab/scaled/$Scale" }

function Invoke-Step([string]$label, [string[]]$cmd, [string]$file) {
    Write-Host $label
    $out = & docker @cmd 2>&1 | ForEach-Object { "$_" }
    $code = $LASTEXITCODE
    if ($file) { $out | Out-File -Encoding utf8 "$dir/$file" }
    if ($code -ne 0) { Write-Host "STOPPED: '$label' failed (exit $code). See $dir/$file"; exit 1 }
    return $out
}
function Get-NonEmptyLines([string]$path) { Get-Content $path | ForEach-Object { $_.TrimEnd() } | Where-Object { $_ -ne "" } }
$psql = @("compose", "exec", "-T", "db", "psql", "-X", "-U", $AdminUser, "-v", "ON_ERROR_STOP=1")     # admin: load, setup
$etl  = @("compose", "exec", "-T", "db", "psql", "-X", "-U", "reporting_etl", "-v", "ON_ERROR_STOP=1") # the pipeline

Invoke-Step "1/6 Load clinical data at $Scale (schema.sql)" ($psql + @("-d", $ClinicalDb, "-f", "/lab/schema.sql")) "load_schema.txt" | Out-Null
$loadCmd = @("compose", "exec", "-T", "-w", $loadDir, "db", "psql", "-X", "-U", $AdminUser,
             "-v", "ON_ERROR_STOP=1", "-d", $ClinicalDb, "-f", "/lab/load.sql")
Invoke-Step "    load.sql from $loadDir" $loadCmd "load_data.txt" |
    Select-String "^\s*(billing|encounters|patients)\s" | ForEach-Object { Write-Host "   $_" }
Invoke-Step "2/6 Renew read-only access and foreign tables (01_setup.sql)" `
    ($psql + @("-d", $ClinicalDb, "-f", "sql/03_reporting/01_setup.sql")) "setup.txt" | Out-Null
Invoke-Step "    persistent tables up to date (02_ddl_persistent.sql, safe to re-run)" `
    ($etl + @("-d", "reporting", "-f", "sql/03_reporting/02_ddl_persistent.sql")) "ddl_persistent.txt" | Out-Null
Invoke-Step "3/6 Fingerprint the clinical data at $Scale" `
    ($psql + @("-d", $ClinicalDb, "-f", "sql/00_setup/source_fingerprint.sql")) "fingerprint_before_refresh.txt" | Out-Null
Invoke-Step "4/6 Refresh the reporting layer" ($etl + @("-d", "reporting", "-f", "sql/03_reporting/04_refresh.sql")) "refresh.txt" |
    Select-String "succeeded|provider history" | ForEach-Object { Write-Host "   $_" }
Invoke-Step "5/6 Reconcile, and fingerprint again" `
    ($etl + @("-d", "reporting", "-f", "sql/03_reporting/05_reconcile.sql")) "reconcile.txt" | Out-Null
Invoke-Step "    fingerprint" `
    ($psql + @("-d", $ClinicalDb, "-f", "sql/00_setup/source_fingerprint.sql")) "fingerprint_after_refresh.txt" | Out-Null
$fpBefore = Get-NonEmptyLines "$dir/fingerprint_before_refresh.txt"
$fpAfter  = Get-NonEmptyLines "$dir/fingerprint_after_refresh.txt"
$same = if (Compare-Object $fpBefore $fpAfter) { "DIFFERENT (investigate!)" } else { "IDENTICAL" }
Write-Host "   clinical fingerprint before vs after refresh: $same"
"clinical fingerprint before vs after refresh: $same" | Out-File -Encoding utf8 "$dir/fingerprint_compare.txt"
if ($same -ne "IDENTICAL") { Write-Host "STOPPED: the clinical data changed. Investigate before timing."; exit 1 }

if ($Scale -eq "x1") { Write-Host "Back on the 1x sample; no timings taken at x1."; exit 0 }
Write-Host "6/6 Time Q1-Q5 on the reporting layer (same harness as the baseline)"
& powershell -ExecutionPolicy Bypass -File scripts\run_timings.ps1 -Scale $Scale -Set layer
if ($LASTEXITCODE -ne 0) { Write-Host "STOPPED: timings did not finish cleanly (exit $LASTEXITCODE)"; exit 1 }
