#!/usr/bin/env bash
#
# dependencies_test.bash - command dependency tests for argivo-cmd

set -Eeuo pipefail

suite "Command dependencies"

# Test :: Insert public requirements and preserve stable transitive order
function test_automatic_and_transitive_requirements() {
    local expected

    expected=$'base\nmiddle\ntop\n'

    run_argivo valid/dependencies/dependencies.avo top
    assert_status 0
    assert_stdout "$expected"

    expected=$'base\ndefaulted:default\noptional:<>\nmultiple\n'

    run_argivo valid/dependencies/dependencies.avo multiple
    assert_status 0
    assert_stdout "$expected"

    expected=$'base\nmiddle\nannounce\ntop\ntop\n'

    run_argivo valid/dependencies/dependencies.avo t --announce t
    assert_status 0
    assert_stdout "$expected"
}

# Test :: Stop dependants after a required command fails
function test_requirement_failure_stops_dependant() {
    local expected

    expected=$'failing-base\n'

    run_argivo valid/dependencies/dependencies.avo needs_failure
    assert_status 9
    assert_stdout "$expected"
}

# Test :: Insert hidden and private requirements with inferred values
function test_internal_requirements() {
    local expected

    expected=$'hidden-plain\nhidden-default:hidden-default\nprivate-optional:<>\nrun\n'

    run_argivo valid/dependencies/internal-dependencies.avo run
    assert_status 0
    assert_stdout "$expected"
}

# Test :: Require explicitly supplied parameterised dependencies to appear first
function test_explicit_requirement_order() {
    local expected

    expected=$'mandatory:value\nneeds-mandatory\n'

    run_argivo valid/dependencies/dependencies.avo mandatory value needs_mandatory
    assert_status 0
    assert_stdout "$expected"

    expected="provided explicitly"

    run_argivo valid/dependencies/dependencies.avo needs_mandatory
    assert_status 1
    assert_stdout_contains "$expected"

    expected="requires 'base' to appear before it"

    run_argivo valid/dependencies/dependencies.avo top base
    assert_status 1
    assert_stdout_contains "$expected"
}

# Test :: Reject invalid internal requirements and dependency cycles
function test_invalid_dependency_declarations() {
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
        assert_status 1
        assert_stdout_contains "$expected"
    done
}

# Test :: Give explicit and inserted requirements independent declarative values
function test_requirement_optparam_values() {
    local expected

    expected=$'prepare:refresh=false:source=cache\ntop:prepared=cache\n'

    run_argivo valid/dependencies/optparam-dependencies.avo top
    assert_status 0
    assert_stdout "$expected"
    assert_stderr_empty

    expected=$'prepare:refresh=true:source=live\ntop:prepared=live\n'

    run_argivo valid/dependencies/optparam-dependencies.avo prepare --refresh --source live top
    assert_status 0
    assert_stdout "$expected"
    assert_stderr_empty

    expected=$'prepare:refresh=false:source=cache\ntop:prepared=cache\n'
    expected+=$'prepare:refresh=false:source=fresh\n'

    run_argivo valid/dependencies/optparam-dependencies.avo top prepare --source fresh
    assert_status 0
    assert_stdout "$expected"
    assert_stderr_empty
}
