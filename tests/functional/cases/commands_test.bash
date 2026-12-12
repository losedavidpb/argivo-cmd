#!/usr/bin/env bash
#
# commands_test.bash - command execution tests for argivo

load ../test.bash

# Execute main implicitly and use bare arguments as main parameters
function test_main_execution_and_fallback() { # @test
    local expected

    run_argivo valid/commands/commands.avo

    assert_success

    expected=$'main:\n'
    assert_output "$expected"

    run_argivo valid/commands/commands.avo value

    assert_success

    expected=$'main:value\n'
    assert_output "$expected"
}

# Resolve public commands and aliases
function test_public_commands_and_aliases() { # @test
    local expected

    run_argivo valid/commands/commands.avo first s

    assert_success

    expected=$'first\nsecond:first\n'
    assert_output "$expected"
}

# Preserve shared state and order across repeated commands
function test_repeated_and_chained_commands() { # @test
    local expected

    run_argivo valid/commands/commands.avo first second first second

    assert_success

    expected=$'first\nsecond:first\nfirst\nsecond:first\n'
    assert_output "$expected"
}

# Propagate a command failure and stop later execution
function test_command_failure_stops_sequence() { # @test
    local expected

    run_argivo valid/commands/command-failure.avo fail_now after

    assert_failure 23

    expected=$'before failure\n'
    assert_output "$expected"

    expected=$'failure detail\n'
    assert_stderr "$expected"
}

# Reject non-public and unknown direct commands
function test_rejects_non_public_commands() { # @test
    local expected
    local name

    for name in hidden _private; do
        run_argivo valid/commands/commands.avo "$name"

        assert_failure 1

        expected="error:"
        assert_output ""
        assert_stderr --partial "$expected"
    done

    for name in unknown argivo::trim; do
        run_argivo valid/commands/command-failure.avo "$name"

        assert_failure 1

        expected="error:"
        assert_output ""
        assert_stderr --partial "$expected"
    done

    run_argivo valid/execution_plan/execution-plan-atomicity.avo flag

    assert_failure 1

    expected="error:"
    assert_output ""
    assert_stderr --partial "$expected"
}
