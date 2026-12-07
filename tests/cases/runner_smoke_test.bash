#!/usr/bin/env bash
#
# runner_smoke_test.bash - test harness smoke tests for argivo-cmd

set -Eeuo pipefail

suite "Test runner smoke"

# Test :: Validate the smoke fixture
function test_fixture_is_valid() {
    local expected

    check_argivo valid/runner_smoke/runner-smoke.avo
    assert_status 0
    expected="No issues found"
    assert_stdout_contains "$expected"
    assert_stderr_empty
}

# Test :: Capture successful output and status
function test_success_capture() {
    local expected

    run_argivo valid/runner_smoke/runner-smoke.avo succeed
    assert_status 0
    expected=$'success\n'
    assert_stdout "$expected"
    assert_stderr_empty
}

# Test :: Capture an expected failure without aborting
function test_nonzero_capture() {
    local expected

    run_argivo valid/runner_smoke/runner-smoke.avo fail_command
    assert_status 7
    expected=$'failure stdout\n'
    assert_stdout "$expected"
    expected=$'failure stderr\n'
    assert_stderr "$expected"
}

# Test :: Preserve separate multiline streams
function test_multiline_stream_capture() {
    local expected

    run_argivo valid/runner_smoke/runner-smoke.avo streams
    assert_status 0
    expected=$'out one\nout two\n'
    assert_stdout "$expected"
    expected=$'err one\nerr two\n'
    assert_stderr "$expected"
}

# Test :: Inspect a controlled file side effect
function test_controlled_file_side_effect() {
    run_argivo valid/runner_smoke/runner-smoke.avo create_file "$TEST_TMPDIR/created"
    assert_status 0
    assert_file_exists "$TEST_TMPDIR/created"
    assert_file_not_exists "$TEST_TMPDIR/missing"
}

# Test :: Run fixture commands from an isolated working directory
function test_working_directory_is_isolated() {
    local expected

    run_argivo valid/runner_smoke/runner-smoke.avo working_directory
    assert_status 0
    expected="$TEST_TMPDIR"$'\n'
    assert_stdout "$expected"
}

# Test :: Keep shell state within one Argivo process
function test_shell_state_is_shared_within_invocation() {
    local expected

    run_argivo valid/runner_smoke/runner-smoke.avo set_state show_state
    assert_status 0
    expected=$'changed\n'
    assert_stdout "$expected"
}

# Test :: Run the test runner from outside the repository
function test_runner_works_outside_repository() {
    local expected

    run bash "$TEST_RUNNER" tests/cases/validation_test.bash test_minimal_script_is_valid
    assert_status 0
    expected="PASS test_minimal_script_is_valid"
    assert_stdout_contains "$expected"
    assert_stderr_empty
}
