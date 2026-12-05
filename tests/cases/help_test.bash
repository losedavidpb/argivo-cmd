#!/usr/bin/env bash
#
# help_test.bash - generated help tests for argivo-cmd

set -Eeuo pipefail

suite "Generated help"

# Test :: Preserve command metadata and option usage parameter order
function test_parameter_metadata_help_order() {
    run_argivo valid/parameter-metadata-order.avo inspect --help
    assert_status 0
    assert_stdout_contains "[type=text, default=one, optional]"
    assert_stdout_contains "--configure [q1] [q2]"
    assert_stderr_empty
    cp "$TEST_STDOUT_FILE" "$TEST_TMPDIR/metadata-help"

    run awk '$1 ~ /^p[1-6]$/ { print $1 }' "$TEST_TMPDIR/metadata-help"
    assert_status 0
    assert_stdout $'p1\np2\np3\np4\np5\np6\n'
    assert_stderr_empty

    run_argivo valid/parameter-metadata-order.avo inspect --configure --help
    assert_status 0
    assert_stdout_contains "Usage: parameter-metadata-order.avo inspect [p1] [p2] [p3] [p4] [p5] [p6] --configure [q1] [q2]"
    assert_stdout_contains "[type=text, default=seven, optional]"
    assert_stdout_contains "[type=text, default=eight, optional]"
    assert_stderr_empty
    cp "$TEST_STDOUT_FILE" "$TEST_TMPDIR/option-metadata-help"

    run awk '$1 ~ /^q[1-2]$/ { print $1 }' "$TEST_TMPDIR/option-metadata-help"
    assert_status 0
    assert_stdout $'q1\nq2\n'
    assert_stderr_empty
}

# Test :: Produce identical complete script help for long and short forms
function test_complete_script_help_forms() {
    run_argivo valid/help.avo --help
    assert_status 0
    assert_stderr_empty
    cp "$TEST_STDOUT_FILE" "$TEST_TMPDIR/long-help"

    run_argivo valid/help.avo -h
    assert_status 0
    assert_stderr_empty
    cp "$TEST_STDOUT_FILE" "$TEST_TMPDIR/short-help"

    run cmp -s "$TEST_TMPDIR/long-help" "$TEST_TMPDIR/short-help"
    assert_status 0

    run cat "$TEST_TMPDIR/long-help"
    assert_stdout_contains "Usage: help.avo <COMMAND> [ARGS...]"
    assert_stdout_contains "Help fixture main description."
    assert_stdout_contains "Arguments:"
    assert_stdout_contains "Available commands:"
    assert_stdout_contains "d, deploy [environment] [count] [OPTIONS]"
    assert_stdout_contains "No description"
    assert_stdout_contains "Mutually exclusive commands:"
    assert_stdout_contains "@action"
    assert_stdout_contains "Required commands:"
    assert_stdout_contains "deploy"
    assert_stdout_contains "prepare"
    assert_stdout_contains "Examples:"
}

# Test :: Align every command description after the longest generated usage
function test_script_help_aligns_command_descriptions() {
    run_argivo valid/help.avo --help
    assert_status 0
    assert_stderr_empty

    cp "$TEST_STDOUT_FILE" "$TEST_TMPDIR/script-help"

    run awk '
        /Deploy the application\./ { print index($0, "Deploy the application.") }
        /Prepare files\./ { print index($0, "Prepare files.") }
        /No description/ { print index($0, "No description") }
    ' "$TEST_TMPDIR/script-help"
    assert_status 0
    assert_stdout $'45\n45\n45\n'
    assert_stderr_empty
}

# Test :: Produce complete exact help for an undocumented command
function test_exact_undocumented_command_help() {
    run_argivo valid/help.avo undocumented --help
    assert_status 0
    assert_stdout $'Usage: help.avo undocumented\nNo description\n'
    assert_stderr_empty

    run_argivo valid/help.avo undocumented -h
    assert_status 0
    assert_stdout $'Usage: help.avo undocumented\nNo description\n'
}

