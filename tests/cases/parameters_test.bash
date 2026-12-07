#!/usr/bin/env bash
#
# parameters_test.bash - command parameter tests for argivo-cmd

set -Eeuo pipefail

suite "Command parameters"

# Test :: Handle required, defaulted, optional, and mixed parameters
function test_parameter_shapes() {
    local expected

    run_argivo valid/parameters/parameters.avo required "two words"
    assert_status 0
    expected=$'argc=1 value=<two words>\n'
    assert_stdout "$expected"

    run_argivo valid/parameters/parameters.avo defaulted
    assert_status 0
    expected=$'argc=1 value=<fallback>\n'
    assert_stdout "$expected"

    run_argivo valid/parameters/parameters.avo optional
    assert_status 0
    expected=$'argc=1 value=<>\n'
    assert_stdout "$expected"

    run_argivo valid/parameters/parameters.avo mixed first
    assert_status 0
    expected=$'argc=3 first=<first> second=<middle> third=<>\n'
    assert_stdout "$expected"
}

# Test :: Preserve an explicitly empty command parameter value
function test_explicit_empty_parameter_value() {
    local expected

    run_argivo valid/parameters/parameters.avo required ""
    assert_status 0
    expected=$'argc=1 value=<>\n'
    assert_stdout "$expected"
    assert_stderr_empty
}

# Test :: Reject missing and surplus arguments
function test_parameter_arity_errors() {
    local expected

    run_argivo valid/parameters/parameters.avo required
    assert_status 1
    expected="error: missing arguments for command: required"
    assert_stdout_contains "$expected"

    run_argivo valid/commands/commands.avo one two
    assert_status 1
    expected="error: unexpected argument: two"
    assert_stdout_contains "$expected"
}

# Test :: Accept representative values for every built-in type
function test_builtin_types_accept_values() {
    mkdir "$TEST_TMPDIR/dir" && : >"$TEST_TMPDIR/file"

    local -a pairs=(
        "text value"
        "number 1.5"
        "natural 0"
        "integer 2"
        "float 2.5"
        "boolean TRUE"
        "path $TEST_TMPDIR/file"
        "file $TEST_TMPDIR/file"
        "directory $TEST_TMPDIR/dir"
        "command_value bash"
    )

    local pair

    for pair in "${pairs[@]}"; do
        # shellcheck disable=SC2086
        run_argivo valid/parameters/parameter-types.avo $pair
        assert_status 0
        assert_stderr_empty
    done
}

# Test :: Reject representative invalid values for every constrained type
function test_builtin_types_reject_values() {
    local expected
    local -a pairs=(
        "number x"
        "natural x"
        "integer 1.2"
        "float 1"
        "boolean maybe"
        "path missing"
        "file missing"
        "directory missing"
        "command_value argivo-command-that-does-not-exist"
    )

    local pair

    for pair in "${pairs[@]}"; do
        # shellcheck disable=SC2086
        run_argivo valid/parameters/parameter-types.avo $pair
        assert_status 1
        expected="must be a valid"
        assert_stdout_contains "$expected"
    done
}

# Test :: Treat option-looking and command-looking tokens as boundaries
function test_parameter_token_boundaries() {
    local expected
    local boundary

    for boundary in command_name alias_name; do
        run_argivo valid/parameters/parameter-token-boundaries.avo token "$boundary"
        assert_status 1
        expected="missing arguments"
        assert_stdout_contains "$expected"
    done

    run_argivo valid/parameters/parameter-token-boundaries.avo token --literal
    assert_status 1
    expected="missing arguments"
    assert_stdout_contains "$expected"
}

# Test :: Accept a negative number as a typed parameter value
function test_negative_typed_parameter_value() {
    local -a cases=(
        "negative -3 <-3>"
        "negative_number -3.5 <-3.5>"
        "negative_float -3.5 <-3.5>"
    )
    local row command value expected

    for row in "${cases[@]}"; do
        read -r command value expected <<< "$row"
        run_argivo valid/parameters/parameter-token-boundaries.avo "$command" "$value"
        assert_status 0
        assert_stdout "$expected"$'\n'
        assert_stderr_empty
    done

    run_argivo valid/parameters/parameter-token-boundaries.avo negative_text -3
    assert_status 1
    expected="missing arguments"
    assert_stdout_contains "$expected"

    run_argivo valid/parameters/parameter-token-boundaries.avo negative_with_tail -3 tail
    assert_status 0
    expected=$'<-3>:<tail>\n'
    assert_stdout "$expected"
    assert_stderr_empty
}

# Test :: Execute parameters whose metadata uses different declaration orders
function test_parameter_metadata_order_execution() {
    local expected

    run_argivo valid/parameters/parameter-metadata-order.avo inspect --configure
    assert_status 0
    expected=$'configure:seven:eight\ninspect:one:two:three:four:five:six\n'
    assert_stdout "$expected"
    assert_stderr_empty
}
