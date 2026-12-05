#!/usr/bin/env bash
#
# cli_test.bash - framework CLI tests for argivo-cmd

set -Eeuo pipefail

suite "Framework CLI"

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
  -v, --version Show version information
  -a, --about  Show about information
  -h, --help   Show help information
  -c, --check  Validate command syntax
'

# Test :: Show exact framework help for no arguments and both help forms
function test_framework_help_forms() {
    local -a forms=("" "--help" "-h")
    local form

    for form in "${forms[@]}"; do
        if [[ -z "$form" ]]; then
            run "$ARGIVO_TEST_BIN";
        else
            run "$ARGIVO_TEST_BIN" "$form";
        fi

        assert_status 0
        assert_stdout "$CLI_HELP"
        assert_stderr_empty
    done
}

# Test :: Show exact version for long and short forms and ignore trailing arguments
function test_framework_version_forms() {
    local form

    for form in --version -v; do
        run "$ARGIVO_TEST_BIN" "$form" ignored
        assert_status 0
        assert_stdout "argivo ${ARGIVO_TEST_VERSION}"$'\n'
        assert_stderr_empty
    done
}

# Test :: Show exact about output for long and short forms and ignore trailing arguments
function test_framework_about_forms() {
    local form

    for form in --about -a; do
        run "$ARGIVO_TEST_BIN" "$form" ignored
        assert_status 0
        assert_stdout "$CLI_ABOUT"
        assert_stderr_empty
    done
}

# Test :: Check a valid script with long and short forms
function test_check_forms() {
    local form path
    path="$(fixture valid/minimal.avo)"

    for form in --check -c; do
        run "$ARGIVO_TEST_BIN" "$form" "$path"
        assert_status 0
        assert_stdout_contains "No issues found"
        assert_stderr_empty
    done
}

# Test :: Reject a missing check operand
function test_check_requires_script() {
    run "$ARGIVO_TEST_BIN" --check
    assert_status 1
    assert_stdout $'error: the script to be checked is not defined\n'
    assert_stderr_empty
}

# Test :: Reject missing and unreadable scripts
function test_check_rejects_unavailable_scripts() {
    run "$ARGIVO_TEST_BIN" --check "$TEST_TMPDIR/missing.avo"
    assert_status 1
    assert_stdout_contains "error: script not found:"

    cp "$(fixture valid/minimal.avo)" "$TEST_TMPDIR/unreadable.avo"

    chmod 000 "$TEST_TMPDIR/unreadable.avo"
    run "$ARGIVO_TEST_BIN" "$TEST_TMPDIR/unreadable.avo"
    chmod 600 "$TEST_TMPDIR/unreadable.avo"

    assert_status 1
    assert_stdout_contains "error: script not found or is not readable"
}

# Test :: Reject trailing check arguments after the script operand
function test_check_rejects_unexpected_arguments() {
    run "$ARGIVO_TEST_BIN" --check "$(fixture valid/minimal.avo)" extra
    assert_status 1
    assert_stdout_contains "error: unexpected argument: extra"
    assert_stderr_empty
}
