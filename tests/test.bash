#!/usr/bin/env bash
#
# test.bash - test script for argivo

# Framework utilities
# -----------------------

# Resolve a fixture path beneath the fixture directory
function fixture() {
    if (($# != 1)) || [[ -z "$1" ]]; then
        echo "error: fixture requires one relative path" >&2
        exit 2
    fi

    local resolved

    # Resolve the fixture path and ensure it exists
    if ! resolved="$(readlink -f -- "$TEST_FIXTURE_ROOT/$1")"; then
        echo "error: fixture does not exist: $1" >&2
        exit 2
    fi

    # Validate that the resolved fixture is within the fixture directory
    case "$resolved" in
        "$TEST_FIXTURE_ROOT"/*) ;;
        *)
            echo "error: fixture path escapes tests/fixtures: $1" >&2
            exit 2
        ;;
    esac

    # Validate that the resolved fixture is a file
    if [[ ! -f "$resolved" ]]; then
        echo "error: fixture is not a file: $1" >&2
        exit 2
    fi

    printf '%s\n' "$resolved"
}

# Command execution
# -----------------------

# Run Argivo against a fixture
function run_argivo() {
    if (($# == 0)); then
        echo "error: run_argivo requires a fixture path" >&2
        exit 2
    fi

    local fixture_path
    fixture_path="$(fixture "$1")" || return $?
    shift

    # Run Argivo using the Bats command runner
    # Run Argivo using the Bats command runner
    IFS= run --separate-stderr --keep-empty-lines \
        "$ARGIVO_TEST_BIN" "$fixture_path" "$@"

    #run --separate-stderr --keep-empty-lines \
    #    "$ARGIVO_TEST_BIN" "$fixture_path" "$@"
}

# Validate an Argivo fixture without executing it
function check_argivo() {
    if (($# != 1)); then
        echo "error: check_argivo requires one fixture path" >&2
        exit 2
    fi

    local fixture_path
    fixture_path="$(fixture "$1")" || return $?

    # Run Argivo in check mode using the Bats command runner
    #run --separate-stderr --keep-empty-lines \
    #    "$ARGIVO_TEST_BIN" --check "$fixture_path"

    # Run Argivo in check mode using the Bats command runner
    IFS= run --separate-stderr --keep-empty-lines \
        "$ARGIVO_TEST_BIN" --check "$fixture_path"
}

# Bats lifecycle hooks
# -----------------------

# Prepare the environment before each test
function setup() {
    set -o pipefail

    # Use the isolated temporary directory provided by Bats
    TEST_TMPDIR="$BATS_TEST_TMPDIR"
    export TEST_TMPDIR

    # Change to the isolated test directory
    cd -- "$TEST_TMPDIR"

    # Run the optional preparation hook
    if declare -F before_each >/dev/null; then
        before_each
    fi
}

# Clean up the environment after each test
function teardown() {
    # Run the optional cleanup hook
    if declare -F after_each >/dev/null; then
        cd -- "$TEST_TMPDIR" || return 1
        after_each
    fi
}

# Test runner
# -----------------------

# Resolve and export the Argivo executable under test
function _argivo_test::resolve_argivo() {
    local candidate="${ARGIVO_TEST_BIN:-argivo}"
    local resolved

    # Resolve the Argivo executable
    if ! resolved="$(command -v -- "$candidate" 2>/dev/null)"; then
        echo "error: Argivo executable not found: $candidate" >&2
        exit 2
    fi

    # Validate that the resolved executable is a file and is executable
    if [[ ! -f "$resolved" || ! -x "$resolved" ]]; then
        echo "error: Argivo command is not an executable file: $candidate" >&2
        exit 2
    fi

    # Export the resolved executable path for use in tests
    ARGIVO_TEST_BIN="$(cd -- "$(dirname -- "$resolved")" && pwd -P)/$(basename -- "$resolved")"

    export ARGIVO_TEST_BIN
}

# Resolve and validate a requested case file
function _argivo_test::select_case() {
    local requested="$1"
    local candidate

    case "$requested" in
        /*)
            candidate="$requested"
        ;;
        tests/*)
            candidate="$TEST_REPOSITORY_ROOT/$requested"
        ;;
        cases/*)
            candidate="$ARGIVO_TEST_ROOT/$requested"
        ;;
        *)
            candidate="$ARGIVO_TEST_ROOT/cases/$requested"
        ;;
    esac

    # Validate that the candidate case file exists
    if [[ ! -f "$candidate" ]]; then
        echo "error: unknown case file: $requested" >&2
        exit 2
    fi

    local resolved
    resolved="$(readlink -f -- "$candidate")"

    # Validate that the resolved file is within the cases directory
    case "$resolved" in
        "$ARGIVO_TEST_ROOT/cases/"*_test.bash)
            printf '%s\n' "$resolved"
        ;;
        *)
            echo "error: invalid case file: $requested" >&2
            exit 2
        ;;
    esac
}

# Configure and execute the selected tests using Bats
function _argivo_test::main() {
    set -Eeuo pipefail

    shopt -s nullglob

    # Framework paths
    # -----------------------

    # Absolute path to the tests directory
    # shellcheck disable=SC2155
    readonly ARGIVO_TEST_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"

    # Absolute path to the repository root
    # shellcheck disable=SC2155
    readonly TEST_REPOSITORY_ROOT="$(dirname -- "$ARGIVO_TEST_ROOT")"

    # Absolute path to the fixture directory
    readonly TEST_FIXTURE_ROOT="$ARGIVO_TEST_ROOT/fixtures"

    # Search paths for installed Bats libraries
    BATS_LIB_PATH="${BATS_LIB_PATH:-/usr/local/lib/bats:/usr/lib/bats}"

    # Export the framework paths for use in tests
    export ARGIVO_TEST_ROOT TEST_REPOSITORY_ROOT TEST_FIXTURE_ROOT
    export BATS_LIB_PATH

    # Validate the number of runner arguments
    if (($# > 2)); then
        echo "error: too many arguments" >&2
        exit 2
    fi

    # Check whether Bats is installed
    if ! command -v bats >/dev/null 2>&1; then
        echo "error: bats not found" >&2
        exit 2
    fi

    # Resolve the Argivo executable before running any test
    _argivo_test::resolve_argivo

    # Store the selected case files and Bats options
    local -a case_files=()
    local -a bats_options=(--formatter pretty)

    # Select the requested case file or discover all available cases
    if (($# >= 1)); then
        local case_file
        case_file="$(_argivo_test::select_case "$1")"
        case_files+=("$case_file")
    else
        case_files=("$ARGIVO_TEST_ROOT"/cases/*_test.bash)
    fi

    # Validate that at least one case file was found
    if ((${#case_files[@]} == 0)); then
        echo "error: no test case files found" >&2
        exit 2
    fi

    # Filter tests by function name
    if (($# == 2)); then
        if [[ ! "$2" =~ ^test_[a-zA-Z0-9_]+$ ]]; then
            echo "error: invalid test name: $2" >&2
            exit 2
        fi

        bats_options+=(--filter "^$2$")

        # Validate that the requested test exists
        local test_count
        test_count="$(bats --count --filter "^$2$" "${case_files[@]}")"

        if ((test_count == 0)); then
            echo "error: unknown test: $2" >&2
            exit 2
        fi
    fi

    # Print the version of Argivo under test
    printf 'Testing argivo (%s)\n\n' \
        "$("$ARGIVO_TEST_BIN" --version | cut -d ' ' -f 2)"

    # Preserve the original search path for nested test runs
    export ARGIVO_TEST_PATH="$PATH"

    # Execute the selected tests using Bats
    bats "${bats_options[@]}" "${case_files[@]}"
}

# Main entry point
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    _argivo_test::main "$@"
else
    # Require a compatible Bats version
    bats_require_minimum_version 1.14.0

    # Load the official Bats assertion libraries
    bats_load_library bats-support
    bats_load_library bats-assert
    bats_load_library bats-file
fi