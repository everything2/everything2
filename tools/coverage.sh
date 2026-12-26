#!/bin/bash
#
# Code Coverage Tool for Everything2
# Uses Devel::Cover to measure test coverage
#
# Usage:
#   ./tools/coverage.sh              # Run coverage and generate HTML report
#   ./tools/coverage.sh clean        # Clean coverage data
#   ./tools/coverage.sh report       # Generate report from existing data
#

set -e

SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
COVERAGE_DIR="$PROJECT_ROOT/coverage"
COVERAGE_DB="$COVERAGE_DIR/cover_db"

# Only the generated data. The summaries and badges in coverage/ are tracked files.
clean_coverage() {
    rm -rf "$COVERAGE_DB" "$COVERAGE_DIR/html" "$COVERAGE_DIR/react"
}

# Check if container is running
CONTAINER_NAME="e2devapp"
if ! docker ps --filter "name=$CONTAINER_NAME" --format "{{.Names}}" | grep -q "^$CONTAINER_NAME$"; then
    echo "Error: Container '$CONTAINER_NAME' is not running."
    echo "Start it with: ./docker/devbuild.sh"
    exit 1
fi

case "${1:-run}" in
    clean)
        echo "Cleaning coverage data..."
        clean_coverage
        echo "Coverage data cleaned."
        ;;

    report)
        if [ ! -d "$COVERAGE_DB" ]; then
            echo "Error: No coverage data found. Run coverage first."
            exit 1
        fi

        echo "Generating coverage report..."
        docker exec -w /var/everything $CONTAINER_NAME \
            bash -c "export PERL5LIB=/var/libraries/lib/perl5 && /var/libraries/bin/cover -report html -outputdir /var/everything/coverage/html -ignore_re '/var/libraries/' /var/everything/coverage/cover_db"

        echo ""
        echo "========================================="
        echo "Coverage report generated!"
        echo "Open: file://$COVERAGE_DIR/html/coverage.html"
        echo "========================================="
        ;;

    run|*)
        echo "Running tests with coverage..."
        echo "The Perl half measures the code in the container: run ./docker/devbuild.sh --skip-tests first."
        echo ""

        # Clean old coverage data
        clean_coverage
        mkdir -p "$COVERAGE_DIR"

        # Run React tests with coverage first
        echo "========================================="
        echo "Running React tests with coverage..."
        echo "========================================="
        npm test -- --coverage --watchAll=false
        echo ""

        # Create coverage directory in container
        docker exec $CONTAINER_NAME mkdir -p /var/everything/coverage

        # Run Perl tests with Devel::Cover
        echo "========================================="
        echo "Running Perl tests with coverage tracking..."
        echo "========================================="
        # `|| true` is critical: under Devel::Cover, t/run.pl may exit non-zero
        # even when tests pass (instrumentation warnings, etc.). Without it, set -e
        # kills this script before the docker cp below, leaving cover_db in the
        # container and 0% coverage on the host. Even if tests genuinely failed,
        # we still want the partial coverage data we DO have.
        docker exec -w /var/everything $CONTAINER_NAME \
            perl -I/var/libraries/lib/perl5 -I/var/everything/ecore -MDevel::Cover=-db,/var/everything/coverage/cover_db,-ignore,'^/var/everything/t/',-ignore,'^/var/libraries/',-silent,1 \
            t/run.pl || true

        # Copy coverage data back
        echo ""
        echo "Copying coverage data..."
        docker cp $CONTAINER_NAME:/var/everything/coverage/. "$COVERAGE_DIR/"

        # Generate HTML report
        echo ""
        echo "Generating HTML coverage report..."
        docker exec -w /var/everything $CONTAINER_NAME \
            bash -c "export PERL5LIB=/var/libraries/lib/perl5 && /var/libraries/bin/cover -report html -outputdir /var/everything/coverage/html -ignore_re '/var/libraries/' /var/everything/coverage/cover_db"

        # Copy HTML report
        docker cp $CONTAINER_NAME:/var/everything/coverage/html/. "$COVERAGE_DIR/html/"

        # Generate text summary
        echo ""
        echo "========================================="
        echo "Coverage Summary"
        echo "========================================="
        docker exec -w /var/everything $CONTAINER_NAME \
            bash -c "export PERL5LIB=/var/libraries/lib/perl5 && /var/libraries/bin/cover -report text -summary -ignore_re '/var/libraries/' /var/everything/coverage/cover_db"

        echo ""
        echo "========================================="
        echo "Full HTML report: file://$COVERAGE_DIR/html/coverage.html"
        echo "========================================="
        ;;
esac
