<#
run_timings.ps1: time each question on the data loaded now.
Per query: restart the database and empty the caches, run it 6 times (1 cold + 5 warm), save the plan.
Writes summary.csv: cold, and median / p95 / worst of the warm runs.
  powershell -ExecutionPolicy Bypass -File scripts\run_timings.ps1 -Scale x4 -Set baseline
-Scale: label for the results (the real visit count is recorded too). -Set: baseline (sql\01_baseline,
clinical database), layer (sql\04_reports, reporting database), or, on the throwaway clinical_test copy
and run through scripts\run_indexes_only.ps1: copy_no_indexes (sql\01_baseline before the extra indexes)
and indexes_only (sql\01_baseline after them).
#>
param(
  [Parameter(Mandatory = $true)][string]$Scale,
  [string]$Set = "baseline",
  [int]$Runs = 6
)
. (Join-Path $PSScriptRoot "_common.ps1")
$queryDir = @{ "baseline" = "sql/01_baseline"; "layer" = "sql/04_reports"
                "copy_no_indexes" = "sql/01_baseline"; "indexes_only" = "sql/01_baseline" }[$Set]
# Database per set; "" = the clinical database.
$dbName   = @{ "baseline" = ""; "layer" = "reporting"; "copy_no_indexes" = "clinical_test"; "indexes_only" = "clinical_test" }[$Set]
$countDb  = if ($dbName -eq "clinical_test") { "clinical_test" } else { $ClinicalDb }   # where the visits are counted
if (-not $queryDir) { throw "Unknown -Set '$Set'" }
$CacheDropImage = "alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf"
$outDir = "evidence/$Set/$Scale"        # forward slashes: also used inside the Linux container
New-Item -ItemType Directory -Force $outDir | Out-Null

function Wait-Healthy {
  for ($i = 0; $i -lt 60; $i++) {
    $h = docker inspect -f "{{.State.Health.Status}}" (docker compose ps -q db)
    if ($h -eq "healthy") { return }
    Start-Sleep -Seconds 2
  }
  throw "Database did not become healthy"
}

function Get-Median([double[]]$v) {
  $s = $v | Sort-Object; $n = $s.Count
  if ($n -eq 0) { return $null }
  if ($n % 2) { return $s[[int](($n - 1) / 2)] }
  return ($s[$n / 2 - 1] + $s[$n / 2]) / 2
}
function Get-P95([double[]]$v) {   # nearest-rank; with 5 warm runs this is the slowest
  $s = $v | Sort-Object; $n = $s.Count
  if ($n -eq 0) { return $null }
  return $s[[math]::Ceiling(0.95 * $n) - 1]
}

# SQL goes in on stdin: PowerShell 5 strips double quotes from program arguments.
$encounters = "SELECT count(*) FROM clinical.encounters;" |
  docker compose exec -T db psql -X -At -U $AdminUser -d $countDb
if ($LASTEXITCODE -ne 0 -or -not $encounters) { throw "Could not count encounters: is the database running and loaded?" }
$encounters = "$encounters".Trim()
Write-Host "Scale label $Scale, encounters loaded: $encounters"

$rows = @()
foreach ($q in Get-ChildItem $queryDir -Filter "q*.sql" | Sort-Object Name) {
  $name = $q.BaseName
  Write-Host "`n== $name : restarting database and emptying caches"
  docker compose restart db 2>&1 | Out-Null
  Wait-Healthy
  # Emptying the OS file cache needs a privileged container (it writes to the Docker VM's /proc). It runs one
  # fixed command and exits; the image is pinned to an exact version and digest.
  docker run --rm --privileged $CacheDropImage sh -c "sync; echo 3 > /proc/sys/vm/drop_caches" 2>&1 | Out-Null
  if ($LASTEXITCODE -eq 0) {
    $cacheNote = "os cache dropped"
  } else {
    $cacheNote = "os cache NOT dropped"
    Write-Warning "Could not drop the OS file cache; cold run may be partly warm."
  }

  Write-Host "   running $Runs times (run 1 = cold); limit 10 min per run"
  $started = Get-Date
  $sqlPath  = "/lab/$queryDir/$($q.Name)"
  $planPath = "/lab/$outDir/${name}_plan.txt"
  # Empty $dbName (baseline) is dropped by PowerShell 5, so time_query.sh uses the clinical database.
  $out = docker compose exec -T db sh /lab/scripts/time_query.sh $sqlPath $Runs $planPath $dbName 2>&1
  $rc = $LASTEXITCODE
  $out | Out-File -Encoding utf8 (Join-Path $outDir "${name}_raw.txt")

  $times = @([regex]::Matches(($out -join "`n"), 'Time: ([0-9.]+) ms') | ForEach-Object { [double]$_.Groups[1].Value })
  $timedOut = ($out -join "`n") -match 'statement timeout'
  $cold = if ($times.Count -ge 1) { $times[0] } else { $null }
  $warm = if ($times.Count -ge 2) { [double[]]$times[1..($times.Count - 1)] } else { @() }
  $status = if ($timedOut) { "STOPPED: over 10 min" } elseif ($rc -ne 0) { "ERROR (see raw file)" } else { "ok" }

  $row = [pscustomobject]@{
    question        = $name
    scale           = $Scale
    encounters      = $encounters
    runs_completed  = $times.Count
    cold_ms         = $cold
    median_warm_ms  = Get-Median $warm
    p95_warm_ms     = Get-P95 $warm
    worst_warm_ms   = if ($warm.Count) { ($warm | Measure-Object -Maximum).Maximum } else { $null }
    status          = $status
    cache           = $cacheNote
    started         = $started.ToString("s")
  }
  $rows += $row
  $row | Format-List | Out-String | Write-Host
}

$csv = Join-Path $outDir "summary.csv"
$rows | Export-Csv -NoTypeInformation -Encoding utf8 $csv
Write-Host "`nSummary written to $csv"
$rows | Format-Table question, scale, runs_completed, cold_ms, median_warm_ms, p95_warm_ms, worst_warm_ms, status -AutoSize
# A query that errored or hit the 10-minute limit is in the summary, and the run as a whole fails, so a
# calling script cannot report success on missing timings.
$failed = @($rows | Where-Object { $_.status -ne "ok" })
if ($failed.Count) { Write-Warning "$($failed.Count) question(s) did not finish cleanly: see summary.csv"; exit 1 }
