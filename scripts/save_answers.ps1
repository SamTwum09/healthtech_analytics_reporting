<#
save_answers.ps1: save every answer as CSV (as-is and from the layer) and the index sizes.
Run on the data loaded now, normally the 1x sample:
  powershell -ExecutionPolicy Bypass -File scripts\save_answers.ps1
Writes evidence/answers/clinical_q1-q4.csv, evidence/answers/layer_q1-q5.csv, evidence/index_sizes.txt.
#>
. (Join-Path $PSScriptRoot "_common.ps1")
New-Item -ItemType Directory -Force "evidence/answers" | Out-Null
$sets = @(
  @{ name = "clinical"; db = $ClinicalDb;  user = $AdminUser;          folder = "sql/01_baseline" },
  @{ name = "layer";    db = "reporting";  user = "reporting_analyst"; folder = "sql/04_reports" }   # read as analysts do
)
foreach ($s in $sets) {
  foreach ($q in Get-ChildItem $s.folder -Filter "q*.sql" | Sort-Object Name) {
    $out = "evidence/answers/$($s.name)_$($q.BaseName.Substring(0, 2)).csv"
    $rows = & docker compose exec -T db psql -U $s.user -d $s.db -X --csv -v ON_ERROR_STOP=1 -f "$($s.folder)/$($q.Name)" 2>&1 |
            ForEach-Object { "$_" }
    if ($LASTEXITCODE -ne 0) {
        Write-Host "FAILED: $($s.name) $($q.Name)"
        $rows | Select-Object -Last 3 | ForEach-Object { Write-Host "  $_" }
        exit 1
    }
    $rows | Out-File -Encoding utf8 $out
    Write-Host ("{0,-22} {1,6} rows" -f $out, ($rows.Count - 1))
  }
}
& docker compose exec -T db psql -U reporting_etl -d reporting -X -f tests/sql/t_index_sizes.sql 2>&1 |
  ForEach-Object { "$_" } | Out-File -Encoding utf8 "evidence/index_sizes.txt"
Write-Host "evidence/index_sizes.txt written"
