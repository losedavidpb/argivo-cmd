#!/usr/bin/env bash
#
# dependencies_test.bash - command dependency tests for argivo-cmd

set -Eeuo pipefail

suite "Command dependencies"

# Test :: Insert public requirements and preserve stable transitive order
function test_automatic_and_transitive_requirements() {
    run_argivo valid/dependencies.avo top
    assert_status 0
    assert_stdout $'base\nmiddle\ntop\n'

    run_argivo valid/dependencies.avo multiple
    assert_status 0
    assert_stdout $'base\ndefaulted:default\noptional:<>\nmultiple\n'

    run_argivo valid/dependencies.avo t --announce t
    assert_status 0
    assert_stdout $'base\nmiddle\nannounce\ntop\ntop\n'
}

# Test :: Stop dependants after a required command fails
function test_requirement_failure_stops_dependant() {
    run_argivo valid/dependencies.avo needs_failure
    assert_status 9
    assert_stdout $'failing-base\n'
}

# Test :: Insert hidden and private requirements with inferred values
function test_internal_requirements() {
    run_argivo valid/internal-dependencies.avo run
    assert_status 0
    assert_stdout $'hidden-plain\nhidden-default:hidden-default\nprivate-optional:<>\nrun\n'
}

# Test :: Require explicitly supplied parameterised dependencies to appear first
function test_explicit_requirement_order() {
    run_argivo valid/dependencies.avo mandatory value needs_mandatory
    assert_status 0
    assert_stdout $'mandatory:value\nneeds-mandatory\n'

    run_argivo valid/dependencies.avo needs_mandatory
    assert_status 1
    assert_stdout_contains "provided explicitly"

    run_argivo valid/dependencies.avo top base
    assert_status 1
    assert_stdout_contains "requires 'base' to appear before it"
}

# Test :: Reject invalid internal requirements and dependency cycles
function test_invalid_dependency_declarations() {
    local fixture_name

    local -a fixtures=(
        dependency-hidden-mandatory-parameter
        dependency-private-mandatory-parameter
        dependency-self-cycle
        dependency-direct-cycle
        dependency-indirect-cycle
    )

    for fixture_name in "${fixtures[@]}"; do
        check_argivo "invalid/$fixture_name.avo"
        assert_status 1
        assert_stdout_contains "error:"
    done
}
