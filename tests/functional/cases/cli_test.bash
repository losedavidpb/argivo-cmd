#!/usr/bin/env bash
#
# cli_test.bash - framework CLI tests for argivo

load ../test.bash

# Configuration file
readonly ARGIVO_CONF="/usr/local/lib/argivo/argivo.conf"

# Load the current project version
# shellcheck disable=SC2155
readonly ARGIVO_TEST_VERSION="$(sed -n 's/^version = "\(.*\)"$/\1/p' "$ARGIVO_CONF")"

# Build the expected about output from project metadata
printf -v CLI_ABOUT '%s (%s) - %s\n\n%s\n' \
    "$(sed -n 's/^name = "\(.*\)"$/\1/p' "$ARGIVO_CONF")" \
    "$ARGIVO_TEST_VERSION" \
    "$(sed -n 's/^description = "\(.*\)"$/\1/p' "$ARGIVO_CONF")" \
    "$(sed -n '/^about = """$/,/^"""$/{ /^about = """$/d; /^"""$/d; p; }' "$ARGIVO_CONF")"

readonly CLI_ABOUT

# Build the expected help output
readonly CLI_HELP="$CLI_ABOUT"$'
Available commands:
  -v, --version              Show version information
  -a, --about                Show about information
  -h, --help                 Show help information
  -c, --check[=first|all]    Validate script syntax (default: first)
'

# Show exact framework help for no arguments and both help forms
function test_framework_help_forms() { # @test
    local expected
    local -a forms=("" "--help" "-h")
    local form

    for form in "${forms[@]}"; do
        if [[ -z "$form" ]]; then
            run --separate-stderr --keep-empty-lines "$ARGIVO_TEST_BIN"
        else
            run --separate-stderr --keep-empty-lines "$ARGIVO_TEST_BIN" "$form"
        fi

        assert_success

        expected="$CLI_HELP"
        assert_output "$expected"
        assert_stderr ""
    done
}

# Show exact version for long and short forms and ignore trailing arguments
function test_framework_version_forms() { # @test
    local expected
    local form

    for form in --version -v; do
        run --separate-stderr --keep-empty-lines "$ARGIVO_TEST_BIN" "$form" ignored

        assert_success

        expected="argivo ${ARGIVO_TEST_VERSION}"$'\n'
        assert_output "$expected"
        assert_stderr ""
    done
}

# Show exact about output for long and short forms and ignore trailing arguments
function test_framework_about_forms() { # @test
    local expected
    local form

    for form in --about -a; do
        run --separate-stderr --keep-empty-lines "$ARGIVO_TEST_BIN" "$form" ignored

        assert_success

        expected="$CLI_ABOUT"
        assert_output "$expected"
        assert_stderr ""
    done
}

# Check a valid script with long and short forms
function test_check_forms() { # @test
    local expected
    local form path
    path="$(fixture valid/validation/minimal.avo)"

    for form in --check --check=first -c; do
        run --separate-stderr --keep-empty-lines "$ARGIVO_TEST_BIN" "$form" "$path"

        assert_success

        expected="No issues found"
        assert_output ""
        assert_stderr --partial "$expected"
    done
}

# Select the checker diagnostic mode explicitly
function test_check_modes() { # @test
    local expected
    local path
    path="$(fixture invalid/validation/multiple-checker-errors.avo)"

    IFS= run --separate-stderr --keep-empty-lines \
        "$ARGIVO_TEST_BIN" --check=first "$path"

    assert_failure 1

    expected=$'Checking multiple-checker-errors.avo...\n'
    expected+="error: multiple-checker-errors.avo:5: unsupported annotation or directive: unknown"
    expected+=$'\n'
    assert_output ""
    assert_stderr "$expected"

    IFS= run --separate-stderr --keep-empty-lines \
        "$ARGIVO_TEST_BIN" --check=all "$path"

    assert_failure 1

    expected="unsupported annotation or directive: unknown"
    assert_output ""
    assert_stderr --partial "$expected"

    expected="@hidden annotation should not have a value"
    assert_stderr --partial "$expected"
}

# Reject unsupported explicit checker modes
function test_check_rejects_unsupported_mode() { # @test
    local expected

	run --separate-stderr \
        "$ARGIVO_TEST_BIN" --check=invalid \
        "$(fixture valid/validation/minimal.avo)"

    assert_failure 1

    expected="error: unsupported checking mode: invalid"
    assert_output ""
    assert_stderr "$expected"
}

# Reject a missing check operand
function test_check_requires_script() { # @test
    local expected

    run --separate-stderr --keep-empty-lines "$ARGIVO_TEST_BIN" --check

    assert_failure 1

    expected="error: the script to be checked is not defined"
    assert_output ""
    assert_stderr "$expected"
}

# Reject missing and unreadable scripts
function test_check_rejects_unavailable_scripts() { # @test
    local expected

    run --separate-stderr --keep-empty-lines \
        "$ARGIVO_TEST_BIN" --check "$TEST_TMPDIR/missing.avo"

    assert_failure 1

    expected="error: script not found:"
    assert_output ""
    assert_stderr --partial "$expected"

    cp "$(fixture valid/validation/minimal.avo)" "$TEST_TMPDIR/unreadable.avo"

    chmod 000 "$TEST_TMPDIR/unreadable.avo"

    run --separate-stderr --keep-empty-lines \
        "$ARGIVO_TEST_BIN" "$TEST_TMPDIR/unreadable.avo"

    chmod 600 "$TEST_TMPDIR/unreadable.avo"

    assert_failure 1

    expected="error: script not found or is not readable"
    assert_output ""
    assert_stderr --partial "$expected"
}

# Reject trailing check arguments after the script operand
function test_check_rejects_unexpected_arguments() { # @test
    local expected

    run --separate-stderr --keep-empty-lines \
        "$ARGIVO_TEST_BIN" --check "$(fixture valid/validation/minimal.avo)" extra

    assert_failure 1

    expected="error: unexpected argument: extra"
    assert_output ""
    assert_stderr --partial "$expected"
}
