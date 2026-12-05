#!/usr/bin/env bash
#
# validation_test.bash - script validation tests for argivo-cmd

set -Eeuo pipefail

suite "Script validation"

# Test :: Accept the minimal script
function test_minimal_script_is_valid() {
    check_argivo valid/minimal.avo
    assert_status 0
    assert_stdout_contains "No issues found"
    assert_stderr_empty
}

# Test :: Accept every supported scanner layout and annotation shape
function test_supported_structures_are_valid() {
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
        check_argivo "valid/$name.avo"
        assert_status 0
        assert_stdout_contains "No issues found"
        assert_stderr_empty
    done
}

# Test :: Reject every malformed structural or semantic declaration
function test_invalid_declarations_are_rejected() {
    local -a names=(
        missing-shebang wrong-shebang missing-main missing-main-comment
        function-missing-opening-brace function-invalid-opening-brace duplicate-function
        annotation-orphaned annotation-unsupported annotation-inside-function
        directive-after-code directive-missing-value directive-malformed-assignment
        directive-duplicate directive-unsupported directive-invalid-check
        directive-invalid-version directive-incompatible-version desc-missing-value
        desc-duplicate param-missing-value param-invalid-name
        param-duplicate param-duplicate-type param-duplicate-default
        param-duplicate-optional param-malformed-type param-malformed-default
        param-unknown-metadata param-unknown-type
        param-invalid-default alias-missing-value
        alias-invalid-name alias-duplicate-annotation alias-duplicate-value
        alias-reserved-help alias-existing-command alias-future-command
        alias-hidden-command alias-private-command hidden-with-value
        hidden-duplicate option-missing-parent option-invalid-parent-name
        option-duplicate option-unknown-parent option-main-parent
        option-hidden-parent option-private-parent option-private-function
        option-hidden option-requirement example-missing-value
        exclusion-missing-value exclusion-invalid-list
        exclusion-duplicate-annotation exclusion-duplicate-group
        requirement-missing-value requirement-invalid-list
        requirement-duplicate-annotation requirement-duplicate-command
        requirement-unknown-command main-alias main-hidden main-option
        main-exclusion main-requirement reserved-help-command
    )

    local name

    for name in "${names[@]}"; do
        check_argivo "invalid/$name.avo"
        assert_status 1
        assert_stdout_contains "error:"
        assert_stderr_empty
    done
}

# Test :: Accept parameter metadata in every supported order
function test_parameter_metadata_order_is_valid() {
    check_argivo valid/parameter-metadata-order.avo
    assert_status 0
    assert_stdout_contains "No issues found"
    assert_stderr_empty
}

# Test :: Reject a default value declared without a parameter type
function test_default_without_type_is_rejected() {
    check_argivo invalid/param-default-without-type.avo
    assert_status 1
    assert_stdout_contains "error: default value 'item' declared without a parameter type for 'value'"
    assert_stderr_empty
}

# Test :: Preserve function boundaries across multiline quoted strings
function test_multiline_quote_scanner_preserves_function_boundaries() {
    check_argivo valid/scanner-multiline-quotes.avo
    assert_status 0
    assert_stdout_contains "No issues found"
    assert_stderr_empty
}

# Test :: Reject a function whose name only starts with main
function test_main_prefix_is_not_a_valid_entry_point() {
    check_argivo invalid/missing-main-prefix.avo
    assert_status 1
    assert_stdout_contains "error: missing main function"
    assert_stderr_empty
}

# Test :: Reject deliberate Bash syntax errors
function test_invalid_bash_is_rejected() {
    check_argivo invalid/invalid-bash.avo
    assert_status 1
    assert_stdout_contains "error: invalid Bash syntax"
    assert_stderr_empty
}

# Test :: Bypass normal checking only when check=false is explicit
function test_check_false_bypasses_normal_execution_validation() {
    run_argivo invalid/check-disabled-annotation.avo
    assert_status 0
    assert_stdout $'checker bypassed\n'
    assert_stderr_empty

    check_argivo invalid/check-disabled-annotation.avo
    assert_status 1
    assert_stdout_contains "unsupported annotation or directive"
}

# Test :: Execute an explicit command without main only when checking is disabled
function test_check_false_missing_main_behaviour() {
    run_argivo invalid/check-disabled-missing-main.avo available
    assert_status 0
    assert_stdout $'available\n'

    run_argivo invalid/check-disabled-missing-main.avo
    assert_status 1
    assert_stdout $'error: no command provided\n'

    check_argivo invalid/check-disabled-missing-main.avo
    assert_status 1
    assert_stdout_contains "error: missing main function"
}
