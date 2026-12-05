#!/usr/bin/env bash
#
# execution_plan_test.bash - execution-plan tests for argivo-cmd

set -Eeuo pipefail

suite "Execution planning"

# Test :: Preserve argument and option alignment across requirements and repeats
function test_complete_plan_order_and_alignment() {
    run_argivo valid/execution-plan.avo prepare ready deploy one two --tag blue deploy three
    assert_status 0
    assert_stderr_empty
    assert_stdout_empty
    assert_file_exists "$TEST_TMPDIR/trace"

    run cat "$TEST_TMPDIR/trace"
    assert_stdout $'prepare:ready\ntag:blue\ndeploy:one:two\ndeploy:three:\n'
}

# Test :: Execute an automatically inserted requirement once
function test_automatic_requirement_executes_once() {
    run_argivo valid/execution-plan.avo deploy one
    assert_status 0

    run cat "$TEST_TMPDIR/trace"
    assert_stdout $'prepare:auto\ndeploy:one:\n'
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
        run_argivo valid/execution-plan-atomicity.avo $invocation
        assert_status 1
        assert_file_not_exists "$TEST_TMPDIR/atomic"
    done
}
