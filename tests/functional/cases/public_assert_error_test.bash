#!/usr/bin/env bash
#
# public_assert_error_test.bash - assertion and error utility tests for argivo

load ../test.bash

# Continue after a successful assertion and forward command arguments
function test_assert_success_and_forwarding() { # @test
    local expected

    run_argivo valid/public/public-assert-error.avo assert_success

    assert_success

    expected=$'continued\n'
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/public/public-assert-error.avo assert_forwarding expected

    assert_success
}

# Format a failed assertion on stderr and terminate
function test_assert_failure() { # @test
    local expected

    run_argivo valid/public/public-assert-error.avo assert_failure

    assert_failure 1
    assert_output ""

    expected=$'error: assert failed\n'
    assert_stderr "$expected"
}

# Show multiword errors and return failure
function test_show_error() { # @test
    local expected

    run_argivo valid/public/public-assert-error.avo show_error "multiword message"

    assert_failure 1
    assert_output ""

    expected=$'error: multiword message \n'
    assert_stderr "$expected"
}

# Terminate on fatal errors and reject missing arguments
function test_fatal_and_invalid_arity() { # @test
    local expected

    run_argivo valid/public/public-assert-error.avo fatal_error fatal

    assert_failure 1

    expected="error: fatal"
    assert_stderr --partial "$expected"

    local command

    for command in assert_invalid show_error_invalid fatal_error_invalid; do
        run_argivo valid/public/public-assert-error.avo "$command"

        assert_failure 1
    done
}
