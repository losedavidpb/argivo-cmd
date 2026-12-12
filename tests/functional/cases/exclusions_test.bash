#!/usr/bin/env bash
#
# exclusions_test.bash - exclusion-group tests for argivo

load ../test.bash

# Execute independent and repeated commands
function test_independent_commands() { # @test
    local expected

    run_argivo valid/exclusions/exclusions.avo red neutral neutral

    assert_success

    expected=$'red\nneutral\nneutral\n'
    assert_output "$expected"
}

# Reject command conflicts across one or multiple groups
function test_command_exclusion_conflicts() { # @test
    local expected

    run_argivo valid/exclusions/exclusions.avo red blue

    assert_failure 1

    expected="exclusion group conflict: colour"
    assert_output ""
    assert_stderr --partial "$expected"

    run_argivo valid/exclusions/exclusions.avo blue orange

    assert_failure 1

    expected="exclusion group conflict: warm"
    assert_output ""
    assert_stderr --partial "$expected"

    run_argivo valid/exclusions/exclusions.avo red red

    assert_failure 1

    expected="exclusion group conflict: colour"
    assert_output ""
    assert_stderr --partial "$expected"
}

# Scope option exclusion groups to one parent occurrence
function test_option_exclusion_scoping() { # @test
    local expected

    run_argivo valid/exclusions/option-exclusions.avo first --fast first --safe second --local-mode

    assert_success

    expected=$'fast\nfirst\nsafe\nfirst\nlocal\nsecond\n'
    assert_output "$expected"

    run_argivo valid/exclusions/option-exclusions.avo first --fast --safe

    assert_failure 1

    expected="option exclusion group conflict"
    assert_output ""
    assert_stderr --partial "$expected"
}

# Keep same-named option groups independent across parents and namespaces
function test_unrelated_exclusion_namespaces() { # @test
    local expected

    run_argivo valid/exclusions/option-exclusions.avo first --fast second --local-mode

    assert_success

    run_argivo valid/exclusions/dependency-exclusions.avo deploy

    assert_failure 1

    expected="exclusion group conflict"
    assert_output ""
    assert_stderr --partial "$expected"
}

# Resolve declarative exclusion groups per command occurrence
function test_optparam_exclusion_scoping() { # @test
    local expected

    run_argivo valid/exclusions/optparam-exclusions.avo

    assert_success

    expected=$'main:false:false\n'
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/exclusions/optparam-exclusions.avo \
        render --json --compact render --yaml export --json

    assert_success

    expected=$'render:true:false:true\nrender:false:true:false\nexport:true:false\n'
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/exclusions/optparam-exclusions.avo --json

    assert_success

    expected=$'main:true:false\n'
    assert_output "$expected"
    assert_stderr ""
}

# Reject declarative and mixed option exclusion conflicts atomically
function test_optparam_exclusion_conflicts() { # @test
    local expected
    local invocation

    for invocation in \
        "--json --yaml" \
        "--json false --yaml false" \
        "render --json --yaml" \
        "render --json --xml" \
        "render --xml --yaml"
    do
        # shellcheck disable=SC2086
        run_argivo valid/exclusions/optparam-exclusions.avo $invocation

        assert_failure 1

        expected="error: option exclusion group conflict"
        assert_output ""
        assert_stderr --partial "$expected"
    done
}
