#!/usr/bin/env bash
#
# run-sql-change.sh <change.sql> [--apply] [--resume] -- run a reviewed SQL change file
# against the production database.
#
# Without --apply it's a dry run: everything runs in one transaction, the expected and actual
# row counts are printed, and it's rolled back. With --apply it first copies the rows the
# change will touch to a folder on this machine, then makes the change, which commits only if
# every count is as expected. --resume continues a batched change that stopped partway.
#
# File format and rules: tools/jobs/run_sql_change.pl. Overview: docs/maintenance-jobs.md.
#
# The copies can hold members' private writing, so they go outside the repo:
# ~/e2-sql-backups, or E2_SQL_BACKUP_DIR. Requires: awscli, jq, perl.
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUNNER="$HERE/../jobs/run_sql_change.pl"
REGION="${E2_REGION:-us-west-2}"
QUERY_FUNCTION="${E2_QUERY_FUNCTION:-e2-readonly-query}"
PAGE="${E2_SQL_BACKUP_PAGE:-50000}"

usage() { echo "usage: run-sql-change.sh <change.sql> [--apply] [--resume]" >&2; exit 2; }
FILE=''; APPLY=''; RESUME=''
for arg in "$@"; do
  case "$arg" in
    --apply)  APPLY=1 ;;
    --resume) RESUME=1 ;;
    -*)       usage ;;
    *)        [ -z "$FILE" ] || usage; FILE="$arg" ;;
  esac
done
[ -n "$FILE" ] || usage
[ -f "$FILE" ] || { echo "no such file: $FILE" >&2; exit 2; }

perl "$RUNNER" --check "$FILE"
NAME="$(basename "$FILE" .sql)"
WORK="$(mktemp -d)"
trap 'rm -r "$WORK"' EXIT

# One read-only query; the rows as JSON on stdout.
query() {
  jq -nc --arg sql "$1" '{sql:$sql}' > "$WORK/payload.json"
  aws lambda invoke --function-name "$QUERY_FUNCTION" --region "$REGION" \
    --cli-binary-format raw-in-base64-out --payload "file://$WORK/payload.json" "$WORK/out.json" >/dev/null
  if ! jq -e 'has("rows")' "$WORK/out.json" >/dev/null; then
    echo ">> the copy failed: $(jq -r '.error // .errorMessage // "no rows in the answer"' "$WORK/out.json")" >&2
    return 1
  fi
}

backup() {
  local dir plan i n table where columns key expect got last file limit
  umask 077
  dir="${E2_SQL_BACKUP_DIR:-$HOME/e2-sql-backups}/$(date +%Y%m%d-%H%M%S)-$NAME"
  mkdir -p "$dir"
  cp "$FILE" "$dir/"
  plan="$(perl "$RUNNER" --plan "$FILE")"
  n="$(jq length <<<"$plan")"
  echo ">> copying the rows it will change to $dir"
  for ((i = 0; i < n; i++)); do
    table="$(jq -r ".[$i].table" <<<"$plan")";     where="$(jq -r ".[$i].where" <<<"$plan")"
    columns="$(jq -r ".[$i].columns" <<<"$plan")"; key="$(jq -r ".[$i].key" <<<"$plan")"
    expect="$(jq -r ".[$i].expect" <<<"$plan")"
    file="$dir/$(printf '%02d' $((i + 1)))-$table.jsonl"    # one row per line
    : > "$file"
    if [ -z "$key" ]; then
      query "SELECT $columns FROM \`$table\` WHERE $where LIMIT $PAGE"
      jq -c '.rows[]' "$WORK/out.json" >> "$file"
      if [ "$(jq -r .truncated "$WORK/out.json")" = true ] || [ "$(wc -l < "$file")" -ge "$PAGE" ]; then
        echo ">> too many rows in $table to copy at once: name the columns with \"-- backup: <unique key>, ...\"" >&2
        return 1
      fi
    else
      last=''
      while :; do
        limit="($where)"
        [ -z "$last" ] || limit="$limit AND \`$key\` > $last"
        query "SELECT $columns FROM \`$table\` WHERE $limit ORDER BY \`$key\` LIMIT $PAGE"
        got="$(jq '.rows | length' "$WORK/out.json")"
        jq -c '.rows[]' "$WORK/out.json" >> "$file"
        [ "$got" -ge "$PAGE" ] || [ "$(jq -r .truncated "$WORK/out.json")" = true ] || break
        last="$(jq -r --arg k "$key" '.rows[-1][$k] // empty' "$WORK/out.json")"
        [[ "$last" =~ ^[0-9]+$ ]] || { echo ">> $key must be a numeric unique key to copy this many rows" >&2; return 1; }
      done
    fi
    got="$(wc -l < "$file")"
    echo ">>   $table: $got row(s)"
    if [ "$got" -lt "$expect" ] && [ -z "$RESUME" ]; then
      echo ">> expected at least $expect row(s) in $table. Not running it." >&2
      return 1
    fi
  done
}

if [ -n "$APPLY" ]; then backup; else echo ">> dry run (add --apply to make the change)"; fi

# The job runs one file, so attach the change to the runner. The attached runner is this
# checkout's, whatever version the site is on.
JOB="$WORK/sql-change-$NAME.pl"
{ cat "$RUNNER"; printf '\n__DATA__\n'; cat "$FILE"; } > "$JOB"

"$HERE/run-fargate-job.sh" "$JOB" "E2_SQL_NAME=$NAME" ${APPLY:+E2_APPLY=1} ${RESUME:+E2_RESUME=1}
