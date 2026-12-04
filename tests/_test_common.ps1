# _test_common.ps1: helpers shared by every test runner. Set $dir (evidence folder) and $log (result file),
# then load it:   . (Join-Path $PSScriptRoot "_test_common.ps1")
# Also loads scripts/_common.ps1: project folder, settings, $AdminUser, $ClinicalDb.
. (Join-Path $PSScriptRoot "..\scripts\_common.ps1")

New-Item -ItemType Directory -Force $dir | Out-Null
$failures = New-Object System.Collections.ArrayList

function Assert-Check([bool]$ok, [string]$what) {   # record one check; the run fails at the end if any check failed
    $word = if ($ok) { "pass" } else { "FAIL" }
    Write-Host "   ${word}: $what"
    "   ${word}: $what" | Out-File -Append -Encoding utf8 $log
    if (-not $ok) { [void]$failures.Add($what) }
}

function Complete-Checks {   # exit 0 only if every check passed
    $result = if ($failures.Count -eq 0) { "RESULT: PASS" } else { "RESULT: FAIL ($($failures -join '; '))" }
    Write-Host $result
    $result | Out-File -Append -Encoding utf8 $log
    if ($failures.Count -eq 0) { exit 0 } else { exit 1 }
}

# The psql command that runs one SQL file: the single place it is built, used by Invoke-SqlStep and by the
# race test. Reporting databases run as the pipeline login reporting_etl; the clinical databases as the admin login.
function Get-PsqlArgs([string]$db, [string]$file, [string[]]$extra = @()) {
    $user = if ($db -like "reporting*") { "reporting_etl" } else { $AdminUser }
    return @("psql", "-X", "-U", $user, "-d", $db, "-v", "ON_ERROR_STOP=1") + $extra + @("-f", $file)
}

# Run one SQL file; stop the whole test if it fails.
function Invoke-SqlStep([string]$label, [string]$db, [string]$file, [string[]]$extra = @()) {
    Write-Host $label
    "`n######## $label" | Out-File -Append -Encoding utf8 $log
    $cmd = @("compose", "exec", "-T", "db") + (Get-PsqlArgs $db $file $extra)
    $out = & docker @cmd 2>&1 | ForEach-Object { "$_" }
    $out | Out-File -Append -Encoding utf8 $log
    if ($LASTEXITCODE -ne 0) { Write-Host "STOPPED: step failed (exit $LASTEXITCODE). See $log"; exit 1 }
    return $out
}

# One value from a query (first column of the first row), e.g. the latest run ID. SQL goes in on stdin:
# PowerShell 5 strips double quotes from program arguments.
function Get-SqlValue([string]$db, [string]$sql) {
    $user = if ($db -like "reporting*") { "reporting_etl" } else { $AdminUser }
    $value = $sql | docker compose exec -T db psql -X -At -U $user -d $db
    if ($LASTEXITCODE -ne 0) { Write-Host "STOPPED: query on $db failed (exit $LASTEXITCODE)"; exit 1 }
    return "$value".Trim()
}

# The trust-check page's verdict: "USE WITH CARE" if the page says so, otherwise "OK".
function Get-Verdict([string]$path) {
    $t = (Get-Content $path) -join "`n"
    if ($t -match "USE WITH CARE") { "USE WITH CARE" } else { "OK" }
}

function Get-NonEmptyLines([string]$path) {   # non-empty lines, trailing spaces removed
    Get-Content $path | ForEach-Object { $_.TrimEnd() } | Where-Object { $_ -ne "" }
}

# Steps 1-6 of every test on copies: throwaway clinical_test loaded with the supplied schema.sql and load.sql,
# and reporting_test linked to it with empty reporting tables. The real databases are not touched.
function New-TestCopies {
    $toTestDb = @("-v", "reporting_db=reporting_test")
    Invoke-SqlStep "1. Create empty throwaway clinical_test"         $ClinicalDb      "tests/sql/h0_create_test_dbs.sql" | Out-Null
    Invoke-SqlStep "2. Supplied schema.sql into clinical_test"       "clinical_test"  "schema.sql" | Out-Null
    Invoke-SqlStep "3. Supplied load.sql into clinical_test"         "clinical_test"  "load.sql" | Out-Null
    Invoke-SqlStep "4. Setup reporting_test linked to clinical_test" "clinical_test"  "sql/03_reporting/01_setup.sql" $toTestDb | Out-Null
    Invoke-SqlStep "5. Persistent tables in reporting_test"          "reporting_test" "sql/03_reporting/02_ddl_persistent.sql" | Out-Null
    Invoke-SqlStep "6. Rebuilt tables in reporting_test"             "reporting_test" "sql/03_reporting/03_ddl_rebuilt.sql" | Out-Null
}

function Remove-TestCopies([string]$label) {
    Invoke-SqlStep $label $ClinicalDb "tests/sql/h9_drop_test_dbs.sql" | Out-Null
}

# Fingerprint the REAL clinical database into $path and check it matches evidence/fingerprint_before.txt.
function Test-ClinicalUnchanged([string]$label, [string]$path) {
    Invoke-SqlStep $label $ClinicalDb "sql/00_setup/source_fingerprint.sql" | Out-File -Encoding utf8 $path
    Assert-Check (-not (Compare-Object (Get-NonEmptyLines "evidence/fingerprint_before.txt") (Get-NonEmptyLines $path))) "real clinical fingerprint unchanged"
}
