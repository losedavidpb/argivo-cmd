#!/usr/bin/env bash
#
# public_input_test.bash - redirected input utility tests for argivo-cmd

set -Eeuo pipefail

suite "Public input utilities"

# Execute a command with redirected input and capture its output
function _run_input() {
    local input="$1"
    shift

    local fixture_path
    fixture_path="$(fixture valid/public-input.avo)"

    run bash -c 'printf "%s" "$1" | "$2" "$3" "${@:4}"' _ "$input" "$ARGIVO_TEST_BIN" "$fixture_path" "$@"
}

# Test :: Read plain, defaulted, and retried prompt input
function test_prompt_input() {
    _run_input $'hello world\n' prompt_plain
    assert_status 0
    assert_stdout $'hello world\n'

    _run_input $'\n' prompt_default
    assert_status 0
    assert_stdout $'4\n'

    _run_input $'bad\n5\n' prompt_default
    assert_status 0
    assert_stdout $'5\n'
    assert_stderr_contains "value must be of type natural"
}

# Test :: Reject invalid prompt configuration and EOF
function test_prompt_failures() {
    _run_input "" prompt_plain
    assert_status 1

    _run_input $'x\n' prompt_unknown
    assert_status 1
    assert_stderr_contains "unknown input type"

    _run_input $'x\n' prompt_bad_default
    assert_status 1
    assert_stderr_contains "default value must be of type natural"
}

# Test :: Read secrets with confirmation and retry mismatches
function test_secret_input() {
    _run_input $'secret\n' secret_plain
    assert_status 0
    assert_stdout $'secret\n'

    _run_input $'one\ntwo\nmatch\nmatch\n' secret_confirm
    assert_status 0
    assert_stdout $'match\n'
    assert_stderr_contains "does not match confirmation"
}

# Test :: Normalise confirmation and retry invalid responses
function test_confirmation_input() {
    _run_input $'maybe\nY\n' confirm_value
    assert_status 0
    assert_stdout $'y\n'
    assert_stderr_contains "enter y or n"
}

# Test :: Select a menu entry after invalid and out-of-range values
function test_selection_input() {
    _run_input $'x\n9\n2\n' select_value
    assert_status 0
    assert_stdout $'beta\n'
    assert_stderr_contains "select an option between 1 and 3"
}

# Test :: Reject invalid input utility arity without waiting
function test_input_invalid_arity() {
    local command

    for command in prompt_invalid secret_invalid confirm_invalid select_invalid; do
        _run_input "" "$command"
        assert_status 1
    done
}
