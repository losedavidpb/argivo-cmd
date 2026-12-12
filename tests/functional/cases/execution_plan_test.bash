#!/usr/bin/env bash
#
# execution_plan_test.bash - execution-plan tests for argivo

load ../test.bash

# Preserve argument and option alignment across requirements and repeats
function test_complete_plan_order_and_alignment() { # @test
    local expected

    run_argivo valid/execution_plan/execution-plan.avo \
        prepare ready deploy one two --tag blue deploy three

    assert_success
    assert_stderr ""
    assert_output ""
    assert_exists "$TEST_TMPDIR/trace"

    run --separate-stderr --keep-empty-lines cat "$TEST_TMPDIR/trace"
    expected=$'prepare:ready\ntag:blue\ndeploy:one:two\ndeploy:three:\n'
    assert_output "$expected"
}

# Execute an automatically inserted requirement once
function test_automatic_requirement_executes_once() { # @test
    local expected

    run_argivo valid/execution_plan/execution-plan.avo deploy one

    assert_success

    run --separate-stderr --keep-empty-lines cat "$TEST_TMPDIR/trace"
    expected=$'prepare:auto\ndeploy:one:\n'
    assert_output "$expected"
}

# Reject invalid trailing plans before any handler executes
function test_invalid_plans_are_atomic() { # @test
    local -a invocations=(
        "good unknown"
        "good typed invalid"
        "good left right"
        "good dependant"
        "good --flag --flag"
    )

    local invocation

    for invocation in "${invocations[@]}"; do
        # shellcheck disable=SC2086
        run_argivo valid/execution_plan/execution-plan-atomicity.avo $invocation

        assert_failure 1
        assert_not_exists "$TEST_TMPDIR/atomic"
    done
}

# Align declarative values across requirements and repeated commands
function test_optparam_plan_alignment() { # @test
    local expected

    run_argivo valid/execution_plan/optparam-execution-plan.avo \
        deploy one --workers 4 deploy two --clean

    assert_success
    assert_stderr ""

    run --separate-stderr --keep-empty-lines cat "$TEST_TMPDIR/optparam-trace"

    assert_success

    expected=$'prepare:false\ndeploy:one:false:4\ndeploy:two:true:2\n'
    assert_output "$expected"
    assert_stderr ""
}

# Reject invalid declarative plans before any side effect
function test_invalid_optparam_plans_are_atomic() { # @test
    local invocation

    for invocation in \
        "good deploy one --workers invalid" \
        "good deploy one --clean invalid" \
        "good deploy one --workers 3 --workers 4" \
        "good deploy one --clean --clean"
    do
        # shellcheck disable=SC2086
        run_argivo valid/execution_plan/optparam-execution-plan.avo $invocation

        assert_failure 1
        assert_not_exists "$TEST_TMPDIR/optparam-trace"
    done
}

# Preserve handler failure status and stop the parent command
function test_optparam_parent_keeps_handler_failure_semantics() { # @test
    local expected

    run_argivo valid/execution_plan/optparam-execution-plan.avo failing --enabled --fail

    assert_failure 7
    assert_stderr ""

    run --separate-stderr --keep-empty-lines cat "$TEST_TMPDIR/optparam-trace"

    assert_success

    expected=$'handler:fail\n'
    assert_output "$expected"
}
