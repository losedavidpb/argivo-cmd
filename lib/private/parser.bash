#!/usr/bin/env bash
#
# parser.bash - parser script for argivo

set -Eeuo pipefail

# Prevent loading this module more than once
[[ -n "${_ARGIVO_PARSER_LOADED:-}" ]] && return 0
_ARGIVO_PARSER_LOADED=true

# Check if the script have already been loaded
# shellcheck disable=SC2034
_ARGIVO_SCRIPT_PARSED=false

# Description of the script, if provided by the user
_ARGIVO_SCRIPT_DESCRIPTION=""

# Directives for configuring the interpreter
declare -A _ARGIVO_DIRECTIVES

# User-defined functions and directly invokable commands
declare -A _ARGIVO_FUNCTIONS
declare -A _ARGIVO_COMMANDS

# Annotations for user-defined functions
declare -A _ARGIVO_DESCRIPTIONS
declare -A _ARGIVO_PARAMS
declare -A _ARGIVO_OPTIONS
declare -A _ARGIVO_ALIASES
declare -A _ARGIVO_EXAMPLES
declare -A _ARGIVO_EXCLUSIONS
declare -A _ARGIVO_REQUIRES
declare -A _ARGIVO_HIDDEN

# Available properties for user-defined parameters
declare -A _ARGIVO_PARAM_TYPES
declare -A _ARGIVO_PARAM_DEFAULTS
declare -A _ARGIVO_PARAM_DEFAULT_SET
declare -A _ARGIVO_PARAM_OPTIONAL
declare -A _ARGIVO_PARAM_DESCRIPTIONS

# Declarative command options, ordered by parent command
declare -A _ARGIVO_OPTPARAMS
declare -A _ARGIVO_OPTPARAM_TYPES
declare -A _ARGIVO_OPTPARAM_DEFAULTS
declare -A _ARGIVO_OPTPARAM_DEFAULT_SET
declare -A _ARGIVO_OPTPARAM_DESCRIPTIONS
declare -A _ARGIVO_OPTPARAM_EXCLUSIONS

# Source lines for declarations used by validation diagnostics
declare -A _ARGIVO_SOURCE_LINES

