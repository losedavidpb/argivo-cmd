#!/usr/bin/env bash
#
# public_assert_error_test.bash - assertion and error utility tests for argivo-cmd

set -Eeuo pipefail

suite "Public assertion and error utilities"

# Test :: Continue after a successful assertion and forward command arguments
function test_assert_success_and_forwarding() {
    run_argivo valid/public-assert-error.avo assert_success
    assert_status 0
    assert_stdout $'continued\n'
    assert_stderr_empty

    run_argivo valid/public-assert-error.avo assert_forwarding expected
    assert_status 0
}

# Test :: Format a failed assertion on stderr and terminate
function test_assert_failure() {
    run_argivo valid/public-assert-error.avo assert_failure
    assert_status 1
    assert_stdout_empty
    assert_stderr $'error: assert failed\n'
}

# Test :: Show multiword errors and return failure
function test_show_error() {
    run_argivo valid/public-assert-error.avo show_error "multiword message"
    assert_status 1
    assert_stdout_empty
    assert_stderr $'error: multiword message \n'
}

# Test :: Terminate on fatal errors and reject missing arguments
function test_fatal_and_invalid_arity() {
    run_argivo valid/public-assert-error.avo fatal_error fatal
    assert_status 1
    assert_stderr_contains "error: fatal"

    local command

    for command in assert_invalid show_error_invalid fatal_error_invalid; do
        run_argivo valid/public-assert-error.avo "$command"
        assert_status 1
    done
}
