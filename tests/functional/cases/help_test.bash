#!/usr/bin/env bash
#
# help_test.bash - generated help tests for argivo

load ../test.bash

# Compare the generated usage header without coupling the assertion to the
# remaining detailed help layout
function _assert_usage_line() {
    local expected="$1"

    if [[ "${lines[0]:-}" != "$expected" ]]; then
        fail "expected usage line '$expected', got '${lines[0]:-}'"
    fi
}

# Preserve command metadata and option usage parameter order
function test_parameter_metadata_help_order() { # @test
    local expected

    run_argivo valid/parameters/parameter-metadata-order.avo inspect --help

    assert_success

    expected="[type=text, default=one, optional]"
    assert_output --partial "$expected"

    expected="--configure [q1] [q2]"
    assert_output --partial "$expected"
    assert_stderr ""

    # shellcheck disable=SC2154
    printf '%s' "$output" > "$TEST_TMPDIR/metadata-help"

    # shellcheck disable=SC2016
    run --separate-stderr --keep-empty-lines awk '$1 ~ /^p[1-6]$/ { print $1 }' "$TEST_TMPDIR/metadata-help"

    assert_success

    expected=$'p1\np2\np3\np4\np5\np6\n'
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/parameters/parameter-metadata-order.avo inspect --configure --help

    assert_success

    expected="Usage: parameter-metadata-order.avo inspect "
    expected+="[p1] [p2] [p3] [p4] [p5] [p6] --configure [q1] [q2]"
    assert_output --partial "$expected"

    expected="[type=text, default=seven, optional]"
    assert_output --partial "$expected"

    expected="[type=text, default=eight, optional]"
    assert_output --partial "$expected"
    assert_stderr ""
    printf '%s' "$output" > "$TEST_TMPDIR/option-metadata-help"

    # shellcheck disable=SC2016
    run --separate-stderr --keep-empty-lines awk '$1 ~ /^q[1-2]$/ { print $1 }' "$TEST_TMPDIR/option-metadata-help"

    assert_success

    expected=$'q1\nq2\n'
    assert_output "$expected"
    assert_stderr ""
}

# Distinguish required, defaulted, and optional parameters in usage headers
function test_required_and_optional_parameter_usage() { # @test
    local fixture
    local invocation
    local expected

    while IFS='|' read -r fixture invocation expected; do
        # shellcheck disable=SC2086
        run_argivo "$fixture" $invocation

        assert_success
        _assert_usage_line "$expected"
        assert_stderr ""
    done <<'USAGE_CASES'
valid/parameters/parameters.avo|required --help|Usage: parameters.avo required <value>
valid/parameters/parameters.avo|defaulted --help|Usage: parameters.avo defaulted [value]
valid/parameters/parameters.avo|optional --help|Usage: parameters.avo optional [value]
valid/parameters/parameters.avo|mixed --help|Usage: parameters.avo mixed <first> [second] [third]
valid/options/options.avo|parent --with-value --help|Usage: options.avo parent --with-value <value>
valid/options/options.avo|parent --default-count --help|Usage: options.avo parent --default-count [count]
valid/options/options.avo|parent --optional-mode --help|Usage: options.avo parent --optional-mode [mode]
USAGE_CASES
}

# Produce identical complete script help for long and short forms
function test_complete_script_help_forms() { # @test
    local expected

    run_argivo valid/help/help.avo --help

    assert_success
    assert_stderr ""
    printf '%s' "$output" > "$TEST_TMPDIR/long-help"

    run_argivo valid/help/help.avo -h

    assert_success
    assert_stderr ""
    printf '%s' "$output" > "$TEST_TMPDIR/short-help"

    run --separate-stderr --keep-empty-lines cmp -s "$TEST_TMPDIR/long-help" "$TEST_TMPDIR/short-help"

    assert_success

    run --separate-stderr --keep-empty-lines cat "$TEST_TMPDIR/long-help"
    expected="Usage: help.avo <COMMAND> [ARGS...]"
    assert_output --partial "$expected"

    expected="Help fixture main description."
    assert_output --partial "$expected"

    expected="Arguments:"
    assert_output --partial "$expected"

    expected="Available commands:"
    assert_output --partial "$expected"

    expected="d, deploy <environment> [count] [OPTIONS]"
    assert_output --partial "$expected"

    expected="No description"
    assert_output --partial "$expected"

    expected="Mutually exclusive commands:"
    assert_output --partial "$expected"

    expected="@action"
    assert_output --partial "$expected"

    expected="Required commands:"
    assert_output --partial "$expected"

    expected="deploy"
    assert_output --partial "$expected"

    expected="prepare"
    assert_output --partial "$expected"

    expected="Examples:"
    assert_output --partial "$expected"
}

