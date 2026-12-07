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
    fixture_path="$(fixture valid/public/public-input.avo)"

    run bash -c 'printf "%s" "$1" | "$2" "$3" "${@:4}"' \
        _ "$input" "$ARGIVO_TEST_BIN" "$fixture_path" "$@"
}

# Test :: Read plain, defaulted, and retried prompt input
function test_prompt_input() {
    local expected

    _run_input $'hello world\n' prompt_plain
    assert_status 0
    expected=$'hello world\n'
    assert_stdout "$expected"

    _run_input $'\n' prompt_default
    assert_status 0
    expected=$'4\n'
    assert_stdout "$expected"

    _run_input $'bad\n5\n' prompt_default
    assert_status 0
    expected=$'5\n'
    assert_stdout "$expected"
    expected="value must be of type natural"
    assert_stderr_contains "$expected"
}

# Test :: Reject invalid prompt configuration and EOF
function test_prompt_failures() {
    local expected

    _run_input "" prompt_plain
    assert_status 1

    _run_input $'x\n' prompt_unknown
    assert_status 1
    expected="unknown input type"
    assert_stderr_contains "$expected"

    _run_input $'x\n' prompt_bad_default
    assert_status 1
    expected="default value must be of type natural"
    assert_stderr_contains "$expected"
}

# Test :: Read secrets with confirmation and retry mismatches
function test_secret_input() {
    local expected

    _run_input $'secret\n' secret_plain
    assert_status 0
    expected=$'secret\n'
    assert_stdout "$expected"

    _run_input $'one\ntwo\nmatch\nmatch\n' secret_confirm
    assert_status 0
    expected=$'match\n'
    assert_stdout "$expected"
    expected="does not match confirmation"
    assert_stderr_contains "$expected"
}

# Test :: Normalise confirmation and retry invalid responses
function test_confirmation_input() {
    local expected

    _run_input $'maybe\nY\n' confirm_value
    assert_status 0
    expected=$'y\n'
    assert_stdout "$expected"
    expected="enter y or n"
    assert_stderr_contains "$expected"
}

# Test :: Select a menu entry after invalid and out-of-range values
function test_selection_input() {
    local expected

    _run_input $'x\n9\n2\n' select_value
    assert_status 0
    expected=$'beta\n'
    assert_stdout "$expected"
    expected="select an option between 1 and 3"
    assert_stderr_contains "$expected"
}

# Test :: Reject invalid input utility arity without waiting
function test_input_invalid_arity() {
    local command

    for command in prompt_invalid secret_invalid confirm_invalid select_invalid; do
        _run_input "" "$command"
        assert_status 1
    done
}
