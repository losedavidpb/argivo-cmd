#!/usr/bin/env bash
#
# options_test.bash - command option tests for argivo-cmd

set -Eeuo pipefail

suite "Command options"

# Test :: Execute long and aliased options before their parent
function test_option_names_order_and_state() {
    run_argivo valid/options.avo parent --alpha
    assert_status 0
    assert_stdout $'alpha\nparent:alpha\n'

    run_argivo valid/options.avo parent -a
    assert_status 0
    assert_stdout $'alpha\nparent:alpha\n'

    run_argivo valid/options.avo parent --with-value custom
    assert_status 0
    assert_stdout $'value:custom\nparent:custom\n'

    run_argivo valid/options.avo parent --with-value custom --alpha
    assert_status 0
    assert_stdout $'value:custom\nalpha\nparent:alpha\n'
}

# Test :: Apply default and optional option values
function test_option_default_and_optional_values() {
    run_argivo valid/options.avo parent --default-count
    assert_status 0
    assert_stdout $'count:3\nparent:3\n'

    run_argivo valid/options.avo parent --optional-mode
    assert_status 0
    assert_stdout $'mode:<>\nparent:\n'

    run_argivo valid/options.avo parent --default-count invalid
    assert_status 1
    assert_stdout_contains "parameter 'count' must be a valid natural"
}

# Test :: Accept negative values only for typed numeric option parameters
function test_negative_numeric_option_values() {
    run_argivo valid/options.avo parent --offset -3
    assert_status 0
    assert_stdout $'offset:-3\nparent:-3\n'
    assert_stderr_empty

    run_argivo valid/options.avo parent --offset -3 --alpha
    assert_status 0
    assert_stdout $'offset:-3\nalpha\nparent:alpha\n'
    assert_stderr_empty

    run_argivo valid/options.avo parent --with-value -3
    assert_status 1
    assert_stdout_contains "missing arguments for option: with-value"
}

# Test :: Keep option state scoped to each repeated parent occurrence
function test_options_on_repeated_parent_commands() {
    run_argivo valid/options-repeated-command.avo parent --set-value one parent --set-value two
    assert_status 0
    assert_stdout $'option:one\nparent:one\noption:two\nparent:two\n'
}

# Test :: Reject malformed, missing, duplicate, orphaned, and wrong-parent options
function test_option_failures() {
    local fixture_path
    fixture_path="$(fixture valid/options.avo)"

    local -a invocations=(
        "--alpha"
        "parent --"
        "parent -"
        "parent --bad_name"
        "parent -bad-name"
        "parent --unknown"
        "parent --alpha --alpha"
        "parent --with-value"
    )

    local invocation

    for invocation in "${invocations[@]}"; do
        # shellcheck disable=SC2086
        run "$ARGIVO_TEST_BIN" "$fixture_path" $invocation
        assert_status 1
        assert_stdout_contains "error:"
        assert_stderr_empty
    done

    run_argivo valid/options-multiple-parents.avo first_parent --second-one
    assert_status 1
    assert_stdout_contains "unknown option"
}
