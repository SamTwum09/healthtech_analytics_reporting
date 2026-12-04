# run_refresh.ps1: the nightly job (ADR-003). Scheduled at 02:00; safe to run by hand at any time.
#   powershell -ExecutionPolicy Bypass -File scripts\run_refresh.ps1
# Waits up to 10 min for the database, keeps 90 days of logs, refreshes, records a failure straight away
# (06_mark_failed.sql), then rebuilds the trust-check page, which then says USE WITH CARE.
# Output: logs/refresh_<date>_<time>.txt.
# Exit code: 0 = succeeded or skipped, 4 = no database, 5 = settings missing, other = failed.
# Test options (tests/run_failure_test.ps1): -Database reporting_test -OutDir <folder> -TestFail.
param(
    [string]$Database = "reporting",
    [string]$OutDir = "reports",
    [switch]$TestFail    # force an error inside the build; 04_refresh.sql allows it on reporting_test only
)
. (Join-Path $PSScriptRoot "_common.ps1")

New-Item -ItemType Directory -Force "logs" | Out-Null
$log = "logs/refresh_$(Get-Date -Format 'yyyyMMdd_HHmm').txt"
"Refresh started $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') on $Database" | Out-File -Encoding utf8 $log

# docker compose needs the six settings (README, Setup step 1); stop with the real reason if any is missing.
$missing = @($Settings | Where-Object { -not [Environment]::GetEnvironmentVariable($_) })
if ($missing.Count -gt 0) {
    "Settings missing: $($missing -join ', ') (README, Setup step 1). Refresh not started." |
        Out-File -Append -Encoding utf8 $log
    Get-Content $log -Tail 1
    exit 5
}

# Wait for the database: up to 20 tries, 30 seconds apart.
$ready = $false
for ($try = 1; $try -le 20; $try++) {
    & docker compose exec -T db pg_isready -U reporting_etl -d $Database 2>&1 | Out-Null
    if ($LASTEXITCODE -eq 0) { $ready = $true; break }
    "Database not ready (try $try of 20); waiting 30 s" | Out-File -Append -Encoding utf8 $log
    Start-Sleep -Seconds 30
}
if (-not $ready) {
    "Database not reachable after 10 minutes; refresh not started. Is Docker Desktop running?" |
        Out-File -Append -Encoding utf8 $log
    Get-Content $log -Tail 2
    exit 4
}

# Keep 90 days of logs and dated trust-check pages.
$cutoff = (Get-Date).AddDays(-90)
Get-ChildItem "logs" -Filter "refresh_*.txt" -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -lt $cutoff } | Remove-Item -ErrorAction SilentlyContinue
Get-ChildItem $OutDir -Filter "trust_check_*.html" -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -lt $cutoff } | Remove-Item -ErrorAction SilentlyContinue

$etl = @("compose", "exec", "-T", "db", "psql", "-X", "-U", "reporting_etl", "-d", $Database)
$refresh = $etl + @("-v", "ON_ERROR_STOP=1") + $(if ($TestFail) { @("-v", "test_fail=1") } else { @() }) +
           @("-f", "sql/03_reporting/04_refresh.sql")
& docker @refresh 2>&1 | ForEach-Object { "$_" } | Out-File -Append -Encoding utf8 $log
$code = $LASTEXITCODE
"Refresh ended $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), exit code $code" | Out-File -Append -Encoding utf8 $log

# A failed run: record it now, not at the next run, so the trust-check page below reports it.
if ($code -ne 0) {
    & docker @($etl + @("-v", "exit_code=$code", "-f", "sql/03_reporting/06_mark_failed.sql")) 2>&1 |
        ForEach-Object { "$_" } | Out-File -Append -Encoding utf8 $log
}

# Rebuild the trust-check page, even after a failed run (it then shows the failure).
& powershell -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "trust_check.ps1") -Database $Database -OutDir $OutDir 2>&1 |
    ForEach-Object { "$_" } | Out-File -Append -Encoding utf8 $log
Get-Content $log -Tail 4
exit $code
