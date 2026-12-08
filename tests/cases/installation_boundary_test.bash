#!/usr/bin/env bash
#
# installation_boundary_test.bash - installation boundary tests for argivo

load ../test.bash

# Exclude repository development assets from installed runtime paths
function test_installed_runtime_excludes_development_assets() { # @test
    run --separate-stderr --keep-empty-lines find /usr/local/lib/argivo -type f \
        \( -path '*/tests/*' -o -path '*/fixtures/*' \
        -o -path '*/examples/*' -o -name AGENTS.md \) -print

    assert_success
    assert_output ""
    assert_stderr ""
}

# Install the executable, configuration, and both library collections
function test_installed_runtime_files_exist() { # @test
    local expected

    assert_exists "$ARGIVO_TEST_BIN"
    assert_exists /usr/local/lib/argivo/argivo.conf
    assert_exists /usr/local/lib/argivo/private
    assert_exists /usr/local/lib/argivo/public

    run --separate-stderr --keep-empty-lines \
        find /usr/local/lib/argivo/private /usr/local/lib/argivo/public \
        -type f -name '*.bash' -print

    assert_success

    expected='/private/'
    assert_output --partial "$expected"

    expected='/public/'
    assert_output --partial "$expected"
    assert_stderr ""
}

# Keep the installed top-level tree limited to runtime entries
function test_installed_top_level_scope() { # @test
    local expected

    # shellcheck disable=SC2016
    run --separate-stderr --keep-empty-lines bash -c \
        'find "$1" -mindepth 1 -maxdepth 1 -printf "%f\n" | LC_ALL=C sort' \
        _ /usr/local/lib/argivo

    assert_success

    expected=$'argivo.conf\nprivate\npublic\n'
    assert_output "$expected"
    assert_stderr ""
}
