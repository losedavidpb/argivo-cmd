#!/usr/bin/env bash
#
# public_input_test.bash - redirected input utility tests for argivo

load ../test.bash

# Execute a command with redirected input and capture its output
function _run_input() {
    local input="$1"
    shift

    local fixture_path
    fixture_path="$(fixture valid/public/public-input.avo)"

    # shellcheck disable=SC2016
    run --separate-stderr --keep-empty-lines \
        bash -c 'printf "%s" "$1" | "$2" "$3" "${@:4}"' \
        _ "$input" "$ARGIVO_TEST_BIN" "$fixture_path" "$@"
}

# Read plain, defaulted, and retried prompt input
function test_prompt_input() { # @test
    local expected

    _run_input $'hello world\n' prompt_plain

    assert_success

    expected=$'hello world\n'
    assert_output "$expected"

    _run_input $'\n' prompt_default

    assert_success

    expected=$'4\n'
    assert_output "$expected"

    _run_input $'bad\n5\n' prompt_default

    assert_success

    expected=$'5\n'
    assert_output "$expected"

    expected="value must be of type natural"
    assert_stderr --partial "$expected"
}

# Reject invalid prompt configuration and EOF
function test_prompt_failures() { # @test
    local expected

    _run_input "" prompt_plain

    assert_failure 1

    _run_input $'x\n' prompt_unknown

    assert_failure 1

    expected="unknown input type"
    assert_stderr --partial "$expected"

    _run_input $'x\n' prompt_bad_default

    assert_failure 1

    expected="default value must be of type natural"
    assert_stderr --partial "$expected"
}

# Read secrets with confirmation and retry mismatches
function test_secret_input() { # @test
    local expected

    _run_input $'secret\n' secret_plain

    assert_success

    expected=$'secret\n'
    assert_output "$expected"

    _run_input $'one\ntwo\nmatch\nmatch\n' secret_confirm

    assert_success

    expected=$'match\n'
    assert_output "$expected"

    expected="does not match confirmation"
    assert_stderr --partial "$expected"
}

# Normalise confirmation and retry invalid responses
function test_confirmation_input() { # @test
    local expected

    _run_input $'maybe\nY\n' confirm_value

    assert_success

    expected=$'y\n'
    assert_output "$expected"

    expected="enter y or n"
    assert_stderr --partial "$expected"
}

# Select a menu entry after invalid and out-of-range values
function test_selection_input() { # @test
    local expected

    _run_input $'x\n9\n2\n' select_value

    assert_success

    expected=$'beta\n'
    assert_output "$expected"

    expected="select an option between 1 and 3"
    assert_stderr --partial "$expected"
}

# Reject invalid input utility arity without waiting
function test_input_invalid_arity() { # @test
    local command

    for command in prompt_invalid secret_invalid confirm_invalid select_invalid; do
        _run_input "" "$command"

        assert_failure 1
    done
}
