#!/usr/bin/env bash
#
# coverage.bash - code coverage runner for argivo

set -Eeuo pipefail

# Framework paths
# -----------------------

# Absolute path to the functional-test directory
# shellcheck disable=SC2155
readonly ARGIVO_TEST_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"

# Resolve the shared report directory configured by the maintainer
if [[ -z "${ARGIVO_REPORTS_ROOT:-}" ]]; then
    echo "error: ARGIVO_REPORTS_ROOT is not defined" >&2
    exit 1
fi

readonly ARGIVO_REPORTS_ROOT

# Absolute path to the coverage report directory
export ARGIVO_COVERAGE_ROOT="${ARGIVO_REPORTS_ROOT%/}/coverage"
readonly ARGIVO_COVERAGE_ROOT

# Check that Bashcov is installed
if ! command -v bashcov >/dev/null 2>&1; then
    echo "error: bashcov is not installed" >&2
    exit 1
fi

# Check that the coverage configuration exists
if [[ ! -f "$ARGIVO_TEST_ROOT/.simplecov" ]]; then
    echo "error: coverage configuration not found" >&2
    exit 1
fi

# Change the working directory to load the coverage configuration
cd -- "$ARGIVO_TEST_ROOT"

# Remove previous coverage results to prevent merging
rm -f -- "$ARGIVO_COVERAGE_ROOT/.resultset.json"

# Run the test framework and filter unnecessary coverage output
bashcov --command-name "Argivo Test Framework" \
    -- "$ARGIVO_TEST_ROOT/test.bash" "$@" 2>&1 | \
    sed \
        -e '/^bashcov: warning: .*\/fixtures\//d' \
        -e '/^bashcov: warning: \. was executed but has been deleted/d' \
        -e '/^bashcov: warning: environment was executed but has been deleted/d' \
        -e '/^bashcov: warning: .*\/bats-run-.*\.src was executed but has been deleted/d' \
        -e '/^Run completed using bashcov/d' \
        -e '/^Coverage report generated for/d'
