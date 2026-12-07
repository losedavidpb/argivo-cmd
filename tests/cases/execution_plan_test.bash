#!/usr/bin/env bash
#
# execution_plan_test.bash - execution-plan tests for argivo-cmd

set -Eeuo pipefail

suite "Execution planning"

# Test :: Preserve argument and option alignment across requirements and repeats
function test_complete_plan_order_and_alignment() {
    local expected

    run_argivo valid/execution_plan/execution-plan.avo \
        prepare ready deploy one two --tag blue deploy three
    assert_status 0
    assert_stderr_empty
    assert_stdout_empty
    assert_file_exists "$TEST_TMPDIR/trace"

    run cat "$TEST_TMPDIR/trace"
    expected=$'prepare:ready\ntag:blue\ndeploy:one:two\ndeploy:three:\n'
    assert_stdout "$expected"
}

# Test :: Execute an automatically inserted requirement once
function test_automatic_requirement_executes_once() {
    local expected

    run_argivo valid/execution_plan/execution-plan.avo deploy one
    assert_status 0

    run cat "$TEST_TMPDIR/trace"
    expected=$'prepare:auto\ndeploy:one:\n'
    assert_stdout "$expected"
}

# Test :: Reject invalid trailing plans before any handler executes
function test_invalid_plans_are_atomic() {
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
        assert_status 1
        assert_file_not_exists "$TEST_TMPDIR/atomic"
    done
}

# Test :: Align declarative values across requirements and repeated commands
function test_optparam_plan_alignment() {
    local expected

    run_argivo valid/execution_plan/optparam-execution-plan.avo \
        deploy one --workers 4 deploy two --clean
    assert_status 0
    assert_stderr_empty

    run cat "$TEST_TMPDIR/optparam-trace"
    assert_status 0
    expected=$'prepare:false\ndeploy:one:false:4\ndeploy:two:true:2\n'
    assert_stdout "$expected"
    assert_stderr_empty
}

# Test :: Reject invalid declarative plans before any side effect
function test_invalid_optparam_plans_are_atomic() {
    local invocation

    for invocation in \
        "good deploy one --workers invalid" \
        "good deploy one --clean invalid" \
        "good deploy one --workers 3 --workers 4" \
        "good deploy one --clean --clean"
    do
        # shellcheck disable=SC2086
        run_argivo valid/execution_plan/optparam-execution-plan.avo $invocation
        assert_status 1
        assert_file_not_exists "$TEST_TMPDIR/optparam-trace"
    done
}

# Test :: Preserve handler failure status and stop the parent command
function test_optparam_parent_keeps_handler_failure_semantics() {
    local expected

    run_argivo valid/execution_plan/optparam-execution-plan.avo failing --enabled --fail
    assert_status 7
    assert_stderr_empty

    run cat "$TEST_TMPDIR/optparam-trace"
    assert_status 0
    expected=$'handler:fail\n'
    assert_stdout "$expected"
}
