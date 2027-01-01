#!/usr/bin/env bash
#
# run-schema-change.sh [deploy|baseline|waiting] [--apply] -- bring production's tables up to this checkout's db/schema.
#
#   run-schema-change.sh             what production has, and the SQL of what it doesn't have yet. Changes nothing
#   run-schema-change.sh --apply     makes those changes, one at a time, with sqitch
#   run-schema-change.sh waiting     only the names of what production doesn't have yet, in a second or two
#   run-schema-change.sh baseline --apply     once: records the tables production had before sqitch
#
# It runs as a one-off task (tools/jobs/run_schema_change.pl, docs/maintenance-jobs.md). MySQL can't roll back a
# change to a table, so there's no dry run beyond the first form: try a change on a dev database first.
# docs/schema-and-fixtures.md has the rest. Requires: awscli, jq, tar.
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
usage() { echo "usage: run-schema-change.sh [deploy|baseline|waiting] [--apply]" >&2; exit 2; }
WHAT=deploy; APPLY=''
for arg in "$@"; do
  case "$arg" in
    deploy|baseline|waiting) WHAT="$arg" ;;
    --apply)         APPLY=1 ;;
    *)               usage ;;
  esac
done

# ops/run-codebuild.rb asks this at each deploy. It reads sqitch's records with the read-only query function, so there's
# no task to wait for; before the baseline is recorded there are none, and everything is waiting.
if [ "$WHAT" = waiting ]; then
  [ -z "$APPLY" ] || usage
  ANSWER="$(mktemp)"
  trap 'rm "$ANSWER"' EXIT
  aws lambda invoke --function-name "${E2_QUERY_FUNCTION:-e2-readonly-query}" --region "${E2_REGION:-us-west-2}" \
    --cli-binary-format raw-in-base64-out "$ANSWER" \
    --payload '{"sql":"SELECT `change` FROM sqitch.changes WHERE project = '"'everything'"' LIMIT 20000"}' >/dev/null
  APPLIED="$(perl -MJSON::PP -0777 -ne 'my $answer = decode_json($_); my $error = $answer->{error} // "no complete answer";
    if ($answer->{rows} && !$answer->{truncated}) { print "$_->{change}\n" for @{ $answer->{rows} } }
    elsif ($error !~ /Unknown database .sqitch/) { die "$error\n" }' "$ANSWER")"
  grep -oE '^[a-z][a-z0-9_]*' "$HERE/../../db/schema/sqitch.plan" | grep -vxF -f <(printf '%s\n' "${APPLIED:-none of them}") || true
  exit 0
fi
[ "$WHAT" = deploy ] || [ -n "$APPLY" ] || usage
[ -n "$APPLY" ] || { WHAT=status; echo ">> what's applied and what isn't (add --apply to make the changes)"; }

WORK="$(mktemp -d)"
trap 'rm -r "$WORK"' EXIT
JOB="$WORK/schema-$WHAT.pl"
{ cat "$HERE/../jobs/run_schema_change.pl"; printf '\n__DATA__\n'; tar -czf - -C "$HERE/../../db/schema" . | base64; } > "$JOB"
"${E2_JOB_RUNNER:-$HERE/run-fargate-job.sh}" "$JOB" "E2_SCHEMA_DO=$WHAT"
