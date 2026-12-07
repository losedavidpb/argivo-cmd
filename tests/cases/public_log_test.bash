#!/usr/bin/env bash
#
# public_log_test.bash - deterministic logging utility tests for argivo-cmd

set -Eeuo pipefail

suite "Public logging utility"

# Test :: Format deterministic stdout log entries
function test_stdout_logging() {
    local expected

    run_argivo valid/public/public-log.avo stdout_log INFO "hello world"
    assert_status 0
    expected=$'[INFO] 2000-01-02 03:04:05 : hello world\n'
    assert_stdout "$expected"
    assert_stderr_empty
}

# Test :: Append file log entries in order to paths containing spaces
function test_file_logging() {
    local expected
    local path="$TEST_TMPDIR/log file.txt"

    run_argivo valid/public/public-log.avo file_log "$path" first file_log "$path" second
    assert_status 0
    assert_stdout_empty

    run cat "$path"
    expected=$'[INFO] 2000-01-02 03:04:05 : first\n[INFO] 2000-01-02 03:04:05 : second\n'
    assert_stdout "$expected"
}

# Test :: Return failure for invalid destinations and arity
function test_logging_failures() {
    run_argivo valid/public/public-log.avo file_log "$TEST_TMPDIR/missing/log" message
    assert_status 1

    run_argivo valid/public/public-log.avo invalid_log
    assert_status 1
}
