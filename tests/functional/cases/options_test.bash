#!/usr/bin/env bash
#
# options_test.bash - command option tests for argivo

load ../test.bash

# Execute long and aliased options before their parent
function test_option_names_order_and_state() { # @test
    local expected

    run_argivo valid/options/options.avo parent --alpha

    assert_success

    expected=$'alpha\nparent:alpha\n'
    assert_output "$expected"

    run_argivo valid/options/options.avo parent -a

    assert_success

    expected=$'alpha\nparent:alpha\n'
    assert_output "$expected"

    run_argivo valid/options/options.avo parent --with-value custom

    assert_success

    expected=$'value:custom\nparent:custom\n'
    assert_output "$expected"

    run_argivo valid/options/options.avo parent --with-value custom --alpha

    assert_success

    expected=$'value:custom\nalpha\nparent:alpha\n'
    assert_output "$expected"
}

# Apply default and optional option values
function test_option_default_and_optional_values() { # @test
    local expected

    run_argivo valid/options/options.avo parent --default-count

    assert_success

    expected=$'count:3\nparent:3\n'
    assert_output "$expected"

    run_argivo valid/options/options.avo parent --optional-mode

    assert_success

    expected=$'mode:<>\nparent:\n'
    assert_output "$expected"

    run_argivo valid/options/options.avo parent --default-count invalid

    assert_failure 1

    expected="parameter 'count' must be a valid natural"
    assert_output ""
    assert_stderr --partial "$expected"
}

# Accept negative values only for typed numeric option parameters
function test_negative_numeric_option_values() { # @test
    local expected

    run_argivo valid/options/options.avo parent --offset -3

    assert_success

    expected=$'offset:-3\nparent:-3\n'
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/options/options.avo parent --offset -3 --alpha

    assert_success

    expected=$'offset:-3\nalpha\nparent:alpha\n'
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/options/options.avo parent --with-value -3

    assert_failure 1

    expected="missing arguments for option: with-value"
    assert_output ""
    assert_stderr --partial "$expected"
}

# Keep option state scoped to each repeated parent occurrence
function test_options_on_repeated_parent_commands() { # @test
    local expected

    run_argivo valid/options/options-repeated-command.avo \
        parent --set-value one parent --set-value two

    assert_success

    expected=$'option:one\nparent:one\noption:two\nparent:two\n'
    assert_output "$expected"
}

# Reject malformed, missing, duplicate, orphaned, and wrong-parent options
function test_option_failures() { # @test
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
        run --separate-stderr --keep-empty-lines \
            "$ARGIVO_TEST_BIN" "$fixture_path" $invocation

        assert_failure 1

        expected="error:"
        assert_output ""
        assert_stderr --partial "$expected"
    done

    run_argivo valid/options/options-multiple-parents.avo first_parent --second-one

    assert_failure 1

    expected="unknown option"
    assert_output ""
    assert_stderr --partial "$expected"
}

# Resolve declarative option defaults and supplied values positionally
function test_optparam_defaults_and_supplied_values() { # @test
    local expected

    run_argivo valid/options/optparams.avo deploy production

    assert_success

    expected=$'deploy:argc=6:environment=production:release=stable:'
    expected+=$'note=<>:clean=false:workers=2:label=standard:global=initial\n'
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/options/optparams.avo deploy production candidate memo \
        --workers 4 --clean --label custom

    assert_success

    expected=$'deploy:argc=6:environment=production:release=candidate:'
    expected+=$'note=<memo>:clean=true:workers=4:label=custom:global=initial\n'
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/options/optparams.avo deploy production --workers --label

    assert_success

    expected=$'deploy:argc=6:environment=production:release=stable:'
    expected+=$'note=<>:clean=false:workers=2:label=standard:global=initial\n'
    assert_output "$expected"
    assert_stderr ""
}

# Normalise implicit and explicit declarative boolean values
function test_boolean_optparam_values() { # @test
    local value expected

    for value in true false; do
        expected="$value"
        run_argivo valid/options/optparams.avo boolean_value --clean "$value"

        assert_success

        expected="clean=$expected"$'\n'
        assert_output "$expected"
        assert_stderr ""
    done

    run_argivo valid/options/optparams.avo boolean_value

    assert_success

    expected=$'clean=false\n'
    assert_output "$expected"

    run_argivo valid/options/optparams.avo boolean_value --clean

    assert_success

    expected=$'clean=true\n'
    assert_output "$expected"
}

