#!/usr/bin/env bash
#
# annotation.bash - annotation processing utilities for argivo

set -Eeuo pipefail

# Prevent loading this module more than once
[[ -n "${_ARGIVO_ANNOTATION_LOADED:-}" ]] && return 0
_ARGIVO_ANNOTATION_LOADED=true

# Split typed annotations while preserving quoted defaults
function _argivo::scan_typed_annotation() {
    # Annotation input and token output
    local input="$1"
    local output_name="$2"
    local -n output="$output_name"
    local -a scanned=()

    # Scanner position
    local length="${#input}"
    local i=0
    local start

    # Current token state
    local char
    local delimiter
    local next
    local quoted_default
    local token

    # Read each whitespace-delimited token from the annotation
    while ((i < length)); do
        # Advance to the beginning of the next token
        while ((i < length)) && [[ "${input:i:1}" == [[:space:]] ]]; do
            i=$((i + 1))
        done

        ((i < length)) || break
        start="$i"
        delimiter="${input:i+8:1}"
        quoted_default=false

        # Recognise a quote only when it immediately follows the default prefix
        if [[ "${input:i:8}" == "default=" ]]; then
            if [[ "$delimiter" == '"' || "$delimiter" == "'" ]]; then
                quoted_default=true
            fi
        fi

        # Quoted defaults require delimiter-aware scanning across whitespace
        if $quoted_default; then
            i=$((i + 9))

            # Locate the closing delimiter without treating escaped delimiters as final
            while ((i < length)); do
                char="${input:i:1}"

                if [[ "$char" == "\\" ]]; then
                    if ((i + 1 < length)); then
                        next="${input:i+1:1}"

                        if [[ "$next" == "$delimiter" || "$next" == "\\" ]]; then
                            i=$((i + 2))
                            continue
                        fi
                    fi
                elif [[ "$char" == "$delimiter" ]]; then
                    break
                fi

                i=$((i + 1))
            done

            # A closing delimiter must exist and terminate the complete token
            ((i < length)) || return 1
            i=$((i + 1))

            if ((i < length)); then
                if [[ "${input:i:1}" != [[:space:]] ]]; then
                    return 1
                fi
            fi
        else
            # All other tokens retain the established whitespace boundary
            while ((i < length)) && [[ "${input:i:1}" != [[:space:]] ]]; do
                i=$((i + 1))
            done
        fi

        token="${input:start:i-start}"
        scanned+=("$token")
    done

    # Publish tokens only after the complete annotation has been scanned
    # shellcheck disable=SC2034
    output=("${scanned[@]}")
}

# Decode one default token without Bash evaluation
function _argivo::decode_default_token() {
    # Token input and decoded output
    local token="$1"
    local output_name="$2"
    local -n decoded_output="$output_name"

    # Default representations
    local encoded
    local decoded=""
    local length

    # Decoder position and escape state
    local delimiter
    local char
    local next
    local i

    # Separate legacy unquoted defaults from quoted values before decoding
    case "$token" in
        default=\"*|default=\'*)
            encoded="${token#default=}"
        ;;

        default=*)
            [[ "$token" =~ $_ARGIVO_REGEX_DEFAULT_TOKEN ]] || return 1
            decoded_output="${BASH_REMATCH[1]}"
            return 0
        ;;

        *) return 1 ;;
    esac

    # Validate the outer shape before decoding quoted content
    length="${#encoded}"
    delimiter="${encoded:0:1}"
    ((length >= 2)) || return 1
    [[ "${encoded: -1}" == "$delimiter" ]] || return 1

    # Decode only the active delimiter and backslash escape sequences
    for ((i = 1; i < length - 1; i++)); do
        char="${encoded:i:1}"

        if [[ "$char" == "\\" ]]; then
            if ((i + 1 < length - 1)); then
                next="${encoded:i+1:1}"

                if [[ "$next" == "$delimiter" || "$next" == "\\" ]]; then
                    decoded+="$next"
                    i=$((i + 1))
                    continue
                fi
            fi
        fi

        decoded+="$char"
    done

    # Return the decoded scalar without losing empty or padded values
    # shellcheck disable=SC2034
    decoded_output="$decoded"
}
