#!/bin/bash
#
# Run a command against one of the dev sites made by ./docker/devbuild.sh --slot N.
#
#   ./tools/slot.sh 2 npx playwright test tests/e2e/signin.spec.js
#   ./tools/slot.sh 2 docker exec e2devapp prove -I/var/libraries/lib/perl5 t/008_e2nodes.t
#   ./tools/slot.sh 2 ./tools/parallel-test.sh
#
# Slot 1 is the usual site, so "slot.sh 1 <command>" is just <command>.
set -e
slot="$1"
if ! [[ "$slot" =~ ^[1-9]$ ]] || [ $# -lt 2 ]; then
  sed -n '3,9s/^# \{0,1\}//p' "$0"
  exit 1
fi
shift
if [ "$slot" != 1 ]; then
  port=$((9080 + 100 * (slot - 1)))
  export E2_SLOT="$slot" E2_SLOT_SUFFIX="$slot"
  export E2_REAL_DOCKER="${E2_REAL_DOCKER:-$(command -v docker)}"
  export E2_BASE_URL="http://localhost:$port"
  export E2_URL="http://development.everything2.com:$port"
  export E2_TEST_OUTPUT_DIR="${E2_TEST_OUTPUT_DIR:-/tmp/e2-test-output$slot}"
  bin="$(dirname "$(readlink -f "$0")")/slot-bin"
  # Without it the command would run against slot 1
  [ -x "$bin/docker" ] || { echo "$bin/docker is not executable: chmod +x it" >&2; exit 1; }
  PATH="$bin:$PATH"
  export PATH
fi
exec "$@"
