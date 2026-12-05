#!/usr/bin/env bash
#
# commands_test.bash - command execution tests for argivo-cmd

set -Eeuo pipefail

suite "Command execution"

# Test :: Execute main implicitly and use bare arguments as main parameters
function test_main_execution_and_fallback() {
    run_argivo valid/commands.avo
    assert_status 0
    assert_stdout $'main:\n'

    run_argivo valid/commands.avo value
    assert_status 0
    assert_stdout $'main:value\n'
}

# Test :: Resolve public commands and aliases
function test_public_commands_and_aliases() {
    run_argivo valid/commands.avo first s
    assert_status 0
    assert_stdout $'first\nsecond:first\n'
}

# Test :: Preserve shared state and order across repeated commands
function test_repeated_and_chained_commands() {
    run_argivo valid/commands.avo first second first second
    assert_status 0
    assert_stdout $'first\nsecond:first\nfirst\nsecond:first\n'
}

# Test :: Propagate a command failure and stop later execution
function test_command_failure_stops_sequence() {
    run_argivo valid/command-failure.avo fail_now after
    assert_status 23
    assert_stdout $'before failure\n'
    assert_stderr $'failure detail\n'
}

# Test :: Reject non-public and unknown direct commands
function test_rejects_non_public_commands() {
    local name

    for name in hidden _private; do
        run_argivo valid/commands.avo "$name"
        assert_status 1
        assert_stdout_contains "error:"
    done

    for name in unknown argivo::trim; do
        run_argivo valid/command-failure.avo "$name"
        assert_status 1
        assert_stdout_contains "error:"
    done

    run_argivo valid/execution-plan-atomicity.avo flag
    assert_status 1
    assert_stdout_contains "error:"
}
