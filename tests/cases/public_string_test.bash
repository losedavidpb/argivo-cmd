#!/usr/bin/env bash
#
# public_string_test.bash - string utility tests for argivo

load ../test.bash

# Transform normal, empty, whitespace, and Unicode strings
function test_string_transformations() { # @test
    local -a cases=(
        "truncate|abcdef|3|abc"
        "truncate|abcdef|0|"
        "trim|  value  ||value"
        "lower|ÁBC||ábc"
        "upper|abc||ABC"
        "capitalize|hello||Hello"
        "uncapitalize|Hello||hello"
    )

    local row command first second expected

    for row in "${cases[@]}"; do
        IFS='|' read -r command first second expected <<<"$row"
        if [[ -n "$second" ]]; then
            run_argivo valid/public/public-string.avo "$command" "$first" "$second"
        else
            run_argivo valid/public/public-string.avo "$command" "$first"
        fi

        assert_success
        assert_output "$expected"$'\n'
    done

    run_argivo valid/public/public-string.avo lower_empty

    assert_success

    expected=$'\n'
    assert_output "$expected"
}

# Evaluate prefix, suffix, and containment predicates including boundaries
function test_string_predicates() { # @test
    local command

    for command in starts_with ends_with contains; do
        run_argivo valid/public/public-string.avo "${command}_empty"

        assert_success
        run_argivo valid/public/public-string.avo "$command" abc z

        assert_failure 1
    done
}

# Replace repeated matches and preserve zero-length searches
function test_replace() { # @test
    local expected

    run_argivo valid/public/public-string.avo replace banana na X

    assert_success

    expected=$'baXX\n'
    assert_output "$expected"

    run_argivo valid/public/public-string.avo replace_empty

    assert_success

    expected=$'abc\n'
    assert_output "$expected"
}

# Repeat, join, and split exact strings
function test_repeat_join_and_split() { # @test
    local expected

    run_argivo valid/public/public-string.avo repeat ab 3

    assert_success

    expected=$'ababab\n'
    assert_output "$expected"

    run_argivo valid/public/public-string.avo repeat ab 0

    assert_success

    expected=$'\n'
    assert_output "$expected"

    run_argivo valid/public/public-string.avo join "," a b c

    assert_success

    expected=$'a,b,c\n'
    assert_output "$expected"

    run_argivo valid/public/public-string.avo split "," "a,,b,"

    assert_success

    expected=$'a\n\nb\n\n'
    assert_output "$expected"
}

# Reject invalid counts, separators, and arity
function test_string_failures() { # @test
    local expected

    run_argivo valid/public/public-string.avo truncate_negative

    assert_failure 1

    expected="length must be a natural number"
    assert_stderr --partial "$expected"

    run_argivo valid/public/public-string.avo repeat value x

    assert_failure 1

    expected="count must be a natural number"
    assert_stderr --partial "$expected"

    run_argivo valid/public/public-string.avo split "::" value

    assert_failure 1

    expected="separator must be a single character"
    assert_stderr --partial "$expected"

    local helper

    local -a operations=(
        "truncate"
        "trim"
        "lower"
        "upper"
        "capitalize"
        "uncapitalize"
        "starts_with"
        "ends_with"
        "contains"
        "replace"
        "repeat"
        "join"
        "split"
    )

    for helper in "${operations[@]}"; do
        run_argivo valid/public/public-string.avo invalid_arity "$helper"

        assert_failure 1
    done
}
