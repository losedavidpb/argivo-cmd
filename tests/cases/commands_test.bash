#!/usr/bin/env bash
#
# commands_test.bash - command execution tests for argivo-cmd

set -Eeuo pipefail

suite "Command execution"

# Test :: Execute main implicitly and use bare arguments as main parameters
function test_main_execution_and_fallback() {
    local expected

    run_argivo valid/commands/commands.avo
    assert_status 0
    expected=$'main:\n'
    assert_stdout "$expected"

    run_argivo valid/commands/commands.avo value
    assert_status 0
    expected=$'main:value\n'
    assert_stdout "$expected"
}

# Test :: Resolve public commands and aliases
function test_public_commands_and_aliases() {
    local expected

    run_argivo valid/commands/commands.avo first s
    assert_status 0
    expected=$'first\nsecond:first\n'
    assert_stdout "$expected"
}

# Test :: Preserve shared state and order across repeated commands
function test_repeated_and_chained_commands() {
    local expected

    run_argivo valid/commands/commands.avo first second first second
    assert_status 0
    expected=$'first\nsecond:first\nfirst\nsecond:first\n'
    assert_stdout "$expected"
}

# Test :: Propagate a command failure and stop later execution
function test_command_failure_stops_sequence() {
    local expected

    run_argivo valid/commands/command-failure.avo fail_now after
    assert_status 23
    expected=$'before failure\n'
    assert_stdout "$expected"
    expected=$'failure detail\n'
    assert_stderr "$expected"
}

# Test :: Reject non-public and unknown direct commands
function test_rejects_non_public_commands() {
    local expected
    local name

    for name in hidden _private; do
        run_argivo valid/commands/commands.avo "$name"
        assert_status 1
        expected="error:"
        assert_stdout_contains "$expected"
    done

    for name in unknown argivo::trim; do
        run_argivo valid/commands/command-failure.avo "$name"
        assert_status 1
        expected="error:"
        assert_stdout_contains "$expected"
    done

    run_argivo valid/execution_plan/execution-plan-atomicity.avo flag
    assert_status 1
    expected="error:"
    assert_stdout_contains "$expected"
}
