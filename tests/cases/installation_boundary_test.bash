#!/usr/bin/env bash
#
# installation_boundary_test.bash - installation boundary tests for argivo-cmd

set -Eeuo pipefail

suite "Installation boundary"

# Test :: Exclude repository development assets from installed runtime paths
function test_installed_runtime_excludes_development_assets() {
    run find /usr/local/lib/argivo -type f \
        \( -path '*/tests/*' -o -path '*/fixtures/*' \
        -o -path '*/examples/*' -o -name AGENTS.md \) -print
    assert_status 0
    assert_stdout_empty
    assert_stderr_empty
}

# Test :: Install the executable, configuration, and both library collections
function test_installed_runtime_files_exist() {
    local expected

    assert_file_exists "$ARGIVO_TEST_BIN"
    assert_file_exists /usr/local/lib/argivo/argivo.conf
    assert_file_exists /usr/local/lib/argivo/private
    assert_file_exists /usr/local/lib/argivo/public

    run find /usr/local/lib/argivo/private /usr/local/lib/argivo/public \
        -type f -name '*.bash' -print
    assert_status 0
    expected='/private/'
    assert_stdout_contains "$expected"
    expected='/public/'
    assert_stdout_contains "$expected"
    assert_stderr_empty
}

# Test :: Keep the installed top-level tree limited to runtime entries
function test_installed_top_level_scope() {
    local expected

    run bash -c \
        'find "$1" -mindepth 1 -maxdepth 1 -printf "%f\n" | LC_ALL=C sort' \
        _ /usr/local/lib/argivo
    assert_status 0
    expected=$'argivo.conf\nprivate\npublic\n'
    assert_stdout "$expected"
    assert_stderr_empty
}
