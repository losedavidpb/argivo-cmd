#!/usr/bin/env bash
#
# public_type_test.bash - type utility tests for argivo-cmd

set -Eeuo pipefail

suite "Public type utilities"

# Test :: Discover safe validators and reject unsafe type names
function test_validator_discovery_safety() {
    local type

    for type in text number natural integer float boolean path file directory command; do
        run_argivo valid/public/public-type.avo valid_type "$type"
        assert_status 0
    done

    for type in type "bad-name" "argivo::error" unknown; do
        run_argivo valid/public/public-type.avo valid_type "$type"
        assert_status 1
    done
}

# Test :: Dispatch generic type validation
function test_generic_type_dispatch() {
    run_argivo valid/public/public-type.avo type_check TRUE boolean
    assert_status 0

    run_argivo valid/public/public-type.avo type_check value unknown
    assert_status 1
}

# Test :: Accept and reject representative built-in values
function test_concrete_validators() {
    mkdir "$TEST_TMPDIR/directory" && : >"$TEST_TMPDIR/file"

    run_argivo valid/public/public-type.avo validate_empty_text
    assert_status 0

    local -a accepted=(
        "number|2.5"
        "natural|0"
        "integer|2"
        "float|2.0"
        "boolean|FALSE"
        "path|$TEST_TMPDIR/file"
        "file|$TEST_TMPDIR/file"
        "directory|$TEST_TMPDIR/directory"
        "command|bash"
    )

    local row type value

    for row in "${accepted[@]}"; do
        IFS='|' read -r type value <<<"$row"
        run_argivo valid/public/public-type.avo validate "$type" "$value"
        assert_status 0
    done

    local -a rejected=(
        "number|x"
        "natural|-1"
        "integer|1.0"
        "float|1"
        "boolean|yes"
        "path|missing"
        "file|$TEST_TMPDIR/directory"
        "directory|$TEST_TMPDIR/file"
        "command|argivo-no-such-command"
    )

    for row in "${rejected[@]}"; do
        IFS='|' read -r type value <<<"$row"
        run_argivo valid/public/public-type.avo validate "$type" "$value"
        assert_status 1
    done

    local command

    for command in negative_number negative_integer negative_float; do
        run_argivo valid/public/public-type.avo "$command"
        assert_status 0
    done
}

# Test :: Reject invalid type utility arity
function test_type_invalid_arity() {
    local helper

    local -a operations=(
        "is_type"
        "is_valid_type"
        "is_text"
        "is_number"
        "is_natural"
        "is_integer"
        "is_float"
        "is_boolean"
        "is_path"
        "is_file"
        "is_directory"
        "is_command"
    )

    for helper in "${operations[@]}"; do
        run_argivo valid/public/public-type.avo invalid_arity "$helper"
        assert_status 1
    done
}
