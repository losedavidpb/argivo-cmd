#!/usr/bin/env bash
#
# public_assert_error_test.bash - assertion and error utility tests for argivo-cmd

set -Eeuo pipefail

suite "Public assertion and error utilities"

# Test :: Continue after a successful assertion and forward command arguments
function test_assert_success_and_forwarding() {
    local expected

    run_argivo valid/public/public-assert-error.avo assert_success
    assert_status 0
    expected=$'continued\n'
    assert_stdout "$expected"
    assert_stderr_empty

    run_argivo valid/public/public-assert-error.avo assert_forwarding expected
    assert_status 0
}

# Test :: Format a failed assertion on stderr and terminate
function test_assert_failure() {
    local expected

    run_argivo valid/public/public-assert-error.avo assert_failure
    assert_status 1
    assert_stdout_empty
    expected=$'error: assert failed\n'
    assert_stderr "$expected"
}

# Test :: Show multiword errors and return failure
function test_show_error() {
    local expected

    run_argivo valid/public/public-assert-error.avo show_error "multiword message"
    assert_status 1
    assert_stdout_empty
    expected=$'error: multiword message \n'
    assert_stderr "$expected"
}

# Test :: Terminate on fatal errors and reject missing arguments
function test_fatal_and_invalid_arity() {
    local expected

    run_argivo valid/public/public-assert-error.avo fatal_error fatal
    assert_status 1
    expected="error: fatal"
    assert_stderr_contains "$expected"

    local command

    for command in assert_invalid show_error_invalid fatal_error_invalid; do
        run_argivo valid/public/public-assert-error.avo "$command"
        assert_status 1
    done
}
