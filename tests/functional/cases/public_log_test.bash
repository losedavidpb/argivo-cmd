#!/usr/bin/env bash
#
# public_log_test.bash - deterministic logging utility tests for argivo

load ../test.bash

# Format deterministic stdout log entries
function test_stdout_logging() { # @test
    local expected

    run_argivo valid/public/public-log.avo stdout_log INFO "hello world"

    assert_success

    expected=$'[INFO] 2000-01-02 03:04:05 : hello world\n'
    assert_output "$expected"
    assert_stderr ""
}

# Append file log entries in order to paths containing spaces
function test_file_logging() { # @test
    local expected
    local path="$TEST_TMPDIR/log file.txt"

    run_argivo valid/public/public-log.avo file_log "$path" first file_log "$path" second

    assert_success
    assert_output ""

    run --separate-stderr --keep-empty-lines cat "$path"
    expected=$'[INFO] 2000-01-02 03:04:05 : first\n[INFO] 2000-01-02 03:04:05 : second\n'
    assert_output "$expected"
}

# Return failure for invalid destinations and arity
function test_logging_failures() { # @test
    run_argivo valid/public/public-log.avo file_log "$TEST_TMPDIR/missing/log" message

    assert_failure 1

    run_argivo valid/public/public-log.avo invalid_log

    assert_failure 1
}
