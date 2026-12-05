#!/usr/bin/env bash
#
# exclusions_test.bash - exclusion-group tests for argivo-cmd

set -Eeuo pipefail

suite "Exclusion groups"

# Test :: Execute independent and repeated commands
function test_independent_commands() {
    run_argivo valid/exclusions.avo red neutral neutral
    assert_status 0
    assert_stdout $'red\nneutral\nneutral\n'
}

# Test :: Reject command conflicts across one or multiple groups
function test_command_exclusion_conflicts() {
    run_argivo valid/exclusions.avo red blue
    assert_status 1
    assert_stdout_contains "exclusion group conflict: colour"

    run_argivo valid/exclusions.avo blue orange
    assert_status 1
    assert_stdout_contains "exclusion group conflict: warm"

    run_argivo valid/exclusions.avo red red
    assert_status 1
    assert_stdout_contains "exclusion group conflict: colour"
}

# Test :: Scope option exclusion groups to one parent occurrence
function test_option_exclusion_scoping() {
    run_argivo valid/option-exclusions.avo first --fast first --safe second --local-mode
    assert_status 0
    assert_stdout $'fast\nfirst\nsafe\nfirst\nlocal\nsecond\n'

    run_argivo valid/option-exclusions.avo first --fast --safe
    assert_status 1
    assert_stdout_contains "option exclusion group conflict"
}

# Test :: Keep same-named option groups independent across parents and namespaces
function test_unrelated_exclusion_namespaces() {
    run_argivo valid/option-exclusions.avo first --fast second --local-mode
    assert_status 0

    run_argivo valid/dependency-exclusions.avo deploy
    assert_status 1
    assert_stdout_contains "exclusion group conflict"
}
