#!/bin/bash
#
# Everything2 Development Build Script
#
# Usage:
#   ./docker/devbuild.sh           # Auto-detect: builds DB if needed, always builds app
#   ./docker/devbuild.sh --db-only # Build only database container
#   ./docker/devbuild.sh --app-only # Build only application container
#   ./docker/devbuild.sh --skip-tests # Build app but skip all tests (faster)
#   ./docker/devbuild.sh --coverage # Run full build with tests and code coverage
#   ./docker/devbuild.sh --clean   # Clean all containers, images, and network
#   ./docker/devbuild.sh --slot 2  # Any of the above, for a second (3rd...) site beside the first
#
# Slots: slot 1 (the default) is e2devapp + e2devdb on port 9080. Slot N is a separate app, database
# and network, e2devappN + e2devdbN on port 9080 + 100*(N-1), so slot 2 is http://localhost:9180.
# The code built is the directory you run this from, so a git worktree can have a slot of its own.
# Run tests and tools against a slot with ./tools/slot.sh N <command>.
#
# Build Dependencies:
# - Database Dockerfile uses 'FROM everything2/e2app', so e2app image is built first
# - App container requires database container to be running (connects to e2devdb)
#
# The script intelligently manages dependencies:
# - Database build automatically builds app image if needed
# - Database initialization is monitored via /etc/everything/dev_db_ready flag
# - Application container waits for database to be fully ready
# - Tests run automatically after successful app build
# - Use --clean to remove all development containers and start fresh

SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# The slot decides every name and port below, so it's read before the other options
SLOT="${E2_SLOT:-1}"
ARGS=()
while [[ $# -gt 0 ]]; do
  case $1 in
    --slot) SLOT="$2"; shift; shift ;;
    *) ARGS+=("$1"); shift ;;
  esac
done
set -- "${ARGS[@]}"
if ! [[ "$SLOT" =~ ^[1-9]$ ]]; then
  echo "--slot takes a number from 1 to 9"
  exit 1
fi
SUFFIX=""
HTTPS_PORT=443
if [ "$SLOT" != 1 ]; then
  SUFFIX="$SLOT"
  HTTPS_PORT=$((9443 + 100 * (SLOT - 1)))
fi
HTTP_PORT=$((9080 + 100 * (SLOT - 1)))
DB_PORT=$((9306 + 100 * (SLOT - 1)))
APP_NAME="e2devapp$SUFFIX"
DB_NAME="e2devdb$SUFFIX"
NET_NAME="e2-dev-net$SUFFIX"
APP_IMAGE="everything2/e2app$SUFFIX"
DB_IMAGE="everything2/e2db$SUFFIX"

LOG_FILE="/tmp/devbuild$SUFFIX.log"
LOCK_FILE="$PROJECT_ROOT/.devbuild$SUFFIX.lock"

# Initialize log file
echo "=== Everything2 Development Build - $(date) ===" | tee "$LOG_FILE"
echo "Logs are being captured to: $LOG_FILE" | tee -a "$LOG_FILE"
echo "" | tee -a "$LOG_FILE"

# Helper function to log and display
log_and_display() {
  tee -a "$LOG_FILE"
}

# Helper function to clean up lock file on exit
cleanup_lock() {
  if [ -f "$LOCK_FILE" ]; then
    LOCK_PID=$(cat "$LOCK_FILE" 2>/dev/null)
    if [ "$LOCK_PID" = "$$" ]; then
      rm -f "$LOCK_FILE"
    fi
  fi
}

# Set up trap to clean up lock file on exit
trap cleanup_lock EXIT INT TERM

# Check for existing build lock
if [ -f "$LOCK_FILE" ]; then
  LOCK_PID=$(cat "$LOCK_FILE")
  # Check if the process is still running
  if kill -0 "$LOCK_PID" 2>/dev/null; then
    echo "========================================="
    echo "ERROR: Build already in progress!"
    echo "========================================="
    echo "Another devbuild.sh is running (PID: $LOCK_PID)"
    echo ""
    echo "If this is an error (stale lock file), you can:"
    echo "  1. Wait for the other build to complete"
    echo "  2. Kill the other build: kill $LOCK_PID"
    echo "  3. Remove stale lock: rm $LOCK_FILE"
    echo ""
    exit 1
  else
    # Stale lock file - process not running
    echo "Removing stale lock file (PID $LOCK_PID no longer running)"
    rm -f "$LOCK_FILE"
  fi
fi

# Create lock file with current PID
echo $$ > "$LOCK_FILE"

