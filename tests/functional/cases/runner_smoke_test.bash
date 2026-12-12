#!/usr/bin/env bash
#
# runner_smoke_test.bash - test harness smoke tests for argivo

load ../test.bash

# Validate the smoke fixture
function test_fixture_is_valid() { # @test
    local expected

    check_argivo valid/runner_smoke/runner-smoke.avo

    assert_success

    expected="No issues found"
    assert_output ""
    assert_stderr --partial "$expected"
}

# Capture successful output and status
function test_success_capture() { # @test
    local expected

    run_argivo valid/runner_smoke/runner-smoke.avo succeed

    assert_success

    expected=$'success\n'
    assert_output "$expected"
    assert_stderr ""
}

# Capture an expected failure without aborting
function test_nonzero_capture() { # @test
    local expected

    run_argivo valid/runner_smoke/runner-smoke.avo fail_command

    assert_failure 7

    expected=$'failure stdout\n'
    assert_output "$expected"

    expected=$'failure stderr\n'
    assert_stderr "$expected"
}

# Preserve separate multiline streams
function test_multiline_stream_capture() { # @test
    local expected

    run_argivo valid/runner_smoke/runner-smoke.avo streams

    assert_success

    expected=$'out one\nout two\n'
    assert_output "$expected"

    expected=$'err one\nerr two\n'
    assert_stderr "$expected"
}

# Inspect a controlled file side effect
function test_controlled_file_side_effect() { # @test
    run_argivo valid/runner_smoke/runner-smoke.avo create_file "$TEST_TMPDIR/created"

    assert_success
    assert_exists "$TEST_TMPDIR/created"
    assert_not_exists "$TEST_TMPDIR/missing"
}

# Run fixture commands from an isolated working directory
function test_working_directory_is_isolated() { # @test
    local expected

    run_argivo valid/runner_smoke/runner-smoke.avo working_directory

    assert_success

    expected="$TEST_TMPDIR"$'\n'
    assert_output "$expected"
}

# Keep shell state within one Argivo process
function test_shell_state_is_shared_within_invocation() { # @test
    local expected

    run_argivo valid/runner_smoke/runner-smoke.avo set_state show_state

    assert_success

    expected=$'changed\n'
    assert_output "$expected"
}

# Run the test runner from outside the repository
function test_runner_works_outside_repository() { # @test
    local expected

    # Start a nested Bats runner without inheriting its internal state
    # shellcheck disable=SC2016
    run --separate-stderr --keep-empty-lines bash -c '
        export PATH="$ARGIVO_TEST_PATH"

        for variable in "${!BATS_@}"; do
            case "$variable" in
                BATS_LIB_PATH|BATS_TMPDIR) ;;
                *) unset "$variable" ;;
            esac
        done

        exec bash "$@"
    ' _ "$ARGIVO_TEST_ROOT/test.bash" \
        tests/functional/cases/validation_test.bash test_minimal_script_is_valid

    assert_success

    expected="test_minimal_script_is_valid"
    assert_output --partial "$expected"

    expected="1 test, 0 failures"
    assert_output --partial "$expected"
    assert_stderr ""
}
