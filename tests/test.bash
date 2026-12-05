#!/usr/bin/env bash
#
# test.bash - test script for argivo

set -Eeuo pipefail

# Framework paths
# -----------------------

# Absolute path to this test runner
# shellcheck disable=SC2155
readonly TEST_RUNNER="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)/$(basename -- "${BASH_SOURCE[0]}")"

# Absolute path to the tests directory
# shellcheck disable=SC2155
readonly TEST_ROOT="$(dirname -- "$TEST_RUNNER")"

# Absolute path to the repository root
# shellcheck disable=SC2155
readonly TEST_REPOSITORY_ROOT="$(dirname -- "$TEST_ROOT")"

# Absolute path to the fixture directory
# shellcheck disable=SC2155
readonly TEST_FIXTURE_ROOT="$TEST_ROOT/fixtures"

# Current test context
# -----------------------

# Exit status of the last captured command
TEST_STATUS=0

# File containing standard output from the last captured command
TEST_STDOUT_FILE=""

# File containing standard error from the last captured command
TEST_STDERR_FILE=""

# Temporary working directory for the current test
TEST_TMPDIR=""

# Test Suite
# -----------------------

# Name declared by the current test case
_TEST_SUITE=""

# Number of suite declarations loaded from the current case file
_TEST_SUITE_COUNT=0

# Temporary directory containing runner report files
_TEST_REPORT_ROOT=""

# Whether the current test has captured a command result
_TEST_HAS_RESULT=0

# Report a framework error and stop the runner
function _argivo_test::framework_error() {
    printf 'error: %s\n' "$*" >&2
    exit 2
}

# Print the runner usage and stop with a usage error
function _argivo_test::usage() {
    echo "Usage: bash tests/test.bash [CASE_FILE [TEST_NAME]]" >&2
    echo "" >&2
    echo "Run all test cases, one case file, or one test from a case file " >&2
    exit 2
}