# Parse command line arguments
BUILD_DB=false
BUILD_APP=false
FORCE_REBUILD=false
CLEAN_ONLY=false
SKIP_TESTS=false
RUN_COVERAGE=false

while [[ $# -gt 0 ]]; do
  case $1 in
    --db-only)
      BUILD_DB=true
      shift
      ;;
    --app-only)
      BUILD_APP=true
      shift
      ;;
    --force)
      FORCE_REBUILD=true
      shift
      ;;
    --clean)
      CLEAN_ONLY=true
      shift
      ;;
    --skip-tests)
      SKIP_TESTS=true
      shift
      ;;
    --coverage)
      RUN_COVERAGE=true
      shift
      ;;
    *)
      echo "Unknown option: $1"
      echo "Usage: $0 [--db-only] [--app-only] [--skip-tests] [--coverage] [--force] [--clean] [--slot N]"
      exit 1
      ;;
  esac
done

# Handle clean mode
if [ "$CLEAN_ONLY" = true ]; then
  echo "========================================="
  echo "Cleaning development environment..."
  echo "========================================="

  echo "Stopping containers..."
  docker container stop $APP_NAME 2>/dev/null
  docker container stop $DB_NAME 2>/dev/null

  echo "Removing containers..."
  docker rm $APP_NAME 2>/dev/null
  docker rm $DB_NAME 2>/dev/null

  echo "Removing images..."
  docker image rm $APP_IMAGE 2>/dev/null
  docker image rm $DB_IMAGE 2>/dev/null

  echo "Removing network..."
  docker network rm $NET_NAME 2>/dev/null

  # The cache is shared by every slot
  if [ "$SLOT" = 1 ]; then
    echo "Pruning Docker build cache..."
    docker builder prune --all --force
  fi

  echo ""
  echo "========================================="
  echo "Clean complete!"
  echo "========================================="
  exit 0
fi

# If no flags specified, build both (or auto-detect what's needed)
if [ "$BUILD_DB" = false ] && [ "$BUILD_APP" = false ]; then
  # Auto-detect mode: check if DB exists
  if ! docker ps --format '{{.Names}}' | grep -q "^$DB_NAME\$"; then
    BUILD_DB=true
  fi
  BUILD_APP=true
fi

# Create network if needed
docker network inspect $NET_NAME >/dev/null 2>&1 || docker network create $NET_NAME

# Function to build application image (needed by database)
build_app_image() {
  echo "========================================="
  echo "Building application image..."
  echo "========================================="
  docker image rm $APP_IMAGE 2>/dev/null
  # Read the Node version from the single source of truth (.nvmrc) so local dev == prod build.
  if ! docker build -t $APP_IMAGE --build-arg NODE_VERSION="$(cat .nvmrc)" --build-arg GIT_COMMIT="$(git rev-parse HEAD)" -f "$SCRIPT_DIR/e2app/Dockerfile" .; then
    echo ""
    echo "ERROR: Application image build failed!"
    exit 1
  fi
  echo ""
}

# Function to build and run application container
build_app_container() {
  echo "========================================="
  echo "Starting application container..."
  echo "========================================="
  docker container stop $APP_NAME 2>/dev/null
  docker rm $APP_NAME 2>/dev/null
  docker run -d --publish $HTTP_PORT:80 --publish $HTTPS_PORT:9443 --env E2_DOCKER=development --env E2_DBSERV=$DB_NAME --env E2_DEV_PORT=$HTTP_PORT --name=$APP_NAME --net=$NET_NAME $APP_IMAGE

  # Wait for container to be ready
  echo ""
  echo "Waiting for container to be ready..."
  sleep 3

  # Additional check: wait for Apache to respond.
  # A cold start loads every module, which can take
  # 60-90s on a 2-core dev container before Apache is responsive. 180s ceiling
  # leaves enough slack to surface a real startup failure without nuisance fails.
  echo "Verifying Apache is responding..."
  RETRY=0
  MAX_RETRIES=180
  until curl -sf "http://localhost:$HTTP_PORT/" > /dev/null 2>&1; do
    RETRY=$((RETRY + 1))
    if [ $RETRY -ge $MAX_RETRIES ]; then
      echo "ERROR: Apache did not start within ${MAX_RETRIES} seconds"
      exit 1
    fi
    sleep 1
    if [ $((RETRY % 10)) -eq 0 ]; then
      echo "  Still waiting... (attempt $RETRY/$MAX_RETRIES)"
    fi
  done
  echo "Apache is ready!"
  echo ""
}

