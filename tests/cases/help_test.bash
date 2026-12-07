#!/usr/bin/env bash
#
# help_test.bash - generated help tests for argivo-cmd

set -Eeuo pipefail

suite "Generated help"

# Test :: Preserve command metadata and option usage parameter order
function test_parameter_metadata_help_order() {
    local expected

    run_argivo valid/parameters/parameter-metadata-order.avo inspect --help
    assert_status 0
    expected="[type=text, default=one, optional]"
    assert_stdout_contains "$expected"
    expected="--configure [q1] [q2]"
    assert_stdout_contains "$expected"
    assert_stderr_empty
    cp "$TEST_STDOUT_FILE" "$TEST_TMPDIR/metadata-help"

    run awk '$1 ~ /^p[1-6]$/ { print $1 }' "$TEST_TMPDIR/metadata-help"
    assert_status 0
    expected=$'p1\np2\np3\np4\np5\np6\n'
    assert_stdout "$expected"
    assert_stderr_empty

    run_argivo valid/parameters/parameter-metadata-order.avo inspect --configure --help
    assert_status 0
    expected="Usage: parameter-metadata-order.avo inspect "
    expected+="[p1] [p2] [p3] [p4] [p5] [p6] --configure [q1] [q2]"
    assert_stdout_contains "$expected"
    expected="[type=text, default=seven, optional]"
    assert_stdout_contains "$expected"
    expected="[type=text, default=eight, optional]"
    assert_stdout_contains "$expected"
    assert_stderr_empty
    cp "$TEST_STDOUT_FILE" "$TEST_TMPDIR/option-metadata-help"

    run awk '$1 ~ /^q[1-2]$/ { print $1 }' "$TEST_TMPDIR/option-metadata-help"
    assert_status 0
    expected=$'q1\nq2\n'
    assert_stdout "$expected"
    assert_stderr_empty
}

# Test :: Produce identical complete script help for long and short forms
function test_complete_script_help_forms() {
    local expected

    run_argivo valid/help/help.avo --help
    assert_status 0
    assert_stderr_empty
    cp "$TEST_STDOUT_FILE" "$TEST_TMPDIR/long-help"

    run_argivo valid/help/help.avo -h
    assert_status 0
    assert_stderr_empty
    cp "$TEST_STDOUT_FILE" "$TEST_TMPDIR/short-help"

    run cmp -s "$TEST_TMPDIR/long-help" "$TEST_TMPDIR/short-help"
    assert_status 0

    run cat "$TEST_TMPDIR/long-help"
    expected="Usage: help.avo <COMMAND> [ARGS...]"
    assert_stdout_contains "$expected"
    expected="Help fixture main description."
    assert_stdout_contains "$expected"
    expected="Arguments:"
    assert_stdout_contains "$expected"
    expected="Available commands:"
    assert_stdout_contains "$expected"
    expected="d, deploy [environment] [count] [OPTIONS]"
    assert_stdout_contains "$expected"
    expected="No description"
    assert_stdout_contains "$expected"
    expected="Mutually exclusive commands:"
    assert_stdout_contains "$expected"
    expected="@action"
    assert_stdout_contains "$expected"
    expected="Required commands:"
    assert_stdout_contains "$expected"
    expected="deploy"
    assert_stdout_contains "$expected"
    expected="prepare"
    assert_stdout_contains "$expected"
    expected="Examples:"
    assert_stdout_contains "$expected"
}

# Test :: Align every command description after the longest generated usage
function test_script_help_aligns_command_descriptions() {
    local expected

    run_argivo valid/help/help.avo --help
    assert_status 0
    assert_stderr_empty

    cp "$TEST_STDOUT_FILE" "$TEST_TMPDIR/script-help"

    run awk '
        /Deploy the application\./ { print index($0, "Deploy the application.") }
        /Prepare files\./ { print index($0, "Prepare files.") }
        /No description/ { print index($0, "No description") }
    ' "$TEST_TMPDIR/script-help"
    assert_status 0
    expected=$'45\n45\n45\n'
    assert_stdout "$expected"
    assert_stderr_empty
}

# Test :: Produce complete exact help for an undocumented command
function test_exact_undocumented_command_help() {
    local expected

    run_argivo valid/help/help.avo undocumented --help
    assert_status 0
    expected=$'Usage: help.avo undocumented\nNo description\n'
    assert_stdout "$expected"
    assert_stderr_empty

    run_argivo valid/help/help.avo undocumented -h
    assert_status 0
    expected=$'Usage: help.avo undocumented\nNo description\n'
    assert_stdout "$expected"
}

# Test :: Resolve command aliases and show all command metadata
function test_documented_command_help() {
    local expected

    run_argivo valid/help/help.avo d --help
    assert_status 0
    assert_stderr_empty
    expected="Usage: help.avo d, deploy [environment] [count] [OPTIONS]"
    assert_stdout_contains "$expected"
    expected="Deploy the application."
    assert_stdout_contains "$expected"
    expected="environment"
    assert_stdout_contains "$expected"
    expected="Deployment environment."
    assert_stdout_contains "$expected"
    expected="type=natural, default=2, optional"
    assert_stdout_contains "$expected"
    expected="Options:"
    assert_stdout_contains "$expected"
    expected="--config [file]"
    assert_stdout_contains "$expected"
    expected="-f, --force"
    assert_stdout_contains "$expected"
    expected="--dry-run"
    assert_stdout_contains "$expected"
    expected="Mutually exclusive options:"
    assert_stdout_contains "$expected"
    expected="@mode"
    assert_stdout_contains "$expected"
    expected="Examples:"
    assert_stdout_contains "$expected"
    expected="Must be executed after:"
    assert_stdout_contains "$expected"
    expected="prepare"
    assert_stdout_contains "$expected"
}

