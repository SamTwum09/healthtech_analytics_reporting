#!/bin/sh
# time_query.sh: run one query N times inside the container, print each "Time: ... ms", then save an
# EXPLAIN (ANALYZE, BUFFERS) plan. Called by scripts/run_timings.ps1.
#   usage: sh /lab/scripts/time_query.sh <query.sql> <runs> <plan_file> [database]   (default: clinical)
# Fair measurement: the real query (no LIMIT, no count wrapper), output discarded, 10-minute limit per run.

Q="$1"; RUNS="$2"; PLAN="$3"; DBNAME="${4:-$POSTGRES_DB}"
DB="-X -q -U $POSTGRES_USER -d $DBNAME"
TMP=$(mktemp)
{
  printf '%s\n' '\set ON_ERROR_STOP on' "SET statement_timeout = '10min';" '\timing on' '\o /dev/null'
  i=1
  while [ "$i" -le "$RUNS" ]; do
    printf '%s\n' "\\echo run $i" "\\i $Q"
    i=$((i+1))
  done
  printf '%s\n' '\o' '\timing off'
} > "$TMP"

psql $DB -f "$TMP"
rc=$?
rm -f "$TMP"

# Plan only if the runs finished (a plan of a 10-minute query would take 10 more minutes).
if [ "$rc" -eq 0 ] && [ -n "$PLAN" ]; then
  { printf '%s\n' "SET statement_timeout = '10min';" 'EXPLAIN (ANALYZE, BUFFERS)'; cat "$Q"; } \
    | psql $DB > "$PLAN" 2>&1
fi
exit $rc
