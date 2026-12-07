#!/usr/bin/env bash
#
# options_test.bash - command option tests for argivo-cmd

set -Eeuo pipefail

suite "Command options"

# Test :: Execute long and aliased options before their parent
function test_option_names_order_and_state() {
    local expected

    run_argivo valid/options/options.avo parent --alpha
    assert_status 0
    expected=$'alpha\nparent:alpha\n'
    assert_stdout "$expected"

    run_argivo valid/options/options.avo parent -a
    assert_status 0
    expected=$'alpha\nparent:alpha\n'
    assert_stdout "$expected"

    run_argivo valid/options/options.avo parent --with-value custom
    assert_status 0
    expected=$'value:custom\nparent:custom\n'
    assert_stdout "$expected"

    run_argivo valid/options/options.avo parent --with-value custom --alpha
    assert_status 0
    expected=$'value:custom\nalpha\nparent:alpha\n'
    assert_stdout "$expected"
}

# Test :: Apply default and optional option values
function test_option_default_and_optional_values() {
    local expected

    run_argivo valid/options/options.avo parent --default-count
    assert_status 0
    expected=$'count:3\nparent:3\n'
    assert_stdout "$expected"

    run_argivo valid/options/options.avo parent --optional-mode
    assert_status 0
    expected=$'mode:<>\nparent:\n'
    assert_stdout "$expected"

    run_argivo valid/options/options.avo parent --default-count invalid
    assert_status 1
    expected="parameter 'count' must be a valid natural"
    assert_stdout_contains "$expected"
}

# Test :: Accept negative values only for typed numeric option parameters
function test_negative_numeric_option_values() {
    local expected

    run_argivo valid/options/options.avo parent --offset -3
    assert_status 0
    expected=$'offset:-3\nparent:-3\n'
    assert_stdout "$expected"
    assert_stderr_empty

    run_argivo valid/options/options.avo parent --offset -3 --alpha
    assert_status 0
    expected=$'offset:-3\nalpha\nparent:alpha\n'
    assert_stdout "$expected"
    assert_stderr_empty

    run_argivo valid/options/options.avo parent --with-value -3
    assert_status 1
    expected="missing arguments for option: with-value"
    assert_stdout_contains "$expected"
}

# Test :: Keep option state scoped to each repeated parent occurrence
function test_options_on_repeated_parent_commands() {
    local expected

    run_argivo valid/options/options-repeated-command.avo \
        parent --set-value one parent --set-value two
    assert_status 0
    expected=$'option:one\nparent:one\noption:two\nparent:two\n'
    assert_stdout "$expected"
}

# Test :: Reject malformed, missing, duplicate, orphaned, and wrong-parent options
function test_option_failures() {
    local expected
    local fixture_path
    fixture_path="$(fixture valid/options/options.avo)"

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
        expected="error:"
        assert_stdout_contains "$expected"
        assert_stderr_empty
    done

    run_argivo valid/options/options-multiple-parents.avo first_parent --second-one
    assert_status 1
    expected="unknown option"
    assert_stdout_contains "$expected"
}

# Test :: Resolve declarative option defaults and supplied values positionally
function test_optparam_defaults_and_supplied_values() {
    local expected

    run_argivo valid/options/optparams.avo deploy production
    assert_status 0
    expected=$'deploy:argc=6:environment=production:release=stable:'
    expected+=$'note=<>:clean=false:workers=2:label=standard:global=initial\n'
    assert_stdout "$expected"
    assert_stderr_empty

    run_argivo valid/options/optparams.avo deploy production candidate memo \
        --workers 4 --clean --label custom
    assert_status 0
    expected=$'deploy:argc=6:environment=production:release=candidate:'
    expected+=$'note=<memo>:clean=true:workers=4:label=custom:global=initial\n'
    assert_stdout "$expected"
    assert_stderr_empty

    run_argivo valid/options/optparams.avo deploy production --workers --label
    assert_status 0
    expected=$'deploy:argc=6:environment=production:release=stable:'
    expected+=$'note=<>:clean=false:workers=2:label=standard:global=initial\n'
    assert_stdout "$expected"
    assert_stderr_empty
}

# Test :: Normalise implicit and explicit declarative boolean values
function test_boolean_optparam_values() {
    local value expected

    for value in true false; do
        expected="$value"
        run_argivo valid/options/optparams.avo boolean_value --clean "$value"
        assert_status 0
        expected="clean=$expected"$'\n'
        assert_stdout "$expected"
        assert_stderr_empty
    done

    run_argivo valid/options/optparams.avo boolean_value
    assert_status 0
    expected=$'clean=false\n'
    assert_stdout "$expected"

    run_argivo valid/options/optparams.avo boolean_value --clean
    assert_status 0
    expected=$'clean=true\n'
    assert_stdout "$expected"
}

# Test :: Keep declarative delivery order independent from CLI order
function test_optparam_cli_order_does_not_change_positional_order() {
    local expected

    run_argivo valid/options/optparams.avo ordered --first one --second two --enabled
    assert_status 0
    expected=$'one:two:true\n'
    assert_stdout "$expected"
    assert_stderr_empty

    run_argivo valid/options/optparams.avo ordered --enabled --second two --first one
    assert_status 0
    expected=$'one:two:true\n'
    assert_stdout "$expected"
    assert_stderr_empty
}

# Test :: Isolate declarative values across repeats while preserving global state
function test_optparam_occurrence_isolation_and_global_state() {
    local expected

    run_argivo valid/options/optparams.avo deploy staging --workers 4 deploy production
    assert_status 0
    expected=$'deploy:argc=6:environment=staging:release=stable:'
    expected+=$'note=<>:clean=false:workers=4:label=standard:global=initial\n'
    expected+=$'deploy:argc=6:environment=production:release=stable:'
    expected+=$'note=<>:clean=false:workers=2:label=standard:global=initial\n'
    assert_stdout "$expected"
    assert_stderr_empty

    run_argivo valid/options/optparams.avo set_global deploy production --clean
    assert_status 0
    expected=$'global:set\n'
    expected+=$'deploy:argc=6:environment=production:release=stable:'
    expected+=$'note=<>:clean=true:workers=2:label=standard:global=shared\n'
    assert_stdout "$expected"
    assert_stderr_empty
}

# Test :: Run executable handlers in CLI order alongside declarative options
function test_handlers_and_optparams_coexist() {
    local expected

    run_argivo valid/options/optparams.avo \
        handled --workers 4 --first-handler --clean --second-handler
    assert_status 0
    expected=$'handler:first\nhandler:second\nhandled:clean=true:workers=4\n'
    assert_stdout "$expected"
    assert_stderr_empty
}

# Test :: Reject invalid and duplicate declarative option values
function test_optparam_invocation_failures() {
    local expected
    local invocation

    for invocation in \
        "boolean_value --clean maybe" \
        "deploy production --workers invalid" \
        "deploy production --workers 3 --workers 4" \
        "boolean_value --clean --clean"
    do
        # shellcheck disable=SC2086
        run_argivo valid/options/optparams.avo $invocation
        assert_status 1
        expected="error:"
        assert_stdout_contains "$expected"
        assert_stderr_empty
    done
}