# Test :: Keep command option listings concise
function test_command_help_lists_concise_options() {
    local expected

    run_argivo valid/help/help.avo deploy --help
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

    expected="$expected_options"
    assert_stdout "$expected"
    assert_stderr_empty
}

# Test :: Show detailed option help before, during, and after option arguments
function test_option_help_positions() {
    local expected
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
        run_argivo valid/help/help.avo $invocation
        assert_status 0
        expected="$expected_help"
        assert_stdout "$expected"
        assert_stderr_empty
    done
}

# Test :: Resolve an option alias and show its exclusion metadata
function test_option_alias_help() {
    local expected

    run_argivo valid/help/help.avo deploy -f --help
    assert_status 0
    expected=$'Usage: help.avo d, deploy [environment] [count] -f, --force\n'
    expected+=$'Force deployment.\n\n'
    expected+=$'Mutually exclusive with:\n  @mode           --dry-run\n'
    assert_stdout "$expected"
    assert_stderr_empty
}

# Test :: Reject detailed help for options outside the selected command
function test_rejects_unknown_option_help() {
    local expected
    local invocation

    for invocation in \
        "prepare --config --help" \
        "--help deploy --unknown" \
        "--help deploy --" \
        "--help deploy -"
    do
        # shellcheck disable=SC2086
        run_argivo valid/help/help.avo $invocation
        assert_status 1
        expected="error: unknown option for command"
        assert_stdout_contains "$expected"
        assert_stderr_empty
    done
}

# Test :: Honour help before, during, and after command argument collection
function test_help_position_during_argument_collection() {
    local expected
    local -a invocations=(
        "deploy --help"
        "deploy production --help"
        "deploy production 4 --help"
    )

    local invocation

    for invocation in "${invocations[@]}"; do
        # shellcheck disable=SC2086
        run_argivo valid/help/help.avo $invocation
        assert_status 0
        expected="Usage: help.avo d, deploy"
        assert_stdout_contains "$expected"
        assert_stderr_empty
    done
}

# Test :: Reject help for unknown, hidden, private, and option-only functions
function test_rejects_non_public_command_help() {
    local expected
    local name

    for name in unknown concealed _internal force; do
        run_argivo valid/help/help.avo --help "$name"
        assert_status 1
        expected="error: unknown command:"
        assert_stdout_contains "$expected"
        assert_stderr_empty
    done
}

# Test :: List handlers and declarative options in one concise section
function test_optparam_command_help() {
    local expected

    run_argivo valid/help/optparam-help.avo deploy --help
    assert_status 0
    assert_stderr_empty
    expected="Usage: optparam-help.avo d, deploy [environment] [OPTIONS]"
    assert_stdout_contains "$expected"
    expected="Options:"
    assert_stdout_contains "$expected"
    expected="--clean [value]"
    assert_stdout_contains "$expected"
    expected="-f, --force"
    assert_stdout_contains "$expected"
    expected="--workers [workers]"
    assert_stdout_contains "$expected"
    cp "$TEST_STDOUT_FILE" "$TEST_TMPDIR/optparam-command-help"

    run grep -E 'implicit=true|position=\$' "$TEST_TMPDIR/optparam-command-help"
    assert_status 1
    assert_stdout_empty
    assert_stderr_empty
}

# Test :: Show detailed non-boolean declarative option help at every position
function test_non_boolean_optparam_help_positions() {
    local invocation
    local expected=$'Usage: optparam-help.avo d, deploy [environment] --workers [workers]\n'
    expected+=$'Number of workers.\n\n'
    expected+=$'Parameters:\n'
    expected+=$'  workers  [type=natural, default=2]\n'

    for invocation in \
        "deploy --workers --help" \
        "deploy --workers 4 --help" \
        "deploy --workers 4 -h" \
        "deploy --force --workers --help" \
        "--help deploy --workers" \
        "prepare deploy --workers --help"
    do
        # shellcheck disable=SC2086
        run_argivo valid/help/optparam-help.avo $invocation
        assert_status 0
        assert_stdout "$expected"
        assert_stderr_empty
    done
}

# Test :: Show detailed boolean help without exposing its implicit value
function test_boolean_optparam_help() {
    local invocation
    local expected=$'Usage: optparam-help.avo d, deploy [environment] --clean [value]\n'
    expected+=$'Remove previous containers.\n\n'
    expected+=$'Parameters:\n'
    expected+=$'  value  [type=boolean]\n'

    for invocation in \
        "deploy --clean --help" \
        "deploy --clean true --help" \
        "deploy --clean false -h" \
        "--help deploy --clean"
    do
        # shellcheck disable=SC2086
        run_argivo valid/help/optparam-help.avo $invocation
        assert_status 0
        assert_stdout "$expected"
        assert_stderr_empty
    done
}
