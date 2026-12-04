# _common.ps1: shared start-up for every script and test. Load it first with:
#   . (Join-Path $PSScriptRoot "_common.ps1")              (from scripts/)
#   . (Join-Path $PSScriptRoot "..\scripts\_common.ps1")   (from tests/)
# It
#   - runs from the project folder, wherever the script was started from;
#   - copies the six settings (README, Setup step 1) from the saved Windows user settings into this window,
#     so docker compose finds them even in a window opened before they were saved;
#   - provides $AdminUser and $ClinicalDb from those settings (POSTGRES_USER, POSTGRES_DB), so no script
#     types a login or database name of its own.

# "Continue", not "Stop": PowerShell 5 treats any stderr text from docker as fatal. Exit codes are checked instead.
$ErrorActionPreference = "Continue"
$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Set-Location $ProjectRoot

$Settings = "POSTGRES_USER", "POSTGRES_PASSWORD", "POSTGRES_DB",
            "REPORTING_READER_PASSWORD", "REPORTING_ETL_PASSWORD", "REPORTING_ANALYST_PASSWORD"
foreach ($name in $Settings) {
    if (-not [Environment]::GetEnvironmentVariable($name)) {
        [Environment]::SetEnvironmentVariable($name, [Environment]::GetEnvironmentVariable($name, "User"), "Process")
    }
}

# A setting's value: from this window, or else from the running database container (covers a .env file).
function Get-Setting([string]$name) {
    $value = [Environment]::GetEnvironmentVariable($name)
    if (-not $value) { $value = & docker compose exec -T db printenv $name 2>$null | Select-Object -First 1 }
    return "$value".Trim()
}

$AdminUser  = Get-Setting "POSTGRES_USER"   # admin login: loads data, setup, fingerprints
$ClinicalDb = Get-Setting "POSTGRES_DB"     # the clinical database