# Function to build database (requires e2app image)
build_database() {
  # Database Dockerfile builds on the app image, so ensure app image exists
  if ! docker image inspect $APP_IMAGE >/dev/null 2>&1; then
    echo "Application image required for database build..."
    build_app_image
  fi

  echo "========================================="
  echo "Building database container..."
  echo "========================================="
  docker container stop $DB_NAME 2>/dev/null
  docker rm $DB_NAME 2>/dev/null
  docker image rm $DB_IMAGE 2>/dev/null
  if ! docker build -t $DB_IMAGE --build-arg APP_IMAGE=$APP_IMAGE -f "$SCRIPT_DIR/e2db/Dockerfile" .; then
    echo ""
    echo "ERROR: Database image build failed!"
    exit 1
  fi
  docker run -d --publish $DB_PORT:3306 --env E2_DOCKER=development --env E2_DBSERV=localhost --name=$DB_NAME --net=$NET_NAME $DB_IMAGE

  echo ""
  echo "Waiting for database to initialize (fixtures + seeds)..."

  # Wait for the dev_db_ready flag file to be created
  WAIT_TIME=0
  MAX_WAIT=300  # 5 minutes maximum
  while [ $WAIT_TIME -lt $MAX_WAIT ]; do
    if docker exec $DB_NAME sh -c 'test -f /etc/everything/dev_db_ready && echo "SELECT 1" | mysql --user=root' >/dev/null 2>&1; then
      echo "Database initialization complete!"
      break
    fi
    if [ "$(docker inspect -f '{{.State.Running}}' $DB_NAME 2>/dev/null)" != "true" ]; then
      echo "ERROR: The database could not be made. The end of its log:"
      docker logs --tail 15 $DB_NAME
      exit 1
    fi
    sleep 2
    WAIT_TIME=$((WAIT_TIME + 2))
    if [ $((WAIT_TIME % 10)) -eq 0 ]; then
      echo "  Still waiting... (${WAIT_TIME}s elapsed)"
    fi
  done

  if [ $WAIT_TIME -ge $MAX_WAIT ]; then
    echo "WARNING: Database initialization timeout after ${MAX_WAIT}s"
    echo "Proceeding anyway, but database may not be fully ready"
  fi
  echo ""
}

# Function to build application (image + container)
build_application() {
  build_app_image
  build_app_container
}

# Execute builds based on flags
# Note: Database build requires e2app image, so it will build app image if needed
if [ "$BUILD_DB" = true ]; then
  build_database
fi

if [ "$BUILD_APP" = true ]; then
  # Verify database container is running before starting app container
  if ! docker ps --format '{{.Names}}' | grep -q "^$DB_NAME\$"; then
    echo "ERROR: Database container is required but not running."
    echo "The app container needs the database to connect to."
    echo "Run './docker/devbuild.sh' without flags to build both."
    exit 1
  fi

  build_application

  # Run all tests in parallel (smoke + perl + react + ESLint)
  if [ "$SKIP_TESTS" = false ]; then
    echo "========================================="
    echo "Running test suite..."
    echo "========================================="

    # Ensure output is not buffered
    stdbuf -o0 -e0 "$SCRIPT_DIR/../tools/slot.sh" "$SLOT" ./tools/parallel-test.sh
    TEST_EXIT=$?

    if [ $TEST_EXIT -ne 0 ]; then
      echo ""
      echo "========================================="
      echo "TESTS FAILED"
      echo "========================================="
      echo "Build completed but tests failed."
      echo "See output above for details."
      echo ""
      echo "To re-run tests: ./tools/parallel-test.sh"
      exit 1
    fi

    # Generate coverage reports and badges if --coverage flag provided
    if [ "$RUN_COVERAGE" = true ]; then
      echo ""
      echo "========================================="
      echo "Generating coverage reports..."
      echo "========================================="

      # Clean previous coverage data first
      $SCRIPT_DIR/../tools/coverage.sh clean 2>&1 | log_and_display

      # Run coverage analysis
      $SCRIPT_DIR/../tools/coverage.sh 2>&1 | log_and_display

      # Generate coverage badges
      $SCRIPT_DIR/../tools/generate-coverage-badges.sh 2>&1 | log_and_display
    fi
  else
    echo ""
    echo "========================================="
    echo "Skipping tests (--skip-tests flag provided)"
    echo "========================================="
  fi
fi

echo ""
echo "========================================="
echo "Build complete!"
if [ "$BUILD_DB" = true ]; then
  echo "Database available at: localhost:$DB_PORT"
fi
if [ "$BUILD_APP" = true ]; then
  echo "Application available at: http://localhost:$HTTP_PORT"
fi
echo "========================================="