# Align every command description after the longest generated usage
function test_script_help_aligns_command_descriptions() { # @test
    local expected

    run_argivo valid/help/help.avo --help

    assert_success
    assert_stderr ""

    printf '%s' "$output" > "$TEST_TMPDIR/script-help"

    # shellcheck disable=SC2016
    run --separate-stderr --keep-empty-lines awk '
        /Deploy the application\./ { print index($0, "Deploy the application.") }
        /Prepare files\./ { print index($0, "Prepare files.") }
        /No description/ { print index($0, "No description") }
    ' "$TEST_TMPDIR/script-help"

    assert_success

    expected=$'45\n45\n45\n'
    assert_output "$expected"
    assert_stderr ""
}

# Align argument, metadata, and option columns after long names
function test_command_help_aligns_dynamic_columns() { # @test
    local expected

    run_argivo valid/help/help-alignment.avo inspect --help

    assert_success
    assert_stderr ""

    printf '%s' "$output" > "$TEST_TMPDIR/aligned-help"

    # shellcheck disable=SC2016
    run --separate-stderr --keep-empty-lines awk '
        /Short argument\./ {
            short_argument = index($0, "Short argument.")
            short_metadata = index($0, "[type=")
        }
        /Long argument\./ {
            long_argument = index($0, "Long argument.")
            long_metadata = index($0, "[type=")
        }
        /Short option\./ { short_option = index($0, "Short option.") }
        /Long option\./ { long_option = index($0, "Long option.") }
        END {
            if (short_argument > 0 && short_option > 0 &&
                short_argument == long_argument &&
                short_metadata == long_metadata &&
                short_option == long_option) {
                print "aligned"
            }
        }
    ' "$TEST_TMPDIR/aligned-help"

    assert_success

    expected=$'aligned\n'
    assert_output "$expected"
    assert_stderr ""
}

# Produce complete exact help for an undocumented command
function test_exact_undocumented_command_help() { # @test
    local expected

    run_argivo valid/help/help.avo undocumented --help

    assert_success

    expected=$'Usage: help.avo undocumented\nNo description\n'
    assert_output "$expected"
    assert_stderr ""

    run_argivo valid/help/help.avo undocumented -h

    assert_success

    expected=$'Usage: help.avo undocumented\nNo description\n'
    assert_output "$expected"
}

# Resolve command aliases and show all command metadata
function test_documented_command_help() { # @test
    local expected

    run_argivo valid/help/help.avo d --help

    assert_success
    assert_stderr ""

    expected="Usage: help.avo d, deploy <environment> [count] [OPTIONS]"
    assert_output --partial "$expected"

    expected="Deploy the application."
    assert_output --partial "$expected"

    expected="environment"
    assert_output --partial "$expected"

    expected="Deployment environment."
    assert_output --partial "$expected"

    expected="type=natural, default=2, optional"
    assert_output --partial "$expected"

    expected="Options:"
    assert_output --partial "$expected"

    expected="--config <file>"
    assert_output --partial "$expected"

    expected="-f, --force"
    assert_output --partial "$expected"

    expected="--dry-run"
    assert_output --partial "$expected"

    expected="Mutually exclusive options:"
    assert_output --partial "$expected"

    expected="@mode"
    assert_output --partial "$expected"

    expected="Examples:"
    assert_output --partial "$expected"

    expected="Must be executed after:"
    assert_output --partial "$expected"

    expected="prepare"
    assert_output --partial "$expected"
}

# Keep command option listings concise
function test_command_help_lists_concise_options() { # @test
    local expected

    run_argivo valid/help/help.avo deploy --help

    assert_success
    assert_stderr ""
    printf '%s' "$output" > "$TEST_TMPDIR/command-help"

    run --separate-stderr --keep-empty-lines awk '
        /^Options:$/ { options = 1 }
        options { print }
        options && /^$/ { exit }
    ' "$TEST_TMPDIR/command-help"

    assert_success

    local expected_options=$'Options:\n'
    expected_options+=$'  --config <file>      No description\n'
    expected_options+=$'  --dry-run            Dry run.\n'
    expected_options+=$'  -f, --force          Force deployment.\n\n'

    expected="$expected_options"
    assert_output "$expected"
    assert_stderr ""
}

# Show detailed option help before, during, and after option arguments
function test_option_help_positions() { # @test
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

    local expected_help=$'Usage: help.avo d, deploy <environment> [count] --config <file>\n'
    expected_help+=$'No description\n\n'
    expected_help+=$'Arguments:\n'
    expected_help+=$'  file         Configuration file.     [type=file]\n\n'
    expected_help+=$'Examples:\n'
    expected_help+=$'  help.avo deploy --config config.ini\n'

    for invocation in "${invocations[@]}"; do
        # shellcheck disable=SC2086
        run_argivo valid/help/help.avo $invocation

        assert_success

        expected="$expected_help"
        assert_output "$expected"
        assert_stderr ""
    done
}

# Resolve an option alias and show its exclusion metadata
function test_option_alias_help() { # @test
    local expected

    run_argivo valid/help/help.avo deploy -f --help

    assert_success

    expected=$'Usage: help.avo d, deploy <environment> [count] -f, --force\n'
    expected+=$'Force deployment.\n\n'
    expected+=$'Mutually exclusive with:\n  @mode           --dry-run\n'
    assert_output "$expected"
    assert_stderr ""
}

