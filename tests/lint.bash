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

# Change the working directory to load the project
cd -- "$REPOSITORY_ROOT"

# Source files to be validated
declare -a scripts=(
    "$ARGIVO_BIN"
    "$ARGIVO_LIB"/private/*.bash
    "$ARGIVO_LIB"/public/*.bash
    examples/*.avo
    tests/*.bash
    tests/cases/*.bash
    tests/fixtures/valid/*/*.avo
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
if [[ "$verbose" == true ]]; then
    echo "Checking Bash syntax..."
else
    echo -n "Checking Bash syntax... "
fi

# Check the Bash syntax of each script
for script in "${scripts[@]}"; do
    script_status=0

    bash -n "$script" || script_status=1

    # Report individual validation results in verbose mode
    if [[ "$verbose" == true ]]; then
        if ((script_status == 0)); then
            printf "  OK\t%s\n" "$script"
        else
            printf "  FAIL\t%s\n" "$script"
        fi
    fi

    # Track Bash syntax validation failures
    if ((script_status != 0)); then
        syntax_status=1
    fi
done

# Validate fixtures with intentionally invalid Argivo syntax
for fixture in tests/fixtures/invalid/*/*.avo; do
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
            printf "  OK\t%s\n" "$fixture"
        else
            printf "  FAIL\t%s\n" "$fixture"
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
        echo "OK"
    fi
else
    if [[ "$verbose" == false ]]; then
        echo "FAIL"
    fi

    status=1
fi

# Separate validation sections in verbose mode
if [[ "$verbose" == true ]]; then
    echo
fi

# Run static analysis using ShellCheck
if [[ "$verbose" == true ]]; then
    echo "Running ShellCheck..."
else
    echo -n "Running ShellCheck... "
fi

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
                printf "  OK\t%s\n" "$script"
            else
                printf "  FAIL\t%s\n" "$script"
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
            echo "OK"
        fi
    else
        if [[ "$verbose" == false ]]; then
            echo "FAIL"
        fi

        status=1
    fi
else
    echo "SKIPPED (not installed)"
fi

# Exit with a failure status if any validation failed
if ((status != 0)); then
    exit 1
fi