# Test :: Resolve command aliases and show all command metadata
function test_documented_command_help() {
    run_argivo valid/help.avo d --help
    assert_status 0
    assert_stderr_empty
    assert_stdout_contains "Usage: help.avo d, deploy [environment] [count] [OPTIONS]"
    assert_stdout_contains "Deploy the application."
    assert_stdout_contains "environment"
    assert_stdout_contains "Deployment environment."
    assert_stdout_contains "type=natural, default=2, optional"
    assert_stdout_contains "Options:"
    assert_stdout_contains "--config [file]"
    assert_stdout_contains "-f, --force"
    assert_stdout_contains "--dry-run"
    assert_stdout_contains "Mutually exclusive options:"
    assert_stdout_contains "@mode"
    assert_stdout_contains "Examples:"
    assert_stdout_contains "Must be executed after:"
    assert_stdout_contains "prepare"
}

# Test :: Keep command option listings concise
function test_command_help_lists_concise_options() {
    run_argivo valid/help.avo deploy --help
    assert_status 0
    assert_stderr_empty
    cp "$TEST_STDOUT_FILE" "$TEST_TMPDIR/command-help"

    run awk '
        /^Options:$/ { options = 1 }
        options { print }
        options && /^$/ { exit }
    ' "$TEST_TMPDIR/command-help"
    assert_status 0

    local expected_options=$'Options:\n'
    expected_options+=$'  --config [file]      No description\n'
    expected_options+=$'  --dry-run            Dry run.\n'
    expected_options+=$'  -f, --force          Force deployment.\n\n'

    assert_stdout "$expected_options"
    assert_stderr_empty
}

# Test :: Show detailed option help before, during, and after option arguments
function test_option_help_positions() {
    local -a invocations=(
        "deploy --config --help"
        "deploy --config config.ini --help"
        "deploy --config config.ini -h"
        "deploy --force --config --help"
        "--help deploy --config"
        "prepare deploy --config --help"
    )

    local invocation

    local expected_help=$'Usage: help.avo d, deploy [environment] [count] --config [file]\n'
    expected_help+=$'No description\n\n'
    expected_help+=$'Arguments:\n'
    expected_help+=$'  file         Configuration file.     [type=file]\n\n'
    expected_help+=$'Examples:\n'
    expected_help+=$'  help.avo deploy --config config.ini\n'

    for invocation in "${invocations[@]}"; do
        # shellcheck disable=SC2086
        run_argivo valid/help.avo $invocation
        assert_status 0
        assert_stdout "$expected_help"
        assert_stderr_empty
    done
}

# Test :: Resolve an option alias and show its exclusion metadata
function test_option_alias_help() {
    run_argivo valid/help.avo deploy -f --help
    assert_status 0
    assert_stdout $'Usage: help.avo d, deploy [environment] [count] -f, --force\nForce deployment.\n\nMutually exclusive with:\n  @mode           --dry-run\n'
    assert_stderr_empty
}

# Test :: Reject detailed help for options outside the selected command
function test_rejects_unknown_option_help() {
    local invocation

    for invocation in \
        "prepare --config --help" \
        "--help deploy --unknown" \
        "--help deploy --" \
        "--help deploy -"
    do
        # shellcheck disable=SC2086
        run_argivo valid/help.avo $invocation
        assert_status 1
        assert_stdout_contains "error: unknown option for command"
        assert_stderr_empty
    done
}

# Test :: Honour help before, during, and after command argument collection
function test_help_position_during_argument_collection() {
    local -a invocations=(
        "deploy --help"
        "deploy production --help"
        "deploy production 4 --help"
    )

    local invocation

    for invocation in "${invocations[@]}"; do
        # shellcheck disable=SC2086
        run_argivo valid/help.avo $invocation
        assert_status 0
        assert_stdout_contains "Usage: help.avo d, deploy"
        assert_stderr_empty
    done
}

# Test :: Reject help for unknown, hidden, private, and option-only functions
function test_rejects_non_public_command_help() {
    local name

    for name in unknown concealed _internal force; do
        run_argivo valid/help.avo --help "$name"
        assert_status 1
        assert_stdout_contains "error: unknown command:"
        assert_stderr_empty
    done
}
