#!/usr/bin/env bash
#
# lint.bash - static validation runner for argivo

set -Eeuo pipefail

shopt -s nullglob

# Framework paths
# -----------------------

# Absolute path to the tests directory
# shellcheck disable=SC2155
readonly ARGIVO_TEST_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"

# Absolute path to the repository root
# shellcheck disable=SC2155
readonly REPOSITORY_ROOT="$(dirname -- "$ARGIVO_TEST_ROOT")"

# Resolve the Argivo executable
if [[ -f "$REPOSITORY_ROOT/argivo" ]]; then
    ARGIVO_BIN="$REPOSITORY_ROOT/argivo"
else
    # Check whether Argivo is installed
    if ! ARGIVO_BIN="$(command -v argivo)"; then
        echo "error: argivo not found" >&2
        exit 1
    fi
fi

# Resolve the Argivo library directory
if [[ -d "$REPOSITORY_ROOT/lib/private" && -d "$REPOSITORY_ROOT/lib/public" ]]; then
    ARGIVO_LIB="$REPOSITORY_ROOT/lib"
else
    ARGIVO_LIB="/usr/local/lib/argivo"
fi

# Check that the library directories exist
if [[ ! -d "$ARGIVO_LIB/private" || ! -d "$ARGIVO_LIB/public" ]]; then
    echo "error: library directories not found" >&2
    exit 1
fi

# Verbose mode to display individual validation results
verbose=false

