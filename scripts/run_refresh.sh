#!/bin/sh
# run_refresh.sh: the nightly job for a Linux server. Same steps as run_refresh.ps1, with psql run directly
# (no Docker, no PowerShell): wait for the database, keep 90 days of logs, refresh, record a failure
# straight away (06_mark_failed.sql), build the trust-check page.
#
# Schedule with cron, under a service account (docs/refresh_schedule.md):
#   0 2 * * *  sh /path/to/project/scripts/run_refresh.sh
# Connection: the standard PG* settings (PGHOST, PGPORT); the reporting_etl password goes in that account's
# ~/.pgpass, never in this file.
# Optional settings: REPORTING_DB (default reporting), REPORTS_DIR (default reports),
#                    REFRESH_TEST_FAIL=1 (tests only: force an error; 04_refresh.sql allows it on reporting_test only).
# Exit code: 0 = succeeded or skipped, 4 = no database, other = failed (as run_refresh.ps1).
# Tested in the lab container by tests/run_failure_test.ps1: docker compose exec -T db sh /lab/scripts/run_refresh.sh

cd "$(dirname "$0")/.." || exit 1
DB="${REPORTING_DB:-reporting}"
OUT="${REPORTS_DIR:-reports}"
STAMP=$(date +%Y%m%d_%H%M)
mkdir -p logs "$OUT"
LOG="logs/refresh_${STAMP}.txt"
etl() { psql -X -U reporting_etl -d "$DB" "$@"; }

echo "Refresh started $(date '+%Y-%m-%d %H:%M:%S') on $DB" > "$LOG"

# Wait for the database: up to 20 tries, 30 seconds apart.
try=1
until pg_isready -q -U reporting_etl -d "$DB"; do
    if [ "$try" -ge 20 ]; then
        echo "Database not reachable after 10 minutes; refresh not started." >> "$LOG"
        tail -1 "$LOG"; exit 4
    fi
    echo "Database not ready (try $try of 20); waiting 30 s" >> "$LOG"
    try=$((try + 1)); sleep 30
done

# Keep 90 days of logs and dated trust-check pages.
find logs -name 'refresh_*.txt' -mtime +90 -exec rm -f {} +
find "$OUT" -name 'trust_check_*.html' -mtime +90 -exec rm -f {} +

if [ "${REFRESH_TEST_FAIL:-0}" = "1" ]; then TEST_VAR="-v test_fail=1"; else TEST_VAR=""; fi
# $TEST_VAR is unquoted on purpose: empty means no argument.
etl -v ON_ERROR_STOP=1 $TEST_VAR -f sql/03_reporting/04_refresh.sql >> "$LOG" 2>&1
code=$?
echo "Refresh ended $(date '+%Y-%m-%d %H:%M:%S'), exit code $code" >> "$LOG"

# A failed run: record it now, not at the next run, so the trust-check page below reports it.
if [ "$code" -ne 0 ]; then
    etl -v exit_code="$code" -f sql/03_reporting/06_mark_failed.sql >> "$LOG" 2>&1
fi

# Rebuild the trust-check page, even after a failed run (it then shows the failure).
PAGE="$OUT/trust_check_${STAMP}.html"
if etl -q -v ON_ERROR_STOP=1 -f sql/05_trust_check/trust_check_page.sql > "$PAGE" 2>> "$LOG"; then
    cp "$PAGE" "$OUT/trust_check.html"
    if grep -q "USE WITH CARE" "$PAGE"; then
        echo "TRUST CHECK: USE WITH CARE - open $OUT/trust_check.html before quoting these figures." >> "$LOG"
    else
        echo "TRUST CHECK: OK - $OUT/trust_check.html" >> "$LOG"
    fi
else
    echo "Trust check could not be built (see above)." >> "$LOG"
fi
tail -4 "$LOG"
exit "$code"