# Parse the script and populate the internal metadata
# shellcheck disable=SC2034
function _argivo::parse_script() {
    # The script should only need to be parsed once
    $_ARGIVO_SCRIPT_PARSED && return 0

    # Flags to control the code sections
    local is_directive_section=true
    local is_function_section=false
    local waiting_for_open_brace=false
    local brace_depth=0
    local quote_state=""
    local previous_quote_state=""

    # Function annotations with a single value
    local curr_descr=""
    local curr_alias=""
    local curr_hidden=false
    local curr_option=""
    local curr_descr_line=""
    local curr_alias_line=""
    local curr_hidden_line=""
    local curr_option_line=""

    # Current parameter being parsed
    local param_descr=""
    local param_name=""
    local param_type=""
    local param_default=""
    local param_default_set=false
    local param_optional=false
    local param_exclusion=""

    # Function annotations
    local curr_params=()
    local curr_optparams=()
    local curr_examples=()
    local curr_exclusions=()
    local curr_requires=()

    # Parameter annotations
    local -A curr_param_descr=()
    local -A curr_param_types=()
    local -A curr_param_defaults=()
    local -A curr_param_default_set=()
    local -A curr_param_optional=()
    local -A curr_param_lines=()
    local -A curr_optparam_descr=()
    local -A curr_optparam_types=()
    local -A curr_optparam_defaults=()
    local -A curr_optparam_default_set=()
    local -A curr_optparam_exclusions=()
    local -A curr_optparam_lines=()
    local -A curr_exclusion_lines=()
    local -A curr_requirement_lines=()

    local line
    local line_number=0

    # shellcheck disable=SC2154
    while IFS= read -r line; do
        line_number=$((line_number + 1))

        # Empty or blank lines should not be considered
        [[ "$line" =~ $_ARGIVO_REGEX_EMPTY ]] && continue

        # Waiting for the opening brace of a function declaration
        if [[ "$waiting_for_open_brace" == true ]]; then
            _argivo::consume_open_brace "$line" waiting_for_open_brace brace_depth && continue
            is_function_section=false
        fi

        # Preserve the quote state at the beginning of the line
        previous_quote_state="$quote_state"

        # Update brace depth and detect when the current function body ends
        _argivo::update_function_section "$line" is_function_section brace_depth quote_state

        # Ignore declarations inside multiline quoted strings
        [[ -n "$previous_quote_state" ]] && continue

        # A commented function declaration consumes the annotations that would
        # otherwise leak into the next active function
        # shellcheck disable=SC2155
        local commented_function_name="$(_argivo::get_commented_function_name "$line")"

		# Since the function is commented, annotations must be reset so future
		# detected commands or options do not use them
        if [[ -n "$commented_function_name" ]]; then
            curr_descr=""
            curr_alias=""
            curr_hidden=false
            curr_option=""
            curr_descr_line=""
            curr_alias_line=""
            curr_hidden_line=""
            curr_option_line=""
            curr_params=()
            curr_optparams=()
            curr_examples=()
            curr_exclusions=()
            curr_requires=()
            curr_param_descr=()
            curr_param_types=()
            curr_param_defaults=()
            curr_param_default_set=()
            curr_param_optional=()
            curr_param_lines=()
            curr_optparam_descr=()
            curr_optparam_types=()
            curr_optparam_defaults=()
            curr_optparam_default_set=()
            curr_optparam_exclusions=()
            curr_optparam_lines=()
            curr_exclusion_lines=()
            curr_requirement_lines=()
            continue
        fi

        # Check for directives in the form of:
        # @argivo key=value [attribute=value]
        if [[ "$line" =~ $_ARGIVO_REGEX_DIRECTIVE ]]; then
            if [[ "$is_directive_section" == true ]]; then
                local directive_text="${BASH_REMATCH[1]}"
                local -a directive_parts=()
                local directive_part
                local directive_key
                local directive_value
                local directive_valid=true

                read -r -a directive_parts <<< "$directive_text"

                # Runtime configuration only consumes completely tokenised directives
                for directive_part in "${directive_parts[@]}"; do
                    if [[ ! "$directive_part" =~ $_ARGIVO_REGEX_DIRECTIVE_VALUE ]]; then
                        directive_valid=false
                        break
                    fi
                done

                if $directive_valid; then
                    directive_key="${directive_parts[0]%%=*}"
                    directive_value="${directive_parts[0]#*=}"
                    _ARGIVO_DIRECTIVES["$directive_key"]="$directive_value"
                    _ARGIVO_SOURCE_LINES["directive:$directive_key"]="$line_number"

                    # Mode is meaningful only as an attribute of check
                    if [[ "$directive_key" == "check" && "${directive_parts[1]:-}" == mode=* ]]; then
                        _ARGIVO_DIRECTIVES["mode"]="${directive_parts[1]#*=}"
                        _ARGIVO_SOURCE_LINES["directive:mode"]="$line_number"
                    fi
                fi
            fi

            continue
        fi

        # Check for hidden comments in the form of:
        # @hidden
        if [[ "$line" =~ $_ARGIVO_REGEX_HIDDEN ]]; then
            is_directive_section=false

            # Annotations must only be used before the function declaration
            if [[ "$is_function_section" == false ]]; then
                curr_hidden=true
                curr_hidden_line="$line_number"
            fi

            continue
        fi

        # Check for command option comments in the form of:
        # @option parent_command
        if [[ "$line" =~ $_ARGIVO_REGEX_OPTION ]]; then
            is_directive_section=false

            # Annotations must only be used before the function declaration
            if [[ "$is_function_section" == false ]]; then
                curr_option="${BASH_REMATCH[1]}"
                curr_option_line="$line_number"
            fi

            continue
        fi

        # Check for description comments in the form of:
        # @desc This is a description for a function
        if [[ "$line" =~ $_ARGIVO_REGEX_DESC ]]; then
            is_directive_section=false

            # Annotations must only be used before the function declaration
            if [[ "$is_function_section" == false ]]; then
                curr_descr="${BASH_REMATCH[1]}"
                curr_descr_line="$line_number"
            fi

            continue
        fi

        # Check for parameter comments in the form of:
        # @param name [type=value] [default=value] [optional] Description
        if [[ "$line" =~ $_ARGIVO_REGEX_PARAM ]]; then
            is_directive_section=false

            # Annotations must only be used before the function declaration
            if [[ "$is_function_section" == false ]]; then
                local annotation_tail="${BASH_REMATCH[2]}"
                local annotation_name="${BASH_REMATCH[1]}"
                local -a parts=()

                # Let the checker report malformed quoted metadata consistently
                if ! _argivo::scan_typed_annotation "$annotation_tail" parts; then
                    read -r -a parts <<< "$annotation_tail"
                fi

                param_descr=""
                param_name="$annotation_name"
                param_type=""
                param_default=""
                param_default_set=false
                param_optional=false

                local i

                # Properties for parameters
                for ((i = 0; i < ${#parts[@]}; i++)); do
                    local token="${parts[$i]}"

                    # Type comment
                    if [[ "$token" =~ $_ARGIVO_REGEX_TYPE_TOKEN ]]; then
                        param_type="${BASH_REMATCH[1]}"
                        continue
                    fi

                    # Default comment
                    if _argivo::decode_default_token "$token" param_default; then
                        param_default_set=true
                        continue
                    fi

                    # Optional comment
                    if [[ "$token" == "optional" ]]; then
                        param_optional=true
                        continue
                    fi

                    # First token that is not metadata starts the description
                    param_descr="${parts[*]:$i}"
                    break
                done

                curr_params+=("$param_name")

                curr_param_descr["$param_name"]="$param_descr"
                curr_param_types["$param_name"]="$param_type"
                curr_param_defaults["$param_name"]="$param_default"
                curr_param_default_set["$param_name"]="$param_default_set"
                curr_param_optional["$param_name"]="$param_optional"
                curr_param_lines["$param_name"]="$line_number"
            fi

            continue
        fi

        # Check for declarative option comments in the form of:
        # @optparam name [type=value] [default=value] [excl=value] Description
        if [[ "$line" =~ $_ARGIVO_REGEX_OPTPARAM ]]; then
            is_directive_section=false

            # Annotations must only be used before the function declaration
            if [[ "$is_function_section" == false ]]; then
                local annotation_tail="${BASH_REMATCH[2]}"
                local annotation_name="${BASH_REMATCH[1]}"
                local -a parts=()

                # Let the checker report malformed quoted metadata consistently
                if ! _argivo::scan_typed_annotation "$annotation_tail" parts; then
                    read -r -a parts <<< "$annotation_tail"
                fi

                param_descr=""
                param_name="$annotation_name"
                param_type=""
                param_default=""
                param_default_set=false
                param_exclusion=""

                local i

                # Properties for option parameters
                for ((i = 0; i < ${#parts[@]}; i++)); do
                    local token="${parts[$i]}"

                    # Type comment
                    if [[ "$token" =~ $_ARGIVO_REGEX_TYPE_TOKEN ]]; then
                        param_type="${BASH_REMATCH[1]}"
                        continue
                    fi

                    # Default comment
                    if _argivo::decode_default_token "$token" param_default; then
                        param_default_set=true
                        continue
                    fi

                    # Exclusion group
                    if [[ "$token" =~ $_ARGIVO_REGEX_EXCL_TOKEN ]]; then
                        param_exclusion="${BASH_REMATCH[1]}"
                        continue
                    fi

                    # First token that is not metadata starts the description
                    param_descr="${parts[*]:$i}"
                    break
                done

                curr_optparams+=("$param_name")

                curr_optparam_descr["$param_name"]="$param_descr"
                curr_optparam_types["$param_name"]="$param_type"
                curr_optparam_defaults["$param_name"]="$param_default"
                curr_optparam_default_set["$param_name"]="$param_default_set"
                curr_optparam_exclusions["$param_name"]="$param_exclusion"
                curr_optparam_lines["$param_name"]="$line_number"
            fi

            continue
        fi

        # Check for examples in the form of:
        # @example This is an example for a function
        if [[ "$line" =~ $_ARGIVO_REGEX_EXAMPLE ]]; then
            is_directive_section=false

            # Annotations must only be used before the function declaration
            if [[ "$is_function_section" == false ]]; then
                curr_examples+=("${BASH_REMATCH[1]}")
            fi

            continue
        fi

        # Check for alias comments in the form of:
        # @alias alias_name
        if [[ "$line" =~ $_ARGIVO_REGEX_ALIAS ]]; then
            is_directive_section=false

            # Annotations must only be used before the function declaration
            if [[ "$is_function_section" == false ]]; then
                curr_alias="${BASH_REMATCH[1]}"
                curr_alias_line="$line_number"
            fi

            continue
        fi

        # Check for exclusion comments in the form of:
        # @excl exclusion_name
        if [[ "$line" =~ $_ARGIVO_REGEX_EXCL ]]; then
            is_directive_section=false

            # Annotations must only be used before the function declaration
            if [[ "$is_function_section" == false ]]; then
                read -r -a exclusions <<< "${BASH_REMATCH[1]}"
                curr_exclusions+=("${exclusions[@]}")

                local exclusion

                for exclusion in "${exclusions[@]}"; do
                    curr_exclusion_lines["$exclusion"]="$line_number"
                done
            fi

            continue
        fi

        # Check for requires comments in the form of:
        # @req function_name
        if [[ "$line" =~ $_ARGIVO_REGEX_REQ ]]; then
            is_directive_section=false

            # Annotations must only be used before the function declaration
            if [[ "$is_function_section" == false ]]; then
                read -r -a requires <<< "${BASH_REMATCH[1]}"
                curr_requires+=("${requires[@]}")

                local required

                for required in "${requires[@]}"; do
                    curr_requirement_lines["$required"]="$line_number"
                done
            fi

            continue
        fi

        # shellcheck disable=SC2155
        local function_name="$(_argivo::get_function_name "$line")"

        # Associate the collected description and parameters
        # of the current function with its name, if we found a function definition
        if [[ -n "$function_name" ]]; then
            is_directive_section=false

            # Initialize function body tracking
            _argivo::start_function_section "$line" is_function_section waiting_for_open_brace brace_depth

            # Store the function name for future checks
            _ARGIVO_FUNCTIONS["$function_name"]=1
            _ARGIVO_SOURCE_LINES["function:$function_name"]="$line_number"

			# Store the command or option name for future checks
            if [[ -n "$curr_option" ]]; then
                _ARGIVO_OPTIONS["$function_name"]="$curr_option"
                _ARGIVO_SOURCE_LINES["annotation:$function_name:option"]="$curr_option_line"
            else
                _ARGIVO_COMMANDS["$function_name"]=1
            fi

            # Hidden functions
            _ARGIVO_HIDDEN["$function_name"]="$curr_hidden"

            if [[ "$curr_hidden" == "true" ]]; then
                _ARGIVO_SOURCE_LINES["annotation:$function_name:hidden"]="$curr_hidden_line"
            fi

            curr_hidden=false
            curr_option=""
            curr_hidden_line=""
            curr_option_line=""

            # Script description
            if [[ "$function_name" == "main" ]]; then
                _ARGIVO_SCRIPT_DESCRIPTION="$curr_descr"

                if [[ -n "$curr_descr_line" ]]; then
                    _ARGIVO_SOURCE_LINES["annotation:$function_name:desc"]="$curr_descr_line"
                fi

                curr_descr=""
                curr_descr_line=""

            # Function description
            elif [[ -n "$curr_descr" ]]; then
                _ARGIVO_DESCRIPTIONS["$function_name"]="$curr_descr"
                _ARGIVO_SOURCE_LINES["annotation:$function_name:desc"]="$curr_descr_line"

                curr_descr=""
                curr_descr_line=""
            fi

            # Function parameters
            if ((${#curr_params[@]} > 0)); then
                _ARGIVO_PARAMS["$function_name"]="${curr_params[*]}"

                local param

                # Parameter properties
                for param in "${curr_params[@]}"; do
                    _ARGIVO_PARAM_DESCRIPTIONS["$function_name:$param"]="${curr_param_descr[$param]}"
                    _ARGIVO_PARAM_TYPES["$function_name:$param"]="${curr_param_types[$param]}"
                    _ARGIVO_PARAM_DEFAULTS["$function_name:$param"]="${curr_param_defaults[$param]}"
                    _ARGIVO_PARAM_DEFAULT_SET["$function_name:$param"]="${curr_param_default_set[$param]}"
                    _ARGIVO_PARAM_OPTIONAL["$function_name:$param"]="${curr_param_optional[$param]}"
                    _ARGIVO_SOURCE_LINES["parameter:$function_name:$param"]="${curr_param_lines[$param]}"
                done
            fi

            # Function option parameters
            if ((${#curr_optparams[@]} > 0)); then
                _ARGIVO_OPTPARAMS["$function_name"]="${curr_optparams[*]}"

                local optparam

                # Option parameter properties
                for optparam in "${curr_optparams[@]}"; do
                    _ARGIVO_OPTPARAM_DESCRIPTIONS["$function_name:$optparam"]="${curr_optparam_descr[$optparam]}"
                    _ARGIVO_OPTPARAM_TYPES["$function_name:$optparam"]="${curr_optparam_types[$optparam]}"
                    _ARGIVO_OPTPARAM_DEFAULTS["$function_name:$optparam"]="${curr_optparam_defaults[$optparam]}"
                    _ARGIVO_OPTPARAM_DEFAULT_SET["$function_name:$optparam"]="${curr_optparam_default_set[$optparam]}"
                    _ARGIVO_OPTPARAM_EXCLUSIONS["$function_name:$optparam"]="${curr_optparam_exclusions[$optparam]}"
                    _ARGIVO_SOURCE_LINES["optparam:$function_name:$optparam"]="${curr_optparam_lines[$optparam]}"
                done
            fi

            # Function alias
            if [[ -n "${curr_alias:-}" ]]; then
                _ARGIVO_ALIASES["$curr_alias"]="$function_name"
                _ARGIVO_SOURCE_LINES["annotation:$function_name:alias"]="$curr_alias_line"
                curr_alias=""
                curr_alias_line=""
            fi

            # Function examples
            if ((${#curr_examples[@]} > 0)); then
                _ARGIVO_EXAMPLES["$function_name"]="$(printf '%s\n' "${curr_examples[@]}")"
            fi

            # Function exclusions
            if ((${#curr_exclusions[@]} > 0)); then
                _ARGIVO_EXCLUSIONS["$function_name"]="${curr_exclusions[*]}"

                local exclusion

                for exclusion in "${curr_exclusions[@]}"; do
                    _ARGIVO_SOURCE_LINES["exclusion:$function_name:$exclusion"]="${curr_exclusion_lines[$exclusion]}"
                done
            fi

            # Function requires
            if ((${#curr_requires[@]} > 0)); then
                _ARGIVO_REQUIRES["$function_name"]="${curr_requires[*]}"

                local required

                for required in "${curr_requires[@]}"; do
                    _ARGIVO_SOURCE_LINES["requirement:$function_name:$required"]="${curr_requirement_lines[$required]}"
                done
            fi

            # Clean function annotations
            curr_params=()
            curr_optparams=()
            curr_examples=()
            curr_exclusions=()
            curr_requires=()

            # Clean parameter annotations
            curr_param_descr=()
            curr_param_types=()
            curr_param_defaults=()
            curr_param_default_set=()
            curr_param_optional=()
            curr_param_lines=()
            curr_optparam_descr=()
            curr_optparam_types=()
            curr_optparam_defaults=()
            curr_optparam_default_set=()
            curr_optparam_exclusions=()
            curr_optparam_lines=()
            curr_exclusion_lines=()
            curr_requirement_lines=()
        fi
    done < "$_script"

    # Remove trailing newline from script description
    _ARGIVO_SCRIPT_DESCRIPTION="${_ARGIVO_SCRIPT_DESCRIPTION%$'\n'}"

    # Mark script as parsed to avoid re-parsing the script
    _ARGIVO_SCRIPT_PARSED=true
}

# Discover all user-defined commands excluding those that are
# internal to argivo, private, or marked as hidden
function _argivo::get_commands() {
    local cmd

    # Return only public commands that can be invoked directly by users
    for cmd in "${!_ARGIVO_COMMANDS[@]}"; do
        _argivo::is_public_command "$cmd" || continue
        printf '%s\n' "$cmd"
    done | sort
}

# Check whether a command is public and can be invoked directly by users
function _argivo::is_public_command() {
    local command="$1"

    [[ -n "${_ARGIVO_COMMANDS[$command]:-}" ]] || return 1
    [[ "$command" != "main" ]] || return 1
    [[ "$command" != _* && "$command" != argivo::* ]] || return 1
    [[ "${_ARGIVO_HIDDEN[$command]:-false}" != "true" ]] || return 1
}

# Get the options associated with a command, sorted by their CLI name
function _argivo::get_command_options() {
    local command="$1"
    local option

    for option in "${!_ARGIVO_OPTIONS[@]}"; do
        [[ "${_ARGIVO_OPTIONS[$option]}" == "$command" ]] || continue
        printf '%s\n' "$option"
    done | sort
}

# Get declarative options for a command in declaration order
function _argivo::get_command_optparams() {
    local command="$1"
    local optparam

    for optparam in ${_ARGIVO_OPTPARAMS[$command]:-}; do
        printf '%s\n' "$optparam"
    done
}

# Check whether a declarative option belongs to a command
function _argivo::is_command_optparam() {
    local command="$1"
    local requested="$2"
    local optparam

    for optparam in ${_ARGIVO_OPTPARAMS[$command]:-}; do
        [[ "$optparam" == "$requested" ]] && return 0
    done

    return 1
}

# Convert an option function name into its public CLI name
function _argivo::get_option_cli_name() {
    printf '%s\n' "${1//_/-}"
}

# Resolve a command name or alias into its canonical function name
function _argivo::resolve_command_name() {
    local name="$1"
    [[ -n "$name" ]] || return 1

    if [[ -n "${_ARGIVO_COMMANDS[$name]:-}" ]]; then
        printf '%s\n' "$name"
        return 0
    fi

    if [[ -n "${_ARGIVO_ALIASES[$name]:-}" && -n "${_ARGIVO_COMMANDS[${_ARGIVO_ALIASES[$name]}]:-}" ]]; then
        printf '%s\n' "${_ARGIVO_ALIASES[$name]}"
        return 0
    fi

    return 1
}

# Get the alias of a given function, if it exists
function _argivo::get_alias() {
    local function_name="$1"
    local alias

    # Aliases are keyed by name, so search their values for the function
    for alias in "${!_ARGIVO_ALIASES[@]}"; do
        if [[ "${_ARGIVO_ALIASES[$alias]}" == "$function_name" ]]; then
            printf '%s\n' "$alias"
            return 0
        fi
    done

    return 1
}

# Get the exclusions of current script
function _argivo::get_exclusions() {
    local -A exclusions=()

    local function_name
    local exclusion

    # Count public commands in each exclusion group
    for function_name in "${!_ARGIVO_EXCLUSIONS[@]}"; do
        _argivo::is_public_command "$function_name" || continue

        for exclusion in ${_ARGIVO_EXCLUSIONS[$function_name]}; do
            exclusions["$exclusion"]=$((${exclusions[$exclusion]:-0} + 1))
        done
    done

    # Groups with fewer than two public commands have no user-facing conflict
    for exclusion in "${!exclusions[@]}"; do
        ((exclusions[$exclusion] > 1)) && printf '%s\n' "$exclusion"
    done | sort
}

# Get the commands that define requirements
function _argivo::get_requires() {
    local -A requires=()

    local function_name
    local required

    # Collect public commands that declare at least one public requirement
    for function_name in "${!_ARGIVO_REQUIRES[@]}"; do
        _argivo::is_public_command "$function_name" || continue

        for required in ${_ARGIVO_REQUIRES[$function_name]}; do
            if _argivo::is_public_command "$required"; then
                requires["$function_name"]=1
                break
            fi
        done
    done

    printf '%s\n' "${!requires[@]}" | sort
}

# Check whether a token is a valid negative value for a numeric parameter type
function _argivo::is_negative_numeric_parameter() {
    # A parameter type and candidate value are required
    (($# == 2)) || return 1

    # Store the declared type and candidate token
    local type="$1"
    local value="$2"

    # Positive values never need option-token disambiguation
    [[ "$value" == -* ]] || return 1

    # Delegate acceptance to the validator for supported numeric types
    case "$type" in
        number|integer|float) "argivo::is_${type}" "$value" ;;
        *) return 1 ;;
    esac
}
