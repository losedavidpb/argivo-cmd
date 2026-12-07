#!/usr/bin/env bash
#
# parameters_test.bash - command parameter tests for argivo

load ../test.bash

# Handle required, defaulted, optional, and mixed parameters
function test_parameter_shapes() { # @test
    local expected

    run_argivo valid/parameters/parameters.avo required "two words"
    assert_success
    expected=$'argc=1 value=<two words>\n'
    assert_output "$expected"

    run_argivo valid/parameters/parameters.avo defaulted
    assert_success
    expected=$'argc=1 value=<fallback>\n'
    assert_output "$expected"

    run_argivo valid/parameters/parameters.avo optional
    assert_success
    expected=$'argc=1 value=<>\n'
    assert_output "$expected"

    run_argivo valid/parameters/parameters.avo mixed first
    assert_success
    expected=$'argc=3 first=<first> second=<middle> third=<>\n'
    assert_output "$expected"
}

# Preserve an explicitly empty command parameter value
function test_explicit_empty_parameter_value() { # @test
    local expected

    run_argivo valid/parameters/parameters.avo required ""
    assert_success
    expected=$'argc=1 value=<>\n'
    assert_output "$expected"
    assert_stderr ""
}

# Reject missing and surplus arguments
function test_parameter_arity_errors() { # @test
    local expected

    run_argivo valid/parameters/parameters.avo required
    assert_failure 1
    expected="error: missing arguments for command: required"
    assert_output --partial "$expected"

    run_argivo valid/commands/commands.avo one two
    assert_failure 1
    expected="error: unexpected argument: two"
    assert_output --partial "$expected"
}

# Accept representative values for every built-in type
function test_builtin_types_accept_values() { # @test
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
        assert_success
        assert_stderr ""
    done
}

# Reject representative invalid values for every constrained type
function test_builtin_types_reject_values() { # @test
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
        assert_failure 1
        expected="must be a valid"
        assert_output --partial "$expected"
    done
}

# Treat option-looking and command-looking tokens as boundaries
function test_parameter_token_boundaries() { # @test
    local expected
    local boundary

    for boundary in command_name alias_name; do
        run_argivo valid/parameters/parameter-token-boundaries.avo token "$boundary"
        assert_failure 1
        expected="missing arguments"
        assert_output --partial "$expected"
    done

    run_argivo valid/parameters/parameter-token-boundaries.avo token --literal
    assert_failure 1
    expected="missing arguments"
    assert_output --partial "$expected"
}

# Accept a negative number as a typed parameter value
function test_negative_typed_parameter_value() { # @test
    local -a cases=(
        "negative -3 <-3>"
        "negative_number -3.5 <-3.5>"
        "negative_float -3.5 <-3.5>"
    )
    local row command value expected

    for row in "${cases[@]}"; do
        read -r command value expected <<< "$row"
        run_argivo valid/parameters/parameter-token-boundaries.avo "$command" "$value"
        assert_success
        assert_output "$expected"$'\n'
        assert_stderr ""
    done

    run_argivo valid/parameters/parameter-token-boundaries.avo negative_text -3
    assert_failure 1
    expected="missing arguments"
    assert_output --partial "$expected"

    run_argivo valid/parameters/parameter-token-boundaries.avo negative_with_tail -3 tail
    assert_success
    expected=$'<-3>:<tail>\n'
    assert_output "$expected"
    assert_stderr ""
}

# Execute parameters whose metadata uses different declaration orders
function test_parameter_metadata_order_execution() { # @test
    local expected

    run_argivo valid/parameters/parameter-metadata-order.avo inspect --configure
    assert_success
    expected=$'configure:seven:eight\ninspect:one:two:three:four:five:six\n'
    assert_output "$expected"
    assert_stderr ""
}