# Declare the readable name of a test case
function suite() {
    # Validate that the suite name is a single non-empty string
    if (($# != 1)) || [[ -z "$1" ]]; then
        _argivo_test::framework_error 'suite requires one non-empty name'
    fi

    # Validate that the suite name does not contain tabs or newlines
    if [[ "$1" == *$'\n'* || "$1" == *$'\t'* ]]; then
        _argivo_test::framework_error 'suite names must not contain tabs or newlines'
    fi

    # Prepare test suite and update the suite count
    _TEST_SUITE="$1"
    ((_TEST_SUITE_COUNT += 1))
}

# Check that a helper is running inside a test process
function _argivo_test::require_test_context() {
    # Validate that the helper is running inside a test process
    if [[ -z "${TEST_TMPDIR:-}" || ! -d "$TEST_TMPDIR" ]]; then
        _argivo_test::framework_error "$1 may only be used while a test is running"
    fi
}

# Resolve a fixture path beneath the fixture directory
function fixture() {
    # Validate that a single relative path is provided
    if (($# != 1)) || [[ -z "$1" ]]; then
        _argivo_test::framework_error 'fixture requires one relative path'
    fi

    local resolved

    # Resolve the fixture path and ensure it exists
    resolved="$(readlink -f -- "$TEST_FIXTURE_ROOT/$1")" || \
        _argivo_test::framework_error "fixture does not exist: $1"

    # Validate that the resolved fixture is within the fixture directory
    case "$resolved" in
        "$TEST_FIXTURE_ROOT"/*) ;;
        *) _argivo_test::framework_error "fixture path escapes tests/fixtures: $1" ;;
    esac

    # Validate that the resolved fixture is a file
    if [[ ! -f "$resolved" ]]; then
        _argivo_test::framework_error "fixture is not a file: $1"
    fi

    # Print the resolved fixture path
    printf '%s\n' "$resolved"
}

# Run a command and capture its status and output streams
function run() {
    # Validate that at least one command is provided
    if (($# == 0)); then
        _argivo_test::framework_error 'run requires a command'
    fi

    # Validate that the runner has a test context
    _argivo_test::require_test_context run

    # Prepare fresh files for the captured output streams
    TEST_STDOUT_FILE="$TEST_TMPDIR/stdout"
    TEST_STDERR_FILE="$TEST_TMPDIR/stderr"
    : >"$TEST_STDOUT_FILE"
    : >"$TEST_STDERR_FILE"

    # Run the command in a subshell and capture each output stream separately
    set +e; ("$@") >"$TEST_STDOUT_FILE" 2>"$TEST_STDERR_FILE"
    TEST_STATUS=$?

    # Restore error handling and mark the captured result as available
    set -e; _TEST_HAS_RESULT=1
}

# Run Argivo against a fixture
function run_argivo() {
    # Validate that at least one fixture path is provided
    if (($# == 0)); then
        _argivo_test::framework_error 'run_argivo requires a fixture path'
    fi

    # Find the fixture path to run Argivo
    local fixture_path
    fixture_path="$(fixture "$1")"
    shift

    # Run Argivo with the fixture path and any additional arguments
    run "$ARGIVO_TEST_BIN" "$fixture_path" "$@"
}

# Validate an Argivo fixture without executing it
function check_argivo() {
    # Validate that exactly one fixture path is provided
    if (($# != 1)); then
        _argivo_test::framework_error 'check_argivo requires one fixture path'
    fi

    # Find the fixture path to check
    local fixture_path
    fixture_path="$(fixture "$1")"

    # Run Argivo in check mode against the fixture
    run "$ARGIVO_TEST_BIN" --check "$fixture_path"
}

# Check that a command result is available for assertions
function _argivo_test::require_result() {
    # Validate that the command result is available for assertions
    if [[ -z "${TEST_STDOUT_FILE:-}" || -z "${TEST_STDERR_FILE:-}" || \
          ! -f "$TEST_STDOUT_FILE" || ! -f "$TEST_STDERR_FILE" ]]; then
        fail "$1 requires run, run_argivo, or check_argivo first"
    fi
}

# Print a labelled scalar value for a failed assertion
function _argivo_test::print_value() {
    local label="$1"
    local value="$2"

    # Print the label and value with indentation for readability
    printf '%s:\n' "$label" >&2
    printf '       | %s\n' "$value" >&2
}

# Print a labelled captured file for a failed test
function _argivo_test::print_file() {
    local label="$1"
    local path="$2"

    printf '%s:\n' "$label" >&2

    # Print the contents of the file with indentation for readability
    if [[ ! -s "$path" ]]; then
        printf '       | <empty>\n' >&2
        return
    fi

    sed 's/^/       | /' "$path" >&2

    # Ensure that the last line of the output ends
    # with a newline for proper formatting
    if [[ -n "$(tail -c 1 -- "$path")" ]]; then
        printf '\n' >&2
    fi
}

# Fail the current test with a custom message
function fail() {
    # Validate that exactly one message is provided for the failure
    if (($# != 1)); then
        _argivo_test::framework_error 'fail requires one message'
    fi

    printf '%s\n' "$1" >&2
    return 1
}

# Assert the status of the last captured command
function assert_status() {
    # Validate that exactly one expected status is provided
    if (($# != 1)); then
        _argivo_test::framework_error 'assert_status requires one expected status'
    fi

    # Validate that the expected status is a non-negative integer
    _argivo_test::require_result assert_status

    # Compare the actual status with the expected status
    if [[ "$TEST_STATUS" != "$1" ]]; then
        printf 'expected status: %s\n' "$1" >&2
        printf 'actual status:   %s\n' "$TEST_STATUS" >&2
        return 1
    fi
}

# Compare one captured output stream with an exact value
function _argivo_test::assert_stream() {
    local stream="$1"
    local path="$2"

    local expected="$3"
    local expected_file="$TEST_TMPDIR/expected-$stream"

    printf '%s' "$expected" >"$expected_file"

    # Compare the actual output stream with the expected value
    if ! cmp -s -- "$expected_file" "$path"; then
        _argivo_test::print_value "expected $stream" "$expected"
        return 1
    fi
}

# Assert the exact standard output of the last command
function assert_stdout() {
    # Validate that exactly one expected value is provided
    if (($# != 1)); then
        _argivo_test::framework_error 'assert_stdout requires one expected value'
    fi

    # Validate that the last command has produced a result for assertion
    _argivo_test::require_result assert_stdout
    _argivo_test::assert_stream stdout "$TEST_STDOUT_FILE" "$1"
}

# Assert the exact standard error of the last command
function assert_stderr() {
    # Validate that exactly one expected value is provided
    if (($# != 1)); then
        _argivo_test::framework_error 'assert_stderr requires one expected value'
    fi

    # Validate that the last command has produced a result for assertion
    _argivo_test::require_result assert_stderr

    # Compare the actual standard error with the expected value
    _argivo_test::assert_stream stderr "$TEST_STDERR_FILE" "$1"
}

# Assert that the last command produced no standard output
function assert_stdout_empty() {
    # Validate that no arguments are provided for the assertion
    if (($# != 0)); then
        _argivo_test::framework_error 'assert_stdout_empty takes no arguments'
    fi

    # Validate that the last command has produced a result for assertion
    _argivo_test::require_result assert_stdout_empty

    # Check if the standard output file is non-empty
    if [[ -s "$TEST_STDOUT_FILE" ]]; then
        _argivo_test::print_value 'expected stdout' '<empty>'
        return 1
    fi
}

# Assert that the last command produced no standard error
function assert_stderr_empty() {
    # Validate that no arguments are provided for the assertion
    if (($# != 0)); then
        _argivo_test::framework_error 'assert_stderr_empty takes no arguments'
    fi

    # Validate that the last command has produced a result for assertion
    _argivo_test::require_result assert_stderr_empty

    # Check if the standard error file is non-empty
    if [[ -s "$TEST_STDERR_FILE" ]]; then
        _argivo_test::print_value 'expected stderr' '<empty>'
        return 1
    fi
}

# Check that one captured output stream contains a literal fragment
function _argivo_test::assert_stream_contains() {
    local stream="$1"
    local path="$2"
    local fragment="$3"

    # Check if the output stream contains the specified fragment
    if ! grep -Fq -- "$fragment" "$path"; then
        _argivo_test::print_value "$stream containing" "$fragment"
        return 1
    fi
}

# Assert that standard output contains a literal fragment
function assert_stdout_contains() {
    # Validate that exactly one fragment is provided for the assertion
    if (($# != 1)); then
        _argivo_test::framework_error 'assert_stdout_contains requires one fragment'
    fi

    # Validate that the last command has produced a result for assertion
    _argivo_test::require_result assert_stdout_contains

    # Check if the standard output contains the specified fragment
    _argivo_test::assert_stream_contains stdout "$TEST_STDOUT_FILE" "$1"
}

# Assert that standard error contains a literal fragment
function assert_stderr_contains() {
    # Validate that exactly one fragment is provided for the assertion
    if (($# != 1)); then
        _argivo_test::framework_error 'assert_stderr_contains requires one fragment'
    fi

    # Validate that the last command has produced a result for assertion
    _argivo_test::require_result assert_stderr_contains

    # Check if the standard error contains the specified fragment
    _argivo_test::assert_stream_contains stderr "$TEST_STDERR_FILE" "$1"
}

# Assert that a filesystem path exists
function assert_file_exists() {
    # Validate that exactly one path is provided for the assertion
    if (($# != 1)); then
        _argivo_test::framework_error 'assert_file_exists requires one path'
    fi

    # Check if the specified path exists
    if [[ ! -e "$1" ]]; then
        fail "expected file to exist: $1"
    fi
}

# Assert that a filesystem path does not exist
function assert_file_not_exists() {
    # Validate that exactly one path is provided for the assertion
    if (($# != 1)); then
        _argivo_test::framework_error 'assert_file_not_exists requires one path'
    fi

    # Check if the specified path exists
    if [[ -e "$1" ]]; then
        fail "expected file not to exist: $1"
    fi
}

# Validate the declarations loaded from a case file
function _argivo_test::validate_case() {
    local case_file="$1"

    # Validate that the case file has declared exactly one suite name
    if ((_TEST_SUITE_COUNT != 1)); then
        _argivo_test::framework_error "case must declare exactly one suite: $case_file"
    fi
}

# Discover the suite name and test functions in a case file
function _argivo_test::discover_case() {
    local case_file="$1"

    # shellcheck source=/dev/null
    source "$case_file"
    _argivo_test::validate_case "$case_file"

    # Print the suite name and test functions in a stable order
    printf 'suite\t%s\n' "$_TEST_SUITE"

    local test_name

    # List the test functions in a stable order
    while IFS= read -r test_name; do
        printf 'test\t%s\n' "$test_name"
    done < <(compgen -A function test_ | LC_ALL=C sort)
}

# Run the final hook, report captured output, and remove test data
function _argivo_test::cleanup_test() {
    local status=$?
    local hook_status=0

    trap - EXIT
    set +e

    # Run the after_each hook if it is defined
    if declare -F after_each >/dev/null; then
        cd -- "$TEST_TMPDIR" || status=1

        after_each
        hook_status=$?

        # If the test passed but the after_each hook failed, propagate the hook's failure
        if ((status == 0 && hook_status != 0)); then
            status=$hook_status
        fi
    fi

    # Report captured output if the test failed and output is available
    if ((status != 0 && _TEST_HAS_RESULT != 0)); then
        _argivo_test::print_file 'captured stdout' "$TEST_STDOUT_FILE"
        _argivo_test::print_file 'captured stderr' "$TEST_STDERR_FILE"
    fi

    # Remove the temporary test directory if it exists and is not the root directory
    if [[ -n "$TEST_TMPDIR" && -d "$TEST_TMPDIR" && "$TEST_TMPDIR" != "/" ]]; then
        rm -rf -- "$TEST_TMPDIR"
    fi

    exit "$status"
}

# Run one test function in an isolated temporary directory
function _argivo_test::run_one() {
    local case_file="$1"
    local test_name="$2"

    # shellcheck source=/dev/null
    source "$case_file"
    _argivo_test::validate_case "$case_file"

    # Validate that the requested test function exists and is named correctly
    if [[ "$test_name" != test_* ]] || ! declare -F "$test_name" >/dev/null; then
        _argivo_test::framework_error "unknown test in $case_file: $test_name"
    fi

    # Create a temporary directory for the test and ensure cleanup on exit
    TEST_TMPDIR="$(mktemp -d "${TMPDIR:-/tmp}/argivo-test.XXXXXXXX")" || \
        _argivo_test::framework_error 'could not create a temporary directory'

    # Prepare files for capturing the command result and output streams
    TEST_STDOUT_FILE="$TEST_TMPDIR/stdout"
    TEST_STDERR_FILE="$TEST_TMPDIR/stderr"

    # Ensure that the temporary directory and output files are cleaned up on exit
    export TEST_TMPDIR TEST_STDOUT_FILE TEST_STDERR_FILE
    trap _argivo_test::cleanup_test EXIT
    cd -- "$TEST_TMPDIR"

    # Run the before_each hook if it is defined
    if declare -F before_each >/dev/null; then
        before_each
    fi

    # Run the requested test function and capture its exit status
    "$test_name"
}

# Resolve and export the Argivo executable under test
function _argivo_test::resolve_argivo() {
    local candidate="${ARGIVO_TEST_BIN:-argivo}"
    local resolved

    resolved="$(command -v -- "$candidate" 2>/dev/null)" || \
        _argivo_test::framework_error "Argivo executable not found: $candidate"

    # Validate that the resolved Argivo executable is a file and is executable
    if [[ ! -f "$resolved" || ! -x "$resolved" ]]; then
        _argivo_test::framework_error "Argivo command is not an executable file: $candidate"
    fi

    # Export the resolved Argivo executable path for use in tests
    ARGIVO_TEST_BIN="$(cd -- "$(dirname -- "$resolved")" && pwd -P)/$(basename -- "$resolved")"
    export ARGIVO_TEST_BIN TEST_REPOSITORY_ROOT TEST_ROOT TEST_FIXTURE_ROOT
}

# List case files in a stable order
function _argivo_test::find_cases() {
    find "$TEST_ROOT/cases" -maxdepth 1 -type f -name '*_test.bash' -print 2>/dev/null | LC_ALL=C sort
}

# Resolve and validate a requested case file
function _argivo_test::select_case() {
    local requested="$1"
    local candidate

    # Use an absolute path without changing its base
    if [[ "$requested" == /* ]]; then
        candidate="$requested"

    # Resolve a tests/ path from the repository root
    elif [[ "$requested" == tests/* ]]; then
        candidate="$TEST_REPOSITORY_ROOT/$requested"

    # Resolve a cases/ path from the tests directory
    elif [[ "$requested" == cases/* ]]; then
        candidate="$TEST_ROOT/$requested"

    # Treat any other value as relative to tests/cases
    else
        candidate="$TEST_ROOT/cases/$requested"
    fi

    # Validate that the candidate case file exists
    if [[ ! -f "$candidate" ]]; then
        _argivo_test::framework_error "unknown case file: $requested"
    fi

    local resolved
    resolved="$(cd -- "$(dirname -- "$candidate")" && pwd -P)/$(basename -- "$candidate")"

    # Validate that the resolved case file is within the tests/cases directory
    case "$resolved" in
        "$TEST_ROOT/cases/"*_test.bash) printf '%s\n' "$resolved" ;;
        *) _argivo_test::framework_error "unknown case file: $requested" ;;
    esac
}

# Remove temporary runner report files
function _argivo_test::cleanup_report() {
    # Remove the temporary report directory if it exists and is not the root directory
    if [[ -n "$_TEST_REPORT_ROOT" && -d "$_TEST_REPORT_ROOT" && "$_TEST_REPORT_ROOT" != "/" ]]; then
        rm -rf -- "$_TEST_REPORT_ROOT"
    fi
}

# Convert an interruption signal into the requested exit status
function _argivo_test::on_signal() {
    exit "$1"
}

# Discover, execute, and report the selected tests
function _argivo_test::run_suite() {
    # Validate that the runner received at most a case file and a test name
    if (($# > 2)); then
        _argivo_test::usage
    fi

    # Resolve the Argivo executable before loading any test cases
    _argivo_test::resolve_argivo

    # Print the version of Argivo under test
    printf 'Testing argivo (%s)\n' \
        "$("$ARGIVO_TEST_BIN" --version | cut -d ' ' -f 2)"

    # Store the case files selected for this run
    local -a case_files=()

    # Run only the explicitly requested case file
    if (($# >= 1)); then
        case_files+=("$(_argivo_test::select_case "$1")")

    # Discover every available case file when no filter was provided
    else
        mapfile -t case_files < <(_argivo_test::find_cases)
    fi

    # Validate that at least one case file was found for execution
    if ((${#case_files[@]} == 0)); then
        _argivo_test::framework_error 'no test case files found under tests/cases'
    fi

    # Store the optional test name filter
    local selected_test="${2:-}"

    # Validate that the selected test name, if provided, follows the naming convention
    if [[ -n "$selected_test" && "$selected_test" != test_* ]]; then
        _argivo_test::framework_error "unknown test: $selected_test"
    fi

    # Create a temporary directory for discovery and test process output
    _TEST_REPORT_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/argivo-report.XXXXXXXX")" || \
        _argivo_test::framework_error 'could not create a report directory'

    # Remove report data on exit and convert interruptions into failure statuses
    trap _argivo_test::cleanup_report EXIT
    trap '_argivo_test::on_signal 130' INT
    trap '_argivo_test::on_signal 143' TERM

    # Initialise result counters and runner state
    local total=0
    local passed=0
    local failed=0
    local selected_found=0
    local case_file metadata_file error_file line_kind line_value suite_name test_name
    local case_index=0

    # Discover and execute each selected case file in a stable order
    for case_file in "${case_files[@]}"; do
        # Reserve separate files for discovery metadata and errors
        metadata_file="$_TEST_REPORT_ROOT/discovery-$case_index"
        error_file="$_TEST_REPORT_ROOT/discovery-$case_index.err"

        # Load the case in an isolated process and capture its declarations
        if ! bash "$TEST_RUNNER" __discover "$case_file" >"$metadata_file" 2>"$error_file"; then
            cat "$error_file" >&2
            _argivo_test::framework_error "could not load case file: $case_file"
        fi

        suite_name=""
        local -a test_names=()

        # Parse the discovered suite name and test function names
        while IFS=$'\t' read -r line_kind line_value; do
            case "$line_kind" in
                suite) suite_name="$line_value" ;;
                test) test_names+=("$line_value") ;;
                *) _argivo_test::framework_error "malformed discovery output from: $case_file" ;;
            esac
        done <"$metadata_file"

        # Validate that discovery returned one suite name
        if [[ -z "$suite_name" ]]; then
            _argivo_test::framework_error "case has no suite name: $case_file"
        fi

        # Validate that discovery returned at least one test function
        if ((${#test_names[@]} == 0)); then
            _argivo_test::framework_error "case has no test functions: $case_file"
        fi

        # Track whether the suite heading has been printed for a selected test
        local suite_printed=0

        # Execute each discovered test function in its own process
        for test_name in "${test_names[@]}"; do
            # Skip tests that do not match the optional name filter
            if [[ -n "$selected_test" && "$test_name" != "$selected_test" ]]; then
                continue
            fi

            # Record that the requested test name exists
            selected_found=1

            # Print the suite heading once before its first selected test
            if ((suite_printed == 0)); then
                printf '\n=== %s ===\n' "$suite_name"
                suite_printed=1
            fi

            # Reserve output files and add the test to the total count
            ((total += 1))
            local stdout_file="$_TEST_REPORT_ROOT/test-$case_index-$total.out"
            local stderr_file="$_TEST_REPORT_ROOT/test-$case_index-$total.err"

            # Run the test in isolation and report a successful result
            if bash "$TEST_RUNNER" __run "$case_file" "$test_name" >"$stdout_file" 2>"$stderr_file"; then
                printf '  PASS %s\n' "$test_name"
                ((passed += 1))

            # Report a failure together with the test process output
            else
                printf '  FAIL %s\n' "$test_name"
                sed 's/^/       /' "$stderr_file"
                sed 's/^/       /' "$stdout_file"
                ((failed += 1))
            fi
        done

        # Advance the index used to name case discovery files
        ((case_index += 1))
    done

    # Reject a requested test name that was not discovered
    if [[ -n "$selected_test" && "$selected_found" == 0 ]]; then
        _argivo_test::framework_error "unknown test: $selected_test"
    fi

    # Print the final counters and fail when any selected test failed
    printf '\nTests: %d, Passed: %d, Failed: %d\n' "$total" "$passed" "$failed"

    # Exit with a failure status if any selected test failed
    if ((failed > 0)); then
        return 1
    fi
}

# Main entry point
case "${1:-}" in
    # Discover the suite name and test functions in a case file
    __discover)
        (($# == 2)) || _argivo_test::framework_error 'invalid discovery invocation'
        _argivo_test::discover_case "$2"
    ;;

    # Run one test function in an isolated temporary directory
    __run)
        (($# == 3)) || _argivo_test::framework_error 'invalid test invocation'
        _argivo_test::run_one "$2" "$3"
    ;;

    # Print usage information of the framework
    -h|--help)
        _argivo_test::usage
    ;;

    # Run the test suite with optional case file and test name
    *)
        _argivo_test::run_suite "$@"
    ;;
esac
