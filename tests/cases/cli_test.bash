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
    local expected
    local -a forms=("" "--help" "-h")
    local form

    for form in "${forms[@]}"; do
        if [[ -z "$form" ]]; then
            run "$ARGIVO_TEST_BIN";
        else
            run "$ARGIVO_TEST_BIN" "$form";
        fi

        assert_status 0
        expected="$CLI_HELP"
        assert_stdout "$expected"
        assert_stderr_empty
    done
}

# Test :: Show exact version for long and short forms and ignore trailing arguments
function test_framework_version_forms() {
    local expected
    local form

    for form in --version -v; do
        run "$ARGIVO_TEST_BIN" "$form" ignored
        assert_status 0
        expected="argivo ${ARGIVO_TEST_VERSION}"$'\n'
        assert_stdout "$expected"
        assert_stderr_empty
    done
}

# Test :: Show exact about output for long and short forms and ignore trailing arguments
function test_framework_about_forms() {
    local expected
    local form

    for form in --about -a; do
        run "$ARGIVO_TEST_BIN" "$form" ignored
        assert_status 0
        expected="$CLI_ABOUT"
        assert_stdout "$expected"
        assert_stderr_empty
    done
}

# Test :: Check a valid script with long and short forms
function test_check_forms() {
    local expected
    local form path
    path="$(fixture valid/validation/minimal.avo)"

    for form in --check -c; do
        run "$ARGIVO_TEST_BIN" "$form" "$path"
        assert_status 0
        expected="No issues found"
        assert_stdout_contains "$expected"
        assert_stderr_empty
    done
}

# Test :: Reject a missing check operand
function test_check_requires_script() {
    local expected

    run "$ARGIVO_TEST_BIN" --check
    assert_status 1
    expected=$'error: the script to be checked is not defined\n'
    assert_stdout "$expected"
    assert_stderr_empty
}

# Test :: Reject missing and unreadable scripts
function test_check_rejects_unavailable_scripts() {
    local expected

    run "$ARGIVO_TEST_BIN" --check "$TEST_TMPDIR/missing.avo"
    assert_status 1
    expected="error: script not found:"
    assert_stdout_contains "$expected"

    cp "$(fixture valid/validation/minimal.avo)" "$TEST_TMPDIR/unreadable.avo"

    chmod 000 "$TEST_TMPDIR/unreadable.avo"
    run "$ARGIVO_TEST_BIN" "$TEST_TMPDIR/unreadable.avo"
    chmod 600 "$TEST_TMPDIR/unreadable.avo"

    assert_status 1
    expected="error: script not found or is not readable"
    assert_stdout_contains "$expected"
}

# Test :: Reject trailing check arguments after the script operand
function test_check_rejects_unexpected_arguments() {
    local expected

    run "$ARGIVO_TEST_BIN" --check "$(fixture valid/validation/minimal.avo)" extra
    assert_status 1
    expected="error: unexpected argument: extra"
    assert_stdout_contains "$expected"
    assert_stderr_empty
}
