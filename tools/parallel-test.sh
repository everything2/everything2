#!/bin/bash
#
# Parallel Test Runner
# Runs smoke tests → perl tests, react tests and ESLint side by side
#
# Usage: ./tools/parallel-test.sh

# Don't use set -e because we want to display results even when tests fail
# Instead, we'll explicitly check exit codes and exit with appropriate code at the end

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color
BOLD='\033[1m'

# Full output of each suite. Kept after the run (each run overwrites the last), so a failure
# can always be read in full: the summary below is only an extract.
OUTPUT_DIR="${E2_TEST_OUTPUT_DIR:-/tmp/e2-test-output}"
mkdir -p "$OUTPUT_DIR"
PERL_OUTPUT="$OUTPUT_DIR/perl.log"
REACT_OUTPUT="$OUTPUT_DIR/react.log"
LINT_OUTPUT="$OUTPUT_DIR/lint.log"
: > "$PERL_OUTPUT"
: > "$REACT_OUTPUT"
: > "$LINT_OUTPUT"

# Function to run perl tests (smoke + unit)
run_perl_tests() {
  {
    echo "=== Running Smoke Tests ==="
    ./tools/smoke-test.rb 2>&1
    SMOKE_EXIT=$?
    if [ $SMOKE_EXIT -eq 0 ]; then
      echo -e "${GREEN}✓ Smoke tests passed${NC}"
    else
      echo -e "${RED}✗ Smoke tests failed${NC}"
      exit 1
    fi

    echo ""
    echo "=== Running Perl Unit Tests ==="
    # Run timeout INSIDE container to avoid exit code propagation issues
    # between timeout -> docker exec -> perl boundaries.
    # 600s ceiling: full suite (94 files, 3527 tests) runs ~230s on a 2-core dev container;
    # 600s leaves ~2.5x headroom for slower laptops and future test growth.
    docker exec e2devapp timeout 600 perl -I /var/everything/ecore -I /var/libraries/lib/perl5 /var/everything/t/run.pl 2>&1
    PERL_TEST_EXIT=$?
    if [ $PERL_TEST_EXIT -eq 0 ]; then
      echo -e "${GREEN}✓ Perl tests passed${NC}"
    elif [ $PERL_TEST_EXIT -eq 124 ]; then
      echo -e "${RED}✗ Perl tests timed out${NC}"
      exit 1
    else
      echo -e "${RED}✗ Perl tests failed (check serial test section above for failures)${NC}"
      exit 1
    fi
  } > "$PERL_OUTPUT" 2>&1
}

# Function to run react tests
run_react_tests() {
  {
    echo "=== Running React Tests ==="
    npm test -- --passWithNoTests 2>&1
    REACT_EXIT=$?
    if [ $REACT_EXIT -eq 0 ]; then
      echo -e "${GREEN}✓ React tests passed${NC}"
    else
      echo -e "${RED}✗ React tests failed${NC}"
      exit 1
    fi
  } > "$REACT_OUTPUT" 2>&1
}

# Function to run ESLint. --quiet leaves out the warnings: only errors fail the run (#4611)
run_lint() {
  {
    echo "=== Running ESLint ==="
    if [ ! -x node_modules/.bin/eslint ]; then
      echo "ESLint isn't installed here. Run: npm install"
      exit 1
    fi
    npm run lint -- --quiet || exit 1
  } > "$LINT_OUTPUT" 2>&1
}

# Print header
echo -e "${BOLD}${BLUE}╔════════════════════════════════════════════════════════════╗${NC}"
echo -e "${BOLD}${BLUE}║     Everything2 Parallel Test Runner                       ║${NC}"
echo -e "${BOLD}${BLUE}╚════════════════════════════════════════════════════════════╝${NC}"
echo ""
echo -e "${YELLOW}Running Perl and React tests and ESLint in parallel...${NC}"
echo ""

# Run everything in background
run_perl_tests &
PERL_PID=$!

run_react_tests &
REACT_PID=$!

run_lint &
LINT_PID=$!

# Detect if we're in an interactive terminal
# VS Code embedded terminal and CI environments don't support fancy spinners
INTERACTIVE=true
if [ ! -t 1 ] || [ "$TERM" = "dumb" ] || [ -n "$CI" ] || [ -n "$VSCODE_PID" ]; then
  INTERACTIVE=false
fi

