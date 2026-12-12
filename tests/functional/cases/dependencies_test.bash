#!/usr/bin/env bash
#
# dependencies_test.bash - command dependency tests for argivo

load ../test.bash

# Insert public requirements and preserve stable transitive order
function test_automatic_and_transitive_requirements() { # @test
    local expected

    expected=$'base\nmiddle\ntop\n'

    run_argivo valid/dependencies/dependencies.avo top

    assert_success
    assert_output "$expected"

    expected=$'base\ndefaulted:default\noptional:<>\nmultiple\n'

    run_argivo valid/dependencies/dependencies.avo multiple

    assert_success
    assert_output "$expected"

    expected=$'base\nmiddle\nannounce\ntop\ntop\n'

    run_argivo valid/dependencies/dependencies.avo t --announce t

    assert_success
    assert_output "$expected"
}

# Stop dependants after a required command fails
function test_requirement_failure_stops_dependant() { # @test
    local expected

    expected=$'failing-base\n'

    run_argivo valid/dependencies/dependencies.avo needs_failure

    assert_failure 9
    assert_output "$expected"
}

# Insert hidden and private requirements with inferred values
function test_internal_requirements() { # @test
    local expected

    expected=$'hidden-plain\nhidden-default:hidden-default\nprivate-optional:<>\nrun\n'

    run_argivo valid/dependencies/internal-dependencies.avo run

    assert_success
    assert_output "$expected"
}

# Require explicitly supplied parameterised dependencies to appear first
function test_explicit_requirement_order() { # @test
    local expected

    expected=$'mandatory:value\nneeds-mandatory\n'

    run_argivo valid/dependencies/dependencies.avo mandatory value needs_mandatory

    assert_success
    assert_output "$expected"

    expected="provided explicitly"

    run_argivo valid/dependencies/dependencies.avo needs_mandatory

    assert_failure 1
    assert_output ""
    assert_stderr --partial "$expected"

    expected="requires 'base' to appear before it"

    run_argivo valid/dependencies/dependencies.avo top base

    assert_failure 1
    assert_output ""
    assert_stderr --partial "$expected"
}

# Reject invalid internal requirements and dependency cycles
function test_invalid_dependency_declarations() { # @test
    local expected
    local fixture_name

    local -a fixtures=(
        dependency-hidden-mandatory-parameter
        dependency-private-mandatory-parameter
        dependency-self-cycle
        dependency-direct-cycle
        dependency-indirect-cycle
    )

    expected="error:"

    for fixture_name in "${fixtures[@]}"; do
        check_argivo "invalid/dependencies/$fixture_name.avo"

        assert_failure 1
        assert_output ""
        assert_stderr --partial "$expected"
    done
}

# Give explicit and inserted requirements independent declarative values
function test_requirement_optparam_values() { # @test
    local expected

    expected=$'prepare:refresh=false:source=cache\ntop:prepared=cache\n'

    run_argivo valid/dependencies/optparam-dependencies.avo top

    assert_success
    assert_output "$expected"
    assert_stderr ""

    expected=$'prepare:refresh=true:source=live\ntop:prepared=live\n'

    run_argivo valid/dependencies/optparam-dependencies.avo prepare --refresh --source live top

    assert_success
    assert_output "$expected"
    assert_stderr ""

    expected=$'prepare:refresh=false:source=cache\ntop:prepared=cache\n'
    expected+=$'prepare:refresh=false:source=fresh\n'

    run_argivo valid/dependencies/optparam-dependencies.avo top prepare --source fresh

    assert_success
    assert_output "$expected"
    assert_stderr ""
}

# Insert quoted parameter and declarative-option defaults for requirements
function test_requirement_quoted_defaults() { # @test
    local expected

    run_argivo valid/dependencies/quoted-defaults.avo publish

    assert_success

    expected=$'prepare:argc=2 message=<prepare workspace> source=<release candidate>\n'
    expected+=$'publish:prepared=<prepare workspace|release candidate>\n'

    assert_output "$expected"
    assert_stderr ""
}
