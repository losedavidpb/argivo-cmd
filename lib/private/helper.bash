#!/usr/bin/env bash
#
# help.bash - automatic help script for argivo

set -Eeuo pipefail

# Prevent loading this module more than once
[[ -n "${_ARGIVO_HELPER_LOADED:-}" ]] && return 0
_ARGIVO_HELPER_LOADED=true

# Print help information for the user-defined commands
function _argivo::help_script() {
    local script_name

    # Iteration variables used to build command groups
    local command
    local group

    local function_name
    local function_group

    # Required command in the current dependency list
    local required

    # Generated lists displayed in each help section
    local command_list
    local exclusion_list
    local requirement_list

    # Commands collected for the current
    # exclusion or requirement entry
    local -a grouped_commands=()
    local -a requirements=()

    # Script was already defined in argivo, so
    # it is safe to use it here without checking for existence
    # shellcheck disable=SC2154
    script_name="$(basename "$_script")"

    # If a specific option is provided, show help for that option
    if [[ -n "${2:-}" && "$2" == -* ]]; then
        _argivo::help_option "$script_name" "$1" "$2" || return 1
        return 0
    fi

    # If a specific command is provided, show help for that command
    if [[ -n "${1:-}" ]]; then
        _argivo::help_cmd "$script_name" "$1" || return 1
        return 0
    fi

    # Usage message
    echo "Usage: $script_name <COMMAND> [ARGS...]"
    echo "$_ARGIVO_SCRIPT_DESCRIPTION"

    # Show documentation for main if it is documented
    _argivo::print_help "$script_name" "main"

    # Available commands
    command_list="$(_argivo::get_commands)"

    # Show the available commands of the script
    if [[ -n "$command_list" ]]; then
        echo
        echo "Available commands:"

        # Length of the longest generated usage string
        local usage_width=20

        # Keep descriptions aligned after the longest generated usage
        while read -r command; do
            local usage
            usage="$(_argivo::usage "$command")"
            ((${#usage} > usage_width)) && usage_width=${#usage}
        done <<< "$command_list"

        # Include each command with its usage and description
        while read -r command; do
            local usage
            local description

            # Prepare the usage and description message
            usage="$(_argivo::usage "$command")"
            description="${_ARGIVO_DESCRIPTIONS[$command]:-No description}"

            printf "  %-*s %s\n" "$usage_width" "$usage" "$description"
        done <<< "$command_list"
    fi

    # Mutually exclusive commands
    exclusion_list="$(_argivo::get_exclusions)"

    if [[ -n "$exclusion_list" ]]; then
        echo
        echo "Mutually exclusive commands:"

        while read -r group; do
            grouped_commands=()

            # Prepares commands for current group
            for function_name in "${!_ARGIVO_EXCLUSIONS[@]}"; do
                _argivo::is_public_command "$function_name" || continue

                for function_group in ${_ARGIVO_EXCLUSIONS[$function_name]}; do
                    if [[ "$function_group" == "$group" ]]; then
                        grouped_commands+=("$function_name")
                    fi
                done
            done

            printf "  %-20s %s\n" "@$group" "${grouped_commands[*]}"
        done <<< "$exclusion_list"
    fi

    # Required commands
    requirement_list="$(_argivo::get_requires)"

    if [[ -n "$requirement_list" ]]; then
        echo
        echo "Required commands:"

        while read -r command; do
            requirements=()

            # Prepares required commands for current function
            for required in ${_ARGIVO_REQUIRES[$command]}; do
                _argivo::is_public_command "$required" || continue
                requirements+=("$required")
            done

            printf "  %-20s %s\n" "$command" "${requirements[*]}"
        done <<< "$requirement_list"
    fi
}

# Print detailed help information for a specific command
function _argivo::help_cmd() {
    local script_name="$1"
    local command="$2"

    # Resolve command aliases to their real function names
    local resolved_command
    if resolved_command="$(_argivo::resolve_command_name "$command")"; then
        command="$resolved_command"
    fi

    # Check that the command exists
    if [[ -z "${_ARGIVO_COMMANDS[$command]:-}" ]]; then
        echo "error: unknown command: $command"
        return 1
    fi

    # Hidden commands cannot be executed directly
    if [[ "${_ARGIVO_HIDDEN[$command]:-false}" == "true" ]]; then
        echo "error: unknown command: $command"
        return 1
    fi

    # Private commands cannot be executed directly
    if [[ "$command" == _* || "$command" == argivo::* ]]; then
        echo "error: unknown command: $command"
        return 1
    fi

    # Usage message
    echo "Usage: $script_name $(_argivo::usage "$command")"

    # Show the description for the script
    if [[ "$command" == "main" ]]; then
        echo "$_ARGIVO_SCRIPT_DESCRIPTION"

    # Description for a specific command
    else
        echo "${_ARGIVO_DESCRIPTIONS[$command]:-No description}"
    fi

    _argivo::print_help "$script_name" "$command"
}

# Print detailed help information for a command option
function _argivo::help_option() {
    local script_name="$1"
    local command="$2"
    local option_token="$3"

    local resolved_command

    # Resolve command aliases to their real function names
    if resolved_command="$(_argivo::resolve_command_name "$command")"; then
        command="$resolved_command"
    fi

    # Check that the command is public or a defined main function
    if [[ "$command" != "main" || -z "${_ARGIVO_COMMANDS[main]:-}" ]]; then
        if ! _argivo::is_public_command "$command"; then
            echo "error: unknown command: $command"
            return 1
        fi
    fi

    local option_cli_name
    local option

    # Check for long option names (double dash)
    if [[ "$option_token" == --* ]]; then
        option_cli_name="${option_token#--}"
        option="${option_cli_name//-/_}"

    # Check for short option aliases (single dash)
    elif [[ "$option_token" == -* ]]; then
        option_cli_name="${option_token#-}"

        # Check if the short option alias exists in the alias map
        if [[ -n "$option_cli_name" ]]; then
            option="${_ARGIVO_ALIASES[$option_cli_name]:-}"
        else
            option=""
        fi

    # Check for options without dashes (long option names)
    else
        option="$option_token"
        option_cli_name="$(_argivo::get_option_cli_name "$option")"
    fi

    # Validate that the option exists
    if [[ -z "$option" ]]; then
        echo "error: unknown option for command '$command': $option_cli_name"
        return 1
    fi

    # Validate that the handler or declarative option belongs to the command
    if [[ "${_ARGIVO_OPTIONS[$option]:-}" != "$command" ]] &&
       ! _argivo::is_command_optparam "$command" "$option"; then
        echo "error: unknown option for command '$command': $option_cli_name"
        return 1
    fi

    local command_usage
    command_usage="$(_argivo::usage "$command")"
    command_usage="${command_usage%" [OPTIONS]"}"

    echo "Usage: $script_name $command_usage $(_argivo::option_usage "$option" "$command")"

    # Validate that the option parameter belongs to the command
    if _argivo::is_command_optparam "$command" "$option"; then
        echo "${_ARGIVO_OPTPARAM_DESCRIPTIONS["$command:$option"]:-No description}"
        _argivo::print_optparam "$command" "$option"
        _argivo::print_option_help_exclusions "$command" "$option"
        return 0
    fi

    echo "${_ARGIVO_DESCRIPTIONS[$option]:-No description}"
    _argivo::print_parameters "$option"

    # Show examples for the option
    if [[ -n "${_ARGIVO_EXAMPLES[$option]:-}" ]]; then
        echo
        echo "Examples:"

        local example

        while IFS= read -r example; do
            [[ -z "$example" ]] && continue

            printf "  %s %s --%s %s\n" \
                "$script_name" \
                "$command" \
                "$(_argivo::get_option_cli_name "$option")" \
                "$example"
        done <<< "${_ARGIVO_EXAMPLES[$option]}"
    fi

    _argivo::print_option_help_exclusions "$command" "$option"
}

# Print command documentation (without header)
function _argivo::print_help() {
    local script_name="$1"
    local command="$2"

    local example
    local function_group

    _argivo::print_parameters "$command"

    # Show options associated with this command
    local option_list
    option_list="$(_argivo::get_command_cli_options "$command")"

    # Show options for the command
    if [[ -n "$option_list" ]]; then
        echo
        echo "Options:"

        local option

        while read -r option; do
            [[ -z "$option" ]] && continue

            printf "  %-20s %s\n" \
                "$(_argivo::option_usage "$option" "$command")" \
                "$(_argivo::get_option_description "$command" "$option")"
        done <<< "$option_list"

        _argivo::print_option_exclusions "$command"
    fi

    # Show examples for the command
    if [[ -n "${_ARGIVO_EXAMPLES[$command]:-}" ]]; then
        echo
        echo "Examples:"

        while IFS= read -r example; do
            [[ -z "$example" ]] && continue

            # If the command is "main", show the script
            # name and example
            if [[ "$command" == "main" ]]; then
                printf "  %s %s\n" \
                    "$script_name" \
                    "$example"

            # If the command is not "main", show the
            # usage string for the command
            else
                printf "  %s %s %s\n" \
                    "$script_name" \
                    "$(_argivo::usage "$command" | sed 's/ \[[^]]*\]//g')" \
                    "$example"
            fi
        done <<< "${_ARGIVO_EXAMPLES[$command]}"
    fi

    # Show exclusions for the command
    if [[ -n "${_ARGIVO_EXCLUSIONS[$command]:-}" ]]; then
        local exclusion
        local exclusions_shown=false

        # Include all the commands of the @excl annotation
        for exclusion in ${_ARGIVO_EXCLUSIONS[$command]}; do
            local commands=()
            local function_name

            for function_name in "${!_ARGIVO_EXCLUSIONS[@]}"; do
                [[ "$function_name" == "$command" ]] && continue
                _argivo::is_public_command "$function_name" || continue

                for function_group in ${_ARGIVO_EXCLUSIONS[$function_name]}; do
                    if [[ "$function_group" == "$exclusion" ]]; then
                        commands+=("$function_name")
                    fi
                done
            done

            if ((${#commands[@]} > 0)); then
                if ! $exclusions_shown; then
                    echo
                    echo "Mutually exclusive with:"
                    exclusions_shown=true
                fi

                printf "  %-15s %s\n" "@$exclusion" "${commands[*]}"
            fi
        done
    fi

    # Show required commands
    if [[ -n "${_ARGIVO_REQUIRES[$command]:-}" ]]; then
        local commands=()
        local required

        # Include all the commands of the @req annotation
        for required in ${_ARGIVO_REQUIRES[$command]}; do
            _argivo::is_public_command "$required" || continue
            commands+=("$required")
        done

        if ((${#commands[@]} > 0)); then
            echo
            echo "Must be executed after:"
            printf "  %-15s %s\n" "$command" "${commands[*]}"
        fi
    fi
}

# Print detailed parameter metadata for a command or option
function _argivo::print_parameters() {
    local function_name="$1"

    # Function has no parameters, so there is nothing to show
    [[ -n "${_ARGIVO_PARAMS[$function_name]:-}" ]] || return 0

    echo
    echo "Arguments:"

    local max_descr

    # Get the maximum length of the parameter descriptions for formatting
    max_descr="$(_argivo::max_param_description_length "$function_name")"
    max_descr=$((max_descr + 4))

    local param

    # Print each parameter with its description and metadata
    for param in ${_ARGIVO_PARAMS[$function_name]}; do
        local key="$function_name:$param"
        local meta=""
        local type="${_ARGIVO_PARAM_TYPES[$key]:-}"

        # Include the type of the parameter
        [[ -n "$type" ]] && meta="type=$type"

        # Check if the parameter has a default value
        if [[ -n "${_ARGIVO_PARAM_DEFAULTS[$key]:-}" ]]; then
            meta="${meta:+$meta, }default=${_ARGIVO_PARAM_DEFAULTS[$key]}"
        fi

        # Check if the parameter is optional
        if [[ "${_ARGIVO_PARAM_OPTIONAL[$key]:-false}" == "true" ]]; then
            meta="${meta:+$meta, }optional"
        fi

        # Parameter has metadata besides the description
        if [[ -n "$meta" ]]; then
            printf "  %-12s %-*s [%s]\n" \
                "$param" "$max_descr" \
                "${_ARGIVO_PARAM_DESCRIPTIONS[$key]:-}" \
                "$meta"

        # Parameter has no metadata, just show the description
        else
            printf "  %-12s %s\n" \
                "$param" \
                "${_ARGIVO_PARAM_DESCRIPTIONS[$key]:-}"
        fi
    done
}

# Generate usage string for a given command based on its parameters
function _argivo::usage() {
    local command="$1"
    local alias_cmd

    local usage="$command"

    alias_cmd="$(_argivo::get_alias "$command" 2>/dev/null || true)"

    # Functions may not always have aliases
    if [[ -n "$alias_cmd" ]]; then
        usage="$alias_cmd, $command"
    fi

    local param

    # Add parameters to the usage string if they exist
    for param in ${_ARGIVO_PARAMS[$command]:-}; do
        usage+=" [$param]"
    done

    # Functions may have options that can be viewed with the --help option
    if [[ -n "$(_argivo::get_command_cli_options "$command")" ]]; then
        usage+=" [OPTIONS]"
    fi

    printf '%s\n' "$usage"
}

# Generate the usage string for a command option
function _argivo::option_usage() {
    local option="$1"
    local requested_parent="${2:-}"

    local alias_option
    local usage
    local param

    usage="--$(_argivo::get_option_cli_name "$option")"

    local optparam_parent=""
    local command

    # Get the command parent of current option
    for command in "${!_ARGIVO_OPTPARAMS[@]}"; do
        [[ -z "$requested_parent" || "$command" == "$requested_parent" ]] || continue

        # An option parameter has been found
        if _argivo::is_command_optparam "$command" "$option"; then
            optparam_parent="$command"
            break
        fi
    done

    # Command needs at least one option to print it in the usage section
    if [[ -n "$optparam_parent" ]]; then
        if [[ "${_ARGIVO_OPTPARAM_TYPES["$optparam_parent:$option"]:-}" == "boolean" ]]; then
            usage+=" [value]"
        else
            usage+=" [$option]"
        fi

        printf '%s\n' "$usage"
        return 0
    fi

    alias_option="$(_argivo::get_alias "$option" 2>/dev/null || true)"

    # Functions may not always have aliases
    if [[ -n "$alias_option" ]]; then
        usage="-$alias_option, $usage"
    fi

    # Add parameters to the usage string if they exist
    for param in ${_ARGIVO_PARAMS[$option]:-}; do
        usage+=" [$param]"
    done

    printf '%s\n' "$usage"
}

# List executable and declarative options together by public CLI name
function _argivo::get_command_cli_options() {
    local command="$1"
    local option
    local cli_name
    local -A options_by_cli=()

    # Index executable handlers by their public CLI name
    while read -r option; do
        [[ -n "$option" ]] || continue
        cli_name="$(_argivo::get_option_cli_name "$option")"
        options_by_cli["$cli_name"]="$option"
    done < <(_argivo::get_command_options "$command")

    # Add metadata-owned options to the same CLI namespace
    while read -r option; do
        [[ -n "$option" ]] || continue
        cli_name="$(_argivo::get_option_cli_name "$option")"
        options_by_cli["$cli_name"]="$option"
    done < <(_argivo::get_command_optparams "$command")

    ((${#options_by_cli[@]} > 0)) || return 0

    # Present both option kinds in deterministic CLI-name order
    while read -r cli_name; do
        printf '%s\n' "${options_by_cli[$cli_name]}"
    done < <(printf '%s\n' "${!options_by_cli[@]}" | sort)
}

# Return the description for either kind of command option
function _argivo::get_option_description() {
    local command="$1"
    local option="$2"

    # Option parameters might not have a description
    if _argivo::is_command_optparam "$command" "$option"; then
        printf '%s\n' "${_ARGIVO_OPTPARAM_DESCRIPTIONS["$command:$option"]:-No description}"
    else
        printf '%s\n' "${_ARGIVO_DESCRIPTIONS[$option]:-No description}"
    fi
}

# Print the synthetic scalar parameter exposed by a declarative option
function _argivo::print_optparam() {
    local command="$1"
    local option="$2"

    local key="$command:$option"
    local type="${_ARGIVO_OPTPARAM_TYPES[$key]:-}"
    local default="${_ARGIVO_OPTPARAM_DEFAULTS[$key]:-}"

    local parameter="$option"
    local meta=""

    # Include the declared type for every typed declarative option
    [[ -n "$type" ]] && meta="type=$type"

    # Boolean presence options use a generic value and never expose a default
    if [[ "$type" == "boolean" ]]; then
        parameter="value"

    # Other declarative options always expose their declared default
    else
        meta="${meta:+$meta, }default=$default"
    fi

    echo
    echo "Parameters:"
    printf "  %s  [%s]\n" "$parameter" "$meta"
}

# Get exclusion groups for an executable or declarative option
function _argivo::get_option_exclusions() {
    local command="$1"
    local option="$2"

    if _argivo::is_command_optparam "$command" "$option"; then
        printf '%s\n' "${_ARGIVO_OPTPARAM_EXCLUSIONS["$command:$option"]:-}"
    else
        printf '%s\n' "${_ARGIVO_EXCLUSIONS[$option]:-}"
    fi
}

# Show exclusion groups that contain at least two options of the same command
function _argivo::print_option_exclusions() {
    local command="$1"
    local option
    local group
    local member
    local -A group_count=()

    # Count the number of options in each exclusion group for the command
    while read -r option; do
        [[ -n "$option" ]] || continue

        for group in $(_argivo::get_option_exclusions "$command" "$option"); do
            group_count["$group"]=$((${group_count[$group]:-0} + 1))
        done
    done < <(_argivo::get_command_cli_options "$command")

    local heading_shown=false

    # Exclusion groups that contain at least two options of the same command
    for group in $(printf '%s\n' "${!group_count[@]}" | sort); do
        ((${group_count[$group]} >= 2)) || continue

        if ! $heading_shown; then
            echo
            echo "Mutually exclusive options:"
            heading_shown=true
        fi

        local -a members=()

        # Options that belong to the current exclusion group
        while read -r option; do
            [[ -n "$option" ]] || continue

            for member in $(_argivo::get_option_exclusions "$command" "$option"); do
                if [[ "$member" == "$group" ]]; then
                    members+=("--$(_argivo::get_option_cli_name "$option")")
                fi
            done
        done < <(_argivo::get_command_cli_options "$command")

        printf "  %-20s %s\n" "@$group" "${members[*]}"
    done
}

# Show the sibling options that conflict with a specific option
function _argivo::print_option_help_exclusions() {
    local command="$1"
    local option="$2"
    local group
    local sibling
    local sibling_group
    local heading_shown=false

    # Inspect only the exclusion groups declared by the selected option
    for group in $(_argivo::get_option_exclusions "$command" "$option"); do
        local -a siblings=()

        # Collect other options of the same command that share the group
        while read -r sibling; do
            [[ -z "$sibling" || "$sibling" == "$option" ]] && continue

            for sibling_group in $(_argivo::get_option_exclusions "$command" "$sibling"); do
                if [[ "$sibling_group" == "$group" ]]; then
                    siblings+=("--$(_argivo::get_option_cli_name "$sibling")")
                    break
                fi
            done
        done <<< "$(_argivo::get_command_cli_options "$command")"

        ((${#siblings[@]} > 0)) || continue

        if ! $heading_shown; then
            echo
            echo "Mutually exclusive with:"
            heading_shown=true
        fi

        printf "  %-15s %s\n" "@$group" "${siblings[*]}"
    done
}

# Get the length of the longest parameter description
function _argivo::max_param_description_length() {
    local command="$1"

    local max_descr=0
    local param

    # Update the length based on the longest descripcion
    for param in ${_ARGIVO_PARAMS[$command]:-}; do
        local descr="${_ARGIVO_PARAM_DESCRIPTIONS["$command:$param"]:-}"
        ((${#descr} > max_descr)) && max_descr=${#descr}
    done

    printf '%s\n' "$max_descr"
}