if [ "$INTERACTIVE" = true ]; then
  # Monitor progress with rotating indicator
  spin() {
    local pid=$1
    local delay=0.1
    local spinstr='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'
    while kill -0 $pid 2>/dev/null; do
      local temp=${spinstr#?}
      printf " [%c]  " "$spinstr"
      spinstr=$temp${spinstr%"$temp"}
      sleep $delay
      printf "\b\b\b\b\b\b"
    done
    printf "    \b\b\b\b"
  }

  echo -ne "${BLUE}Perl/Smoke:${NC} "
  spin $PERL_PID &
  PERL_SPIN_PID=$!

  echo -ne "  ${BLUE}React:${NC} "
  spin $REACT_PID &
  REACT_SPIN_PID=$!

  echo -ne "  ${BLUE}Lint:${NC} "
  spin $LINT_PID &
  LINT_SPIN_PID=$!

  # Wait for all of them to complete
  wait $PERL_PID
  PERL_EXIT=$?
  kill $PERL_SPIN_PID 2>/dev/null || true

  wait $REACT_PID
  REACT_EXIT=$?
  kill $REACT_SPIN_PID 2>/dev/null || true

  wait $LINT_PID
  LINT_EXIT=$?
  kill $LINT_SPIN_PID 2>/dev/null || true

  echo ""
  echo ""
else
  # Simple progress for non-interactive terminals
  echo -e "${BLUE}Perl/Smoke:${NC} Running..."
  echo -e "${BLUE}React:${NC} Running..."
  echo -e "${BLUE}Lint:${NC} Running..."
  echo ""

  # Wait for all of them and capture exit codes
  wait $PERL_PID
  PERL_EXIT=$?

  wait $REACT_PID
  REACT_EXIT=$?

  wait $LINT_PID
  LINT_EXIT=$?

  echo ""
fi

# Display results side-by-side
echo -e "${BOLD}═══════════════════════════ Results ═══════════════════════════${NC}"
echo ""

# Perl tests result
echo -e "${BOLD}${BLUE}Perl Tests (Smoke + Unit):${NC}"
if [ $PERL_EXIT -eq 0 ]; then
  echo -e "${GREEN}✓ PASSED${NC}"
  # Show summary only
  grep -E "(Running tests with|Running.*tests|Result: PASS|All tests successful)" "$PERL_OUTPUT" || tail -20 "$PERL_OUTPUT"
else
  echo -e "${RED}✗ FAILED${NC}"
  echo ""
  # t/run.pl runs a serial section and then a parallel one, so a failure in the serial
  # section scrolls far above the end of the output. Pull the failures out of the whole log.
  # Test files that didn't pass (TAP::Harness prints "<file> ..... ok" for the ones that did):
  FAILED_FILES=$(grep -E '\.t \.+ ' "$PERL_OUTPUT" | grep -vE '\.t \.+ (ok|skipped)' )
  if [ -n "$FAILED_FILES" ]; then
    echo -e "${YELLOW}Failed test files:${NC}"
    echo "$FAILED_FILES" | head -30
    echo ""
  fi
  # Each section's "Test Summary Report" (names the failed subtests per file):
  SUMMARY=$(awk '/^Test Summary Report/{p=1} p{print} /^Files=/{p=0}' "$PERL_OUTPUT")
  if [ -n "$SUMMARY" ]; then
    echo -e "${YELLOW}Test summary report:${NC}"
    echo "$SUMMARY" | head -40
    echo ""
  fi
  if grep -qE '^\s*#\s+Failed test' "$PERL_OUTPUT"; then
    echo -e "${YELLOW}Failed assertions:${NC}"
    grep -E '^\s*#\s+(Failed test|at |got:|expected:)' "$PERL_OUTPUT" | head -40
    echo ""
  fi
  if grep -q "Smoke tests failed" "$PERL_OUTPUT"; then
    echo -e "${YELLOW}Smoke test failures:${NC}"
    grep -B5 -A5 "ERROR\|FAILED" "$PERL_OUTPUT" | head -40
    echo ""
  fi
  echo -e "${YELLOW}Last 15 lines of output:${NC}"
  tail -15 "$PERL_OUTPUT"
fi

echo ""
echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

# React tests result
echo -e "${BOLD}${BLUE}React Tests:${NC}"
if [ $REACT_EXIT -eq 0 ]; then
  echo -e "${GREEN}✓ PASSED${NC}"
  # Show summary only
  grep -E "(Test Suites:|Tests:|Time:)" "$REACT_OUTPUT" || tail -10 "$REACT_OUTPUT"
else
  echo -e "${RED}✗ FAILED${NC}"
  echo ""
  # Show specific failures
  if grep -q "FAIL" "$REACT_OUTPUT"; then
    echo -e "${YELLOW}Failed test suites:${NC}"
    grep -E "FAIL " "$REACT_OUTPUT" | head -20
    echo ""
    echo -e "${YELLOW}Test failure details:${NC}"
    grep -A3 "●" "$REACT_OUTPUT" | head -40
    echo ""
  fi
  echo -e "${YELLOW}Test summary:${NC}"
  grep -E "(Test Suites:|Tests:|Snapshots:|Time:)" "$REACT_OUTPUT" || tail -20 "$REACT_OUTPUT"
fi

echo ""
echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

# ESLint result
echo -e "${BOLD}${BLUE}ESLint:${NC}"
if [ $LINT_EXIT -eq 0 ]; then
  echo -e "${GREEN}✓ PASSED${NC}"
else
  echo -e "${RED}✗ FAILED${NC}"
  echo ""
  head -60 "$LINT_OUTPUT"
fi

echo ""
echo -e "${BOLD}═══════════════════════════════════════════════════════════════${NC}"
echo ""

# Exit with failure if any failed
if [ $PERL_EXIT -ne 0 ] || [ $REACT_EXIT -ne 0 ] || [ $LINT_EXIT -ne 0 ]; then
  echo -e "${RED}${BOLD}Build Failed${NC}"
  echo ""
  echo "For full output:"
  echo "  Perl:  cat $PERL_OUTPUT"
  echo "  React: cat $REACT_OUTPUT"
  echo "  Lint:  cat $LINT_OUTPUT"
  exit 1
else
  echo -e "${GREEN}${BOLD}✓ All Tests Passed!${NC}"
  echo "Full output: $PERL_OUTPUT, $REACT_OUTPUT, $LINT_OUTPUT"
  exit 0
fi
