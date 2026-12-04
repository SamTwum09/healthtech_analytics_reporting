# trust_check.ps1: build the morning "safe to quote?" page (improvement beyond the brief).
#   powershell -ExecutionPolicy Bypass -File scripts\trust_check.ps1     (run_refresh.ps1 calls it every night)
# Writes reports/trust_check.html plus a dated copy. Exit code: 0 = OK, 2 = USE WITH CARE, 1 = page not built.
param([string]$Database = "reporting", [string]$OutDir = "reports")
. (Join-Path $PSScriptRoot "_common.ps1")

New-Item -ItemType Directory -Force $OutDir | Out-Null
$dated = "$OutDir/trust_check_$(Get-Date -Format 'yyyyMMdd_HHmm').html"

$page = @("compose", "exec", "-T", "db", "psql", "-X", "-U", "reporting_etl", "-d", $Database, "-q", "-v", "ON_ERROR_STOP=1",
          "-f", "sql/05_trust_check/trust_check_page.sql")
$html = & docker @page 2>&1 |
        ForEach-Object { "$_" }
if ($LASTEXITCODE -ne 0) {
    Write-Host "Trust check could not be built:"; $html | Select-Object -Last 5 | ForEach-Object { Write-Host "  $_" }
    exit 1
}
$html | Out-File -Encoding utf8 $dated
Copy-Item $dated "$OutDir/trust_check.html" -Force

$text = $html -join "`n"
if ($text -match "USE WITH CARE") {
    Write-Host "TRUST CHECK: USE WITH CARE - open $OutDir\trust_check.html before quoting these figures."
    [regex]::Matches($text, "<li>(.*?)</li>") | ForEach-Object { Write-Host "  - $($_.Groups[1].Value)" }
    exit 2
}
Write-Host "TRUST CHECK: OK - $OutDir\trust_check.html"
exit 0