# Keep declarative delivery order independent from CLI order
function test_optparam_cli_order_does_not_change_positional_order() { # @test
    local expected

    run_argivo valid/options/optparams.avo ordered --first one --second two --enabled

    assert_success

    expected=$'one:two:true\n'
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/options/optparams.avo ordered --enabled --second two --first one

    assert_success

    expected=$'one:two:true\n'
    assert_output "$expected"
    assert_stderr ""
}

# Isolate declarative values across repeats while preserving global state
function test_optparam_occurrence_isolation_and_global_state() { # @test
    local expected

    run_argivo valid/options/optparams.avo deploy staging --workers 4 deploy production

    assert_success

    expected=$'deploy:argc=6:environment=staging:release=stable:'
    expected+=$'note=<>:clean=false:workers=4:label=standard:global=initial\n'
    expected+=$'deploy:argc=6:environment=production:release=stable:'
    expected+=$'note=<>:clean=false:workers=2:label=standard:global=initial\n'
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/options/optparams.avo set_global deploy production --clean

    assert_success

    expected=$'global:set\n'
    expected+=$'deploy:argc=6:environment=production:release=stable:'
    expected+=$'note=<>:clean=true:workers=2:label=standard:global=shared\n'
    assert_output "$expected"
    assert_stderr ""
}

# Run executable handlers in CLI order alongside declarative options
function test_handlers_and_optparams_coexist() { # @test
    local expected

    run_argivo valid/options/optparams.avo \
        handled --workers 4 --first-handler --clean --second-handler

    assert_success

    expected=$'handler:first\nhandler:second\nhandled:clean=true:workers=4\n'
    assert_output "$expected"
    assert_stderr ""
}

# Reject invalid and duplicate declarative option values
function test_optparam_invocation_failures() { # @test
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

        assert_failure 1

        expected="error:"
        assert_output ""
        assert_stderr --partial "$expected"
    done
}

# Resolve declarative options on main with the same runtime rules
function test_main_optparam_resolution() { # @test
    local expected

    check_argivo valid/options/main-optparams.avo

    assert_success

    expected="No issues found"
    assert_output ""
    assert_stderr --partial "$expected"

    run_argivo valid/options/main-optparams.avo

    assert_success

    expected=$'input=default:verbose=false:count=2\n'
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/options/main-optparams.avo --count 4 --verbose

    assert_success

    expected=$'input=default:verbose=true:count=4\n'
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/options/main-optparams.avo custom --count -3 --verbose false

    assert_success

    expected=$'input=custom:verbose=false:count=-3\n'
    assert_output "$expected"
    assert_stderr ""
}

# Reject invalid and duplicate declarative options on main
function test_main_optparam_failures() { # @test
    local expected
    local invocation

    for invocation in \
        "--count invalid" \
        "--count 3 --count 4" \
        "--verbose maybe"
    do
        # shellcheck disable=SC2086
        run_argivo valid/options/main-optparams.avo $invocation

        assert_failure 1

        expected="error:"
        assert_output ""
        assert_stderr --partial "$expected"
    done
}

# Resolve quoted and empty declarative option defaults positionally
function test_quoted_optparam_defaults() { # @test
    local expected

    run_argivo valid/options/quoted-defaults.avo

    assert_success

    expected=$'main:argc=1 audience=<Canary Islands team>\n'
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/options/quoted-defaults.avo --audience "Irish team"

    assert_success

    expected=$'main:argc=1 audience=<Irish team>\n'
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/options/quoted-defaults.avo publish

    assert_success

    expected=$'publish:argc=3 target=<registry> label=<release candidate> note=<>\n'
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/options/quoted-defaults.avo publish --label

    assert_success
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/options/quoted-defaults.avo publish --note

    assert_success
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/options/quoted-defaults.avo publish custom --label "final release"

    assert_success

    expected=$'publish:argc=3 target=<custom> label=<final release> note=<>\n'
    assert_output "$expected"
    assert_stderr ""
}

# Isolate quoted defaults across repeated command occurrences
function test_quoted_optparam_defaults_on_repeated_commands() { # @test
    local expected

    run_argivo valid/options/quoted-defaults.avo \
        publish --label "first release" publish --label

    assert_success

    expected=$'publish:argc=3 target=<registry> label=<first release> note=<>\n'
    expected+=$'publish:argc=3 target=<registry> label=<release candidate> note=<>\n'
    assert_output "$expected"
    assert_stderr ""
}

# Keep executable handlers compatible with quoted declarative defaults
function test_quoted_optparam_defaults_with_handlers() { # @test
    local expected

    run_argivo valid/options/quoted-defaults.avo handled --announce

    assert_success

    expected=$'handler:announce message=<announcement text>\n'
    expected+=$'handled:argc=1 label=<handler default>\n'
    assert_output "$expected"
    assert_stderr ""
}