# Check whether verbose mode is enabled
if (($# == 1)); then
    if [[ "$1" == "--verbose" ]]; then
        verbose=true
    else
        echo "error: unexpected argument: $1" >&2
        exit 1
    fi
elif (($# > 1)); then
    echo "error: too many arguments" >&2
    exit 1
fi

# Output formatting
# -----------------------

# Enable ANSI colours only for an interactive terminal that permits them
_ARGIVO_COLOR_BOLD=""
_ARGIVO_COLOR_GREEN=""
_ARGIVO_COLOR_RED=""
_ARGIVO_COLOR_YELLOW=""
_ARGIVO_COLOR_RESET=""

if [[ -t 1 && "${TERM:-dumb}" != "dumb" && -z "${NO_COLOR:-}" ]]; then
    _ARGIVO_COLOR_BOLD=$'\033[1m'
    _ARGIVO_COLOR_GREEN=$'\033[32m'
    _ARGIVO_COLOR_RED=$'\033[31m'
    _ARGIVO_COLOR_YELLOW=$'\033[33m'
    _ARGIVO_COLOR_RESET=$'\033[0m'
fi

readonly _ARGIVO_COLOR_BOLD _ARGIVO_COLOR_GREEN
readonly _ARGIVO_COLOR_RED _ARGIVO_COLOR_YELLOW _ARGIVO_COLOR_RESET

# Print a section heading in verbose or aggregate form
function _argivo_test::print_heading() {
    printf '%s%s%s' \
        "$_ARGIVO_COLOR_BOLD" \
        "$1" \
        "$_ARGIVO_COLOR_RESET"

    if [[ "$verbose" == true ]]; then
        echo
    else
        printf ' '
    fi
}

# Print a coloured status with an optional file path
function _argivo_test::print_result() {
    local result="$1"
    local path="${2:-}"
    local colour

    case "$result" in
        OK)
            colour="$_ARGIVO_COLOR_GREEN"
        ;;

        FAIL)
            colour="$_ARGIVO_COLOR_RED"
        ;;

        SKIPPED)
            colour="$_ARGIVO_COLOR_YELLOW"
        ;;
    esac

    if [[ -n "$path" ]]; then
        printf '  %s%s%s\t%s\n' \
            "$colour" "$result" "$_ARGIVO_COLOR_RESET" "$path"
    else
        printf '%s%s%s\n' \
            "$colour" "$result" "$_ARGIVO_COLOR_RESET"
    fi
}

# Change the working directory to load the project
cd -- "$REPOSITORY_ROOT"

# Source files to be validated
declare -a scripts=(
    "$ARGIVO_BIN"
    "$ARGIVO_LIB"/private/*.bash
    "$ARGIVO_LIB"/public/*.bash
    examples/*.avo
    tests/functional/*.bash
    tests/functional/cases/*.bash
    tests/functional/fixtures/valid/*/*.avo
    tests/performance/*.bash
    tests/performance/scripts/valid/*.avo
    tests/*.bash
)

# Include installation scripts when available
for script in install.bash uninstall.bash; do
    if [[ -f "$script" ]]; then
        scripts+=("$script")
    fi
done

# Track validation failures
status=0
syntax_status=0

# Validate Bash syntax
_argivo_test::print_heading "Checking Bash syntax..."

# Check the Bash syntax of each script
for script in "${scripts[@]}"; do
    script_status=0

    bash -n "$script" || script_status=1

    # Report individual validation results in verbose mode
    if [[ "$verbose" == true ]]; then
        if ((script_status == 0)); then
            _argivo_test::print_result OK "$script"
        else
            _argivo_test::print_result FAIL "$script"
        fi
    fi

    # Track Bash syntax validation failures
    if ((script_status != 0)); then
        syntax_status=1
    fi
done

# Validate fixtures with intentionally invalid Argivo syntax
for fixture in tests/functional/fixtures/invalid/*/*.avo; do
    # Skip fixtures containing intentionally invalid Bash syntax
    case "$fixture" in
        */invalid-bash.avo|\
        */function-missing-opening-brace.avo|\
        */function-invalid-opening-brace.avo)
            continue
        ;;
    esac

    fixture_status=0

    bash -n "$fixture" || fixture_status=1

    # Report individual validation results in verbose mode
    if [[ "$verbose" == true ]]; then
        if ((fixture_status == 0)); then
            _argivo_test::print_result OK "$fixture"
        else
            _argivo_test::print_result FAIL "$fixture"
        fi
    fi

    # Track Bash syntax validation failures
    if ((fixture_status != 0)); then
        syntax_status=1
    fi
done

# Syntax-check invalid performance inputs without passing them to ShellCheck
for fixture in tests/performance/scripts/invalid/*.avo; do
    fixture_status=0

    bash -n "$fixture" || fixture_status=1

    # Report individual validation results in verbose mode
    if [[ "$verbose" == true ]]; then
        if ((fixture_status == 0)); then
            _argivo_test::print_result OK "$fixture"
        else
            _argivo_test::print_result FAIL "$fixture"
        fi
    fi

    # Track Bash syntax validation failures
    if ((fixture_status != 0)); then
        syntax_status=1
    fi
done

# Report the overall Bash syntax validation result
if ((syntax_status == 0)); then
    if [[ "$verbose" == false ]]; then
        _argivo_test::print_result OK
    fi
else
    if [[ "$verbose" == false ]]; then
        _argivo_test::print_result FAIL
    fi

    status=1
fi

# Separate validation sections in verbose mode
if [[ "$verbose" == true ]]; then
    echo
fi

# Run static analysis using ShellCheck
_argivo_test::print_heading "Running ShellCheck..."

# Check whether ShellCheck is installed
if command -v shellcheck >/dev/null 2>&1; then
    shellcheck_status=0

    # Perform static analysis on each script
    for script in "${scripts[@]}"; do
        script_status=0

        shellcheck --shell=bash "$script" || script_status=1

        # Report individual validation results in verbose mode
        if [[ "$verbose" == true ]]; then
            if ((script_status == 0)); then
                _argivo_test::print_result OK "$script"
            else
                _argivo_test::print_result FAIL "$script"
            fi
        fi

        # Track ShellCheck validation failures
        if ((script_status != 0)); then
            shellcheck_status=1
        fi
    done

    # Report the overall ShellCheck validation result
    if ((shellcheck_status == 0)); then
        if [[ "$verbose" == false ]]; then
            _argivo_test::print_result OK
        fi
    else
        if [[ "$verbose" == false ]]; then
            _argivo_test::print_result FAIL
        fi

        status=1
    fi
else
    _argivo_test::print_result SKIPPED
fi

# Exit with a failure status if any validation failed
if ((status != 0)); then
    exit 1
fi
