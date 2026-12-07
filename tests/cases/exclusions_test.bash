#!/usr/bin/env bash
#
# exclusions_test.bash - exclusion-group tests for argivo-cmd

set -Eeuo pipefail

suite "Exclusion groups"

# Test :: Execute independent and repeated commands
function test_independent_commands() {
    local expected

    run_argivo valid/exclusions/exclusions.avo red neutral neutral
    assert_status 0
    expected=$'red\nneutral\nneutral\n'
    assert_stdout "$expected"
}

# Test :: Reject command conflicts across one or multiple groups
function test_command_exclusion_conflicts() {
    local expected

    run_argivo valid/exclusions/exclusions.avo red blue
    assert_status 1
    expected="exclusion group conflict: colour"
    assert_stdout_contains "$expected"

    run_argivo valid/exclusions/exclusions.avo blue orange
    assert_status 1
    expected="exclusion group conflict: warm"
    assert_stdout_contains "$expected"

    run_argivo valid/exclusions/exclusions.avo red red
    assert_status 1
    expected="exclusion group conflict: colour"
    assert_stdout_contains "$expected"
}

# Test :: Scope option exclusion groups to one parent occurrence
function test_option_exclusion_scoping() {
    local expected

    run_argivo valid/exclusions/option-exclusions.avo first --fast first --safe second --local-mode
    assert_status 0
    expected=$'fast\nfirst\nsafe\nfirst\nlocal\nsecond\n'
    assert_stdout "$expected"

    run_argivo valid/exclusions/option-exclusions.avo first --fast --safe
    assert_status 1
    expected="option exclusion group conflict"
    assert_stdout_contains "$expected"
}

# Test :: Keep same-named option groups independent across parents and namespaces
function test_unrelated_exclusion_namespaces() {
    local expected

    run_argivo valid/exclusions/option-exclusions.avo first --fast second --local-mode
    assert_status 0

    run_argivo valid/exclusions/dependency-exclusions.avo deploy
    assert_status 1
    expected="exclusion group conflict"
    assert_stdout_contains "$expected"
}
