#!/usr/bin/env bash
#
# validation_test.bash - script validation tests for argivo

load ../test.bash

# Accept the minimal script
function test_minimal_script_is_valid() { # @test
    local expected

    check_argivo valid/validation/minimal.avo

    assert_success

    expected="No issues found"
    assert_output --partial "$expected"
    assert_stderr ""
}

# Accept every supported scanner layout and annotation shape
function test_supported_structures_are_valid() { # @test
    local expected
    local name

    local -a fixtures=(
        function-declarations
        scanner-constructs
        scanner-heredoc
        directive-check-true
        directive-version-current
        directive-version-compatible
        annotations
    )

    for name in "${fixtures[@]}"; do
        check_argivo "valid/validation/$name.avo"

        assert_success

        expected="No issues found"
        assert_output --partial "$expected"
        assert_stderr ""
    done
}

# Ignore annotations belonging to a commented function declaration
function test_commented_function_discards_its_annotations() { # @test
    local expected

    check_argivo valid/validation/commented-functions.avo

    assert_success

    expected="No issues found"
    assert_output --partial "$expected"
    assert_stderr ""

    run_argivo valid/validation/commented-functions.avo

    assert_success
    assert_output ""
    assert_stderr ""
}

# Reject every malformed structural or semantic declaration
function test_invalid_declarations_are_rejected() { # @test
    local expected
    local -a names=(
        validation/missing-shebang validation/wrong-shebang validation/missing-main
        validation/missing-main-comment validation/function-missing-opening-brace
        validation/function-invalid-opening-brace validation/duplicate-function
        validation/annotation-orphaned validation/annotation-unsupported
        validation/annotation-inside-function validation/directive-after-code
        validation/directive-missing-value validation/directive-malformed-assignment
        validation/directive-duplicate validation/directive-unsupported
        validation/directive-invalid-check validation/directive-invalid-version
        validation/directive-incompatible-version validation/desc-missing-value
        validation/desc-duplicate parameters/param-missing-value parameters/param-invalid-name
        parameters/param-duplicate parameters/param-duplicate-type
        parameters/param-duplicate-default parameters/param-duplicate-optional
        parameters/param-malformed-type parameters/param-malformed-default
        parameters/param-unknown-metadata parameters/param-unknown-type
        parameters/param-invalid-default commands/alias-missing-value
        commands/alias-invalid-name commands/alias-duplicate-annotation
        commands/alias-duplicate-value commands/alias-reserved-help
        commands/alias-existing-command commands/alias-future-command
        commands/alias-hidden-command commands/alias-private-command commands/hidden-with-value
        commands/hidden-duplicate options/option-missing-parent
        options/option-invalid-parent-name options/option-duplicate
        options/option-unknown-parent options/option-main-parent options/option-hidden-parent
        options/option-private-parent options/option-private-function options/option-hidden
        options/option-requirement validation/example-missing-value
        exclusions/exclusion-missing-value exclusions/exclusion-invalid-list
        exclusions/exclusion-duplicate-annotation exclusions/exclusion-duplicate-group
        dependencies/requirement-missing-value dependencies/requirement-invalid-list
        dependencies/requirement-duplicate-annotation dependencies/requirement-duplicate-command
        dependencies/requirement-unknown-command validation/main-alias validation/main-hidden
        validation/main-option validation/main-exclusion validation/main-requirement
        commands/reserved-help-command options/optparam-missing-name
        options/optparam-invalid-name options/optparam-reserved-name options/optparam-duplicate
        options/optparam-missing-default options/optparam-duplicate-default
        options/optparam-malformed-type options/optparam-malformed-default
        options/optparam-unknown-type options/optparam-invalid-default
        options/optparam-boolean-missing-type options/optparam-boolean-default
        options/optparam-alias options/optparam-optional options/optparam-unsupported-property
        options/optparam-metadata-after-description options/optparam-default-whitespace
        options/optparam-after-description-default options/optparam-after-description-type
        parameters/param-after-optparam options/optparam-handler-conflict
        options/optparam-handler-alias-conflict options/optparam-command-conflict
        options/optparam-command-alias-conflict options/optparam-inside-function
        options/optparam-orphaned
    )

    local name

    for name in "${names[@]}"; do
        check_argivo "invalid/$name.avo"

        assert_failure 1

        expected="error:"
        assert_output --partial "$expected"
        assert_stderr ""
    done
}

# Accept declarative option metadata in both supported property orders
function test_optparam_metadata_orders_are_valid() { # @test
    local expected

    check_argivo valid/options/optparams.avo

    assert_success

    expected="No issues found"
    assert_output --partial "$expected"
    assert_stderr ""
}

