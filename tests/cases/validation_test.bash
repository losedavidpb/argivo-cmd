#!/usr/bin/env bash
#
# validation_test.bash - script validation tests for argivo-cmd

set -Eeuo pipefail

suite "Script validation"

# Test :: Accept the minimal script
function test_minimal_script_is_valid() {
    local expected

    check_argivo valid/validation/minimal.avo
    assert_status 0
    expected="No issues found"
    assert_stdout_contains "$expected"
    assert_stderr_empty
}

# Test :: Accept every supported scanner layout and annotation shape
function test_supported_structures_are_valid() {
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
        assert_status 0
        expected="No issues found"
        assert_stdout_contains "$expected"
        assert_stderr_empty
    done
}

# Test :: Reject every malformed structural or semantic declaration
function test_invalid_declarations_are_rejected() {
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
        assert_status 1
        expected="error:"
        assert_stdout_contains "$expected"
        assert_stderr_empty
    done
}

# Test :: Accept declarative option metadata in both supported property orders
function test_optparam_metadata_orders_are_valid() {
    local expected

    check_argivo valid/options/optparams.avo
    assert_status 0
    expected="No issues found"
    assert_stdout_contains "$expected"
    assert_stderr_empty
}

# Test :: Accept parameter metadata in every supported order
function test_parameter_metadata_order_is_valid() {
    local expected

    check_argivo valid/parameters/parameter-metadata-order.avo
    assert_status 0
    expected="No issues found"
    assert_stdout_contains "$expected"
    assert_stderr_empty
}

# Test :: Reject a default value declared without a parameter type
function test_default_without_type_is_rejected() {
    local expected

    check_argivo invalid/parameters/param-default-without-type.avo
    assert_status 1
    expected="error: default value 'item' declared without a parameter type for 'value'"
    assert_stdout_contains "$expected"
    assert_stderr_empty
}

# Test :: Preserve function boundaries across multiline quoted strings
function test_multiline_quote_scanner_preserves_function_boundaries() {
    local expected

    check_argivo valid/validation/scanner-multiline-quotes.avo
    assert_status 0
    expected="No issues found"
    assert_stdout_contains "$expected"
    assert_stderr_empty
}

# Test :: Reject a function whose name only starts with main
function test_main_prefix_is_not_a_valid_entry_point() {
    local expected

    check_argivo invalid/validation/missing-main-prefix.avo
    assert_status 1
    expected="error: missing main function"
    assert_stdout_contains "$expected"
    assert_stderr_empty
}

# Test :: Reject deliberate Bash syntax errors
function test_invalid_bash_is_rejected() {
    local expected

    check_argivo invalid/validation/invalid-bash.avo
    assert_status 1
    expected="error: invalid Bash syntax"
    assert_stdout_contains "$expected"
    assert_stderr_empty
}

# Test :: Bypass normal checking only when check=false is explicit
function test_check_false_bypasses_normal_execution_validation() {
    local expected

    run_argivo invalid/validation/check-disabled-annotation.avo
    assert_status 0
    expected=$'checker bypassed\n'
    assert_stdout "$expected"
    assert_stderr_empty

    check_argivo invalid/validation/check-disabled-annotation.avo
    assert_status 1
    expected="unsupported annotation or directive"
    assert_stdout_contains "$expected"
}

# Test :: Execute an explicit command without main only when checking is disabled
function test_check_false_missing_main_behaviour() {
    local expected

    run_argivo invalid/validation/check-disabled-missing-main.avo available
    assert_status 0
    expected=$'available\n'
    assert_stdout "$expected"

    run_argivo invalid/validation/check-disabled-missing-main.avo
    assert_status 1
    expected=$'error: no command provided\n'
    assert_stdout "$expected"

    check_argivo invalid/validation/check-disabled-missing-main.avo
    assert_status 1
    expected="error: missing main function"
    assert_stdout_contains "$expected"
}