# Reject detailed help for options outside the selected command
function test_rejects_unknown_option_help() { # @test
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

        assert_failure 1

        expected="error: unknown option for command"
        assert_output ""
        assert_stderr --partial "$expected"
    done
}

# Honour help before, during, and after command argument collection
function test_help_position_during_argument_collection() { # @test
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

        assert_success

        expected="Usage: help.avo d, deploy"
        assert_output --partial "$expected"
        assert_stderr ""
    done
}

# Reject help for unknown, hidden, private, and option-only functions
function test_rejects_non_public_command_help() { # @test
    local expected
    local name

    for name in unknown concealed _internal force; do
        run_argivo valid/help/help.avo --help "$name"

        assert_failure 1

        expected="error: unknown command:"
        assert_output ""
        assert_stderr --partial "$expected"
    done
}

# List handlers and declarative options in one concise section
function test_optparam_command_help() { # @test
    local expected

    run_argivo valid/help/optparam-help.avo deploy --help

    assert_success
    assert_stderr ""

    expected="Usage: optparam-help.avo d, deploy [environment] [OPTIONS]"
    assert_output --partial "$expected"

    expected="Options:"
    assert_output --partial "$expected"

    expected="--clean [value]"
    assert_output --partial "$expected"

    expected="-f, --force"
    assert_output --partial "$expected"

    expected="--workers [workers]"
    assert_output --partial "$expected"
    printf '%s' "$output" > "$TEST_TMPDIR/optparam-command-help"

    run --separate-stderr --keep-empty-lines grep -E 'implicit=true|position=\$' "$TEST_TMPDIR/optparam-command-help"

    assert_failure 1
    assert_output ""
    assert_stderr ""
}

# Show detailed non-boolean declarative option help at every position
function test_non_boolean_optparam_help_positions() { # @test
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

        assert_success
        assert_output "$expected"
        assert_stderr ""
    done
}

# Show detailed boolean help without exposing its implicit value
function test_boolean_optparam_help() { # @test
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

        assert_success
        assert_output "$expected"
        assert_stderr ""
    done
}

# Include main declarative options in script and option help
function test_main_optparam_help() { # @test
    local expected

    run_argivo valid/options/main-optparams.avo --help

    assert_success

    expected="Main declarative options."
    assert_output --partial "$expected"

    expected="--count [count]"
    assert_output --partial "$expected"

    expected="--verbose [value]"
    assert_output --partial "$expected"
    assert_stderr ""

    run_argivo valid/options/main-optparams.avo --count --help

    assert_success

    expected=$'Usage: main-optparams.avo main [input] --count [count]\n'
    expected+=$'Execution count.\n\n'
    expected+=$'Parameters:\n'
    expected+=$'  count  [type=integer, default=2]\n'
    assert_output "$expected"
    assert_stderr ""
}

# Show declarative and executable options in shared exclusion groups
function test_optparam_exclusion_help() { # @test
    local expected

    run_argivo valid/exclusions/optparam-exclusions.avo render --help

    assert_success

    expected="Mutually exclusive options:"
    assert_output --partial "$expected"

    expected="@format"
    assert_output --partial "$expected"

    expected="--json --xml --yaml"
    assert_output --partial "$expected"
    assert_stderr ""

    run_argivo valid/exclusions/optparam-exclusions.avo render --json --help

    assert_success

    expected="Mutually exclusive with:"
    assert_output --partial "$expected"

    expected="--xml --yaml"
    assert_output --partial "$expected"
    assert_stderr ""

    run_argivo valid/exclusions/optparam-exclusions.avo render --xml --help

    assert_success

    expected="Mutually exclusive with:"
    assert_output --partial "$expected"

    expected="--json --yaml"
    assert_output --partial "$expected"
    assert_stderr ""
}


# Canonically encode quoted and empty defaults in every help view
function test_quoted_default_help_encoding() { # @test
    local invocation expected

    for invocation in \
        "inspect --help" \
        "--help inspect" \
        "inspect supplied --help"
    do
        # shellcheck disable=SC2086
        run_argivo valid/help/quoted-defaults.avo $invocation

        assert_success

        expected='default=stable'
        assert_output --partial "$expected"

        expected='default="Hello world"'
        assert_output --partial "$expected"

        expected='default=""'
        assert_output --partial "$expected"

        expected='default="He said \"hello\""'
        assert_output --partial "$expected"

        expected='default="C:\\Program Files\\Argivo"'
        assert_output --partial "$expected"
        assert_stderr ""
    done

    run_argivo valid/help/quoted-defaults.avo inspect --label --help

    assert_success

    expected='default="O'"'"'Reilly Media"'
    assert_output --partial "$expected"
    assert_stderr ""

    run_argivo valid/help/quoted-defaults.avo inspect --mirror --help

    assert_success

    expected='default="Hello world"'
    assert_output --partial "$expected"
    assert_stderr ""
}