# Reject invalid or misplaced optparam exclusion metadata
function test_optparam_exclusion_metadata_is_validated() { # @test
    local expected
    local i
    local -a fixtures=(
        optparam-empty-exclusion
        optparam-invalid-exclusion
        optparam-duplicate-exclusion
        optparam-exclusion-after-description
        optparam-exclusion-before-metadata
    )
    local -a diagnostics=(
        "error: invalid @optparam syntax"
        "error: invalid @optparam syntax"
        "error: duplicate @optparam metadata: excl"
        "error: @optparam metadata cannot follow its description"
        "error: @optparam excl metadata must immediately precede its description"
    )

    for ((i = 0; i < ${#fixtures[@]}; i++)); do
        check_argivo "invalid/options/${fixtures[$i]}.avo"

        assert_failure 1

        expected="${diagnostics[$i]}"
        assert_output --partial "$expected"
        assert_stderr ""
    done
}

# Accept parameter metadata in every supported order
function test_parameter_metadata_order_is_valid() { # @test
    local expected

    check_argivo valid/parameters/parameter-metadata-order.avo

    assert_success

    expected="No issues found"
    assert_output --partial "$expected"
    assert_stderr ""
}

# Reject a default value declared without a parameter type
function test_default_without_type_is_rejected() { # @test
    local expected

    check_argivo invalid/parameters/param-default-without-type.avo

    assert_failure 1

    expected="error: default value 'item' declared without a parameter type for 'value'"
    assert_output --partial "$expected"
    assert_stderr ""
}

# Preserve function boundaries across multiline quoted strings
function test_multiline_quote_scanner_preserves_function_boundaries() { # @test
    local expected

    check_argivo valid/validation/scanner-multiline-quotes.avo

    assert_success

    expected="No issues found"
    assert_output --partial "$expected"
    assert_stderr ""
}

# Reject a function whose name only starts with main
function test_main_prefix_is_not_a_valid_entry_point() { # @test
    local expected

    check_argivo invalid/validation/missing-main-prefix.avo

    assert_failure 1

    expected="error: missing main function"
    assert_output --partial "$expected"
    assert_stderr ""
}

# Reject deliberate Bash syntax errors
function test_invalid_bash_is_rejected() { # @test
    local expected

    check_argivo invalid/validation/invalid-bash.avo

    assert_failure 1

    expected="error: invalid Bash syntax"
    assert_output --partial "$expected"
    assert_stderr ""
}

# Bypass normal checking only when check=false is explicit
function test_check_false_bypasses_normal_execution_validation() { # @test
    local expected

    run_argivo invalid/validation/check-disabled-annotation.avo

    assert_success

    expected=$'checker bypassed\n'
    assert_output "$expected"
    assert_stderr ""

    check_argivo invalid/validation/check-disabled-annotation.avo

    assert_failure 1

    expected="unsupported annotation or directive"
    assert_output --partial "$expected"
}

# Execute an explicit command without main only when checking is disabled
function test_check_false_missing_main_behaviour() { # @test
    local expected

    run_argivo invalid/validation/check-disabled-missing-main.avo available

    assert_success

    expected=$'available\n'
    assert_output "$expected"

    run_argivo invalid/validation/check-disabled-missing-main.avo

    assert_failure 1

    expected=$'error: no command provided\n'
    assert_output "$expected"

    check_argivo invalid/validation/check-disabled-missing-main.avo

    assert_failure 1

    expected="error: missing main function"
    assert_output --partial "$expected"
}

# Reject malformed quoted defaults with compatible syntax diagnostics
function test_malformed_quoted_defaults_are_rejected() { # @test
    local expected name
    local -a param_fixtures=(
        param-malformed-default
        param-unterminated-double-default
        param-unterminated-single-default
        param-mismatched-default-quotes
        param-default-quoted-suffix
        param-default-escaped-closing-quote
    )

    for name in "${param_fixtures[@]}"; do
        check_argivo "invalid/parameters/$name.avo"

        assert_failure 1

        expected="error: invalid @param syntax"
        assert_output --partial "$expected"
        assert_stderr ""
    done

    for name in optparam-malformed-default optparam-default-whitespace \
        optparam-unterminated-default
    do
        check_argivo "invalid/options/$name.avo"

        assert_failure 1

        expected="error: invalid @optparam syntax"
        assert_output --partial "$expected"
        assert_stderr ""
    done

    check_argivo invalid/options/optparam-after-description-quoted-default.avo

    assert_failure 1

    expected="error: @optparam metadata cannot follow its description"
    assert_output --partial "$expected"
    assert_stderr ""
}

# Apply existing semantic validation to decoded quoted defaults
function test_quoted_default_semantics_are_validated() { # @test
    local expected

    check_argivo invalid/parameters/param-invalid-quoted-default.avo

    assert_failure 1

    expected="error: invalid default value 'two values' for parameter 'count'"
    assert_output --partial "$expected"
    assert_stderr ""

    check_argivo invalid/parameters/param-empty-natural-default.avo

    assert_failure 1

    expected="error: invalid default value '' for parameter 'count'"
    assert_output --partial "$expected"
    assert_stderr ""

    check_argivo invalid/parameters/param-quoted-default-without-type.avo

    assert_failure 1

    expected="error: default value 'two words' declared without a parameter type for 'value'"
    assert_output --partial "$expected"
    assert_stderr ""

    check_argivo invalid/options/optparam-quoted-boolean-default.avo

    assert_failure 1

    expected="error: boolean @optparam 'clean' cannot declare a default"
    assert_output --partial "$expected"
    assert_stderr ""
}

# Reject duplicate default metadata across quoted and unquoted forms
function test_duplicate_quoted_defaults_are_rejected() { # @test
    local expected

    check_argivo invalid/parameters/param-duplicate-quoted-default.avo

    assert_failure 1

    expected="error: duplicate @param metadata: default"
    assert_output --partial "$expected"
    assert_stderr ""

    check_argivo invalid/options/optparam-duplicate-quoted-default.avo

    assert_failure 1

    expected="error: duplicate @optparam metadata: default"
    assert_output --partial "$expected"
    assert_stderr ""
}
