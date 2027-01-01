#!/usr/bin/env bash
#
# compare-schema.sh -- how production's tables differ from a dev database's (which db/schema makes): every column,
# index and table option. Reads only. Prints nothing and exits 0 when they're the same; "<" is production, ">" is dev.
#
# The dev database is e2devdb, or E2_DEV_DB. Requires: awscli, jq, docker.
#
set -euo pipefail
REGION="${E2_REGION:-us-west-2}"
QUERY_FUNCTION="${E2_QUERY_FUNCTION:-e2-readonly-query}"
WORK="$(mktemp -d)"
trap 'rm -r "$WORK"' EXIT

OURS="table_schema = 'everything'"
COLUMNS="SELECT CONCAT_WS(' ', table_name, 'column', column_name, column_type, IF(is_nullable = 'YES', 'NULL', 'NOT NULL'),
  CONCAT('default ', QUOTE(column_default)), extra, collation_name) AS line FROM information_schema.columns WHERE $OURS LIMIT 20000"
INDEXES="SELECT CONCAT_WS(' ', table_name, IF(MAX(non_unique), 'index', 'unique'), index_name, MAX(index_type),
  GROUP_CONCAT(CONCAT(column_name, IFNULL(CONCAT('(', sub_part, ')'), '')) ORDER BY seq_in_index)) AS line
  FROM information_schema.statistics WHERE $OURS GROUP BY table_name, index_name LIMIT 20000"
TABLES="SELECT CONCAT_WS(' ', table_name, 'table', engine, table_collation) AS line FROM information_schema.tables WHERE $OURS LIMIT 20000"

for sql in "$COLUMNS" "$INDEXES" "$TABLES"; do
  jq -nc --arg sql "$sql" '{sql:$sql}' > "$WORK/payload.json"
  aws lambda invoke --function-name "$QUERY_FUNCTION" --region "$REGION" \
    --cli-binary-format raw-in-base64-out --payload "file://$WORK/payload.json" "$WORK/out.json" >/dev/null
  jq -er 'if has("rows") and (.truncated | not) then .rows[].line else error(.error // "no complete answer") end' "$WORK/out.json" >> "$WORK/production"
  docker exec -i "${E2_DEV_DB:-e2devdb}" mysql -N -r -u root information_schema <<<"$sql" >> "$WORK/dev"
done
diff <(LC_ALL=C sort "$WORK/production") <(LC_ALL=C sort "$WORK/dev")
