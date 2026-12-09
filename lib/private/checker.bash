#!/usr/bin/env bash
#
# checker.bash - checker script for argivo

set -Eeuo pipefail

# Prevent loading this module more than once
[[ -n "${_ARGIVO_CHECKER_LOADED:-}" ]] && return 0
_ARGIVO_CHECKER_LOADED=true

# Check the syntax of an argivo script
function _argivo::check() {
    # An argivo script must be provided
    if (($# == 0)); then
        echo "error: no script provided for checking"
        echo "usage: argivo --check <script>"
        return 1
    fi

    local script="$1"
    shift

    # Verbose is disabled by default to avoid excessive output
    # during script execution and regular checks
    local verbose=false

    # Check the verbose mode
    if [[ "${1:-}" == "--verbose" ]]; then
        echo "Checking $(basename "$script")..."
        verbose=true
        shift
    fi

    # There should not be more arguments
    if (($# != 0)); then
        echo "error: unexpected argument: $1"
        return 1
    fi

    # Check that the script is a valid argivo script
    _argivo::validate_script_structure "$script" || return 1
    _argivo::validate_script_semantics "$script" || return 1
    _argivo::validate_optparam_cli_names || return 1
    _argivo::validate_internal_command_requirements || return 1
    _argivo::validate_command_dependencies || return 1

    # Show validation results if verbose is active
    if [[ "$verbose" == "true" ]]; then
        echo "✓ Script structure and entry point are valid"
        echo "✓ Bash syntax is valid"
        echo "✓ Directives and annotations are valid"
        echo "✓ Function names and aliases are valid and unique"
        echo "✓ Parameter and declarative option definitions are valid"
        echo "✓ Declarative option names have no CLI conflicts"
        echo "✓ Internal command argument requirements are satisfied"
        echo "✓ No circular command dependencies detected"

        echo
        echo "No issues found"
    fi

    return 0
}

# Perform basic checks of an Argivo script
function _argivo::validate_script_structure() {
    local script="$1"

    # The script must exist and be readable
    if [[ ! -f "$script" || ! -r "$script" ]]; then
        echo "error: script not found or is not readable"
        return 1
    fi

    # The argivo shebang should be included
    # shellcheck disable=SC2337
    if ! head -n1 "$script" | grep -qx "$_ARGIVO_REGEX_SHEBANG"; then
        echo "error: missing argivo shebang"
        return 1
    fi

    local syntax_error

    # Check the Bash syntax without executing the script
    if ! syntax_error="$("$BASH" -n "$script" 2>&1)"; then
        echo "error: invalid Bash syntax"
        printf '%s\n' "$syntax_error"
        return 1
    fi

    # Check for the presence of the main function
    if ! grep -Eq "$_ARGIVO_REGEX_MAIN" "$script"; then
        echo "error: missing main function"
        return 1
    fi

    return 0
}

# Perform semantic validation of an Argivo script
# shellcheck disable=SC2034
function _argivo::validate_script_semantics() {
    local script="$1"

    # Annotations and directives already declared
    # for the current function and script
    local -A annotations=()
    local -A directives=()

    # Flags to control the code sections
    local is_directive_section=true
    local waiting_for_open_brace=false
    local is_function_section=false
    local brace_depth=0
    local quote_state=""
    local previous_quote_state=""

    # Flags to track possible duplications
    local -A functions=()
    local -A aliases=()
    local -A exclusions=()
    local -A requires=()
    local -A parameters=()
    local -A optparams=()

    # Flags to track the state of the annotations
    local pending_annotations=false
    local hidden=false
    local alias=""
    local option=""
    local seen_optparam=false

    local line

    while IFS= read -r line; do
        # Empty or blank lines should not be considered
        [[ "$line" =~ $_ARGIVO_REGEX_EMPTY ]] && continue

        # Waiting for the opening brace of a function declaration
        if [[ "$waiting_for_open_brace" == true ]]; then
            _argivo::consume_open_brace "$line" waiting_for_open_brace brace_depth && continue

            echo "error: expected opening brace after function declaration"
            return 1
        fi

        # Preserve the quote state at the beginning of the line
        previous_quote_state="$quote_state"

        # Update brace depth and detect when the current function body ends
        _argivo::update_function_section "$line" is_function_section brace_depth quote_state

        # Ignore declarations inside multiline quoted strings
        [[ -n "$previous_quote_state" ]] && continue

        # A commented function declaration consumes its annotations without
        # registering an invokable function
        # shellcheck disable=SC2155
        local commented_function_name="$(_argivo::get_commented_function_name "$line")"

        if [[ -n "$commented_function_name" ]]; then
            pending_annotations=false
            hidden=false
            alias=""
            option=""
            exclusions=()
            requires=()
            parameters=()
            optparams=()
            seen_optparam=false
            annotations=()
            continue
        fi

        # shellcheck disable=SC2155
        local function_name="$(_argivo::get_function_name "$line")"

        # A new function definition has been declared
        if [[ -n "$function_name" ]]; then
            is_directive_section=false
            pending_annotations=false

            # Initialize function body tracking
            _argivo::start_function_section "$line" is_function_section waiting_for_open_brace brace_depth

            # Validate function
            _argivo::validate_main_function_annotations "$function_name" requires exclusions "$hidden" "$alias" "$option" || return 1
            _argivo::validate_visibility_annotations "$function_name" "$hidden" "$alias" || return 1
            _argivo::validate_option_annotations "$function_name" "$option" "$hidden" "$alias" requires || return 1
            _argivo::validate_name_not_reserved "$function_name" help || return 1
            _argivo::register_unique_value functions "$function_name" || return 1

            # Reset single-value annotations
            # for the next function
            hidden=false
            alias=""
            option=""

            # Reset annotation value registries
            # for the next function
            exclusions=()
            requires=()
            parameters=()
            optparams=()
            seen_optparam=false

            # Reset the annotation declaration
            # registry for the next function
            annotations=()

            continue
        fi

        # Check for annotations and directives in the script
        if [[ "$line" =~ $_ARGIVO_REGEX_ANNOTATION ]]; then
            local annotation="${BASH_REMATCH[1]}"
            local value="${BASH_REMATCH[2]}"

            # Annotations end the directive section and wait for a function
            if [[ "$annotation" != "argivo" ]]; then
                is_directive_section=false
                pending_annotations=true
            fi

            case $annotation in
                argivo)
                    local directive="${value%%=*}"
                    local directive_value="${value#*=}"

                    # Check @argivo requirements
                    _argivo::validate_declaration_section "$annotation" "$is_directive_section" true || return 1
                    _argivo::validate_required_value "$annotation" "$value" || return 1
                    _argivo::validate_value_syntax "$annotation" "$value" "$_ARGIVO_REGEX_DIRECTIVE_VALUE" || return 1
                    _argivo::register_unique_value directives "$directive" || return 1
                    _argivo::validate_directive_value "$annotation" "$directive" "$directive_value" || return 1
                ;;

                desc)
                    # Check @desc requirements
                    _argivo::validate_declaration_section "$annotation" "$is_function_section" false || return 1
                    _argivo::validate_required_value "$annotation" "$value" || return 1
                    _argivo::register_unique_value annotations "$annotation" || return 1
                ;;

                param)
                    local parameter="${value%%[[:space:]]*}"

                    # Check @param requirements
                    _argivo::validate_declaration_section "$annotation" "$is_function_section" false || return 1
                    _argivo::validate_parameter_order "$seen_optparam" || return 1
                    _argivo::validate_required_value "$annotation" "$value" || return 1
                    _argivo::validate_parameter_syntax "$value" || return 1
                    _argivo::register_unique_value parameters "$parameter" || return 1
                    _argivo::validate_parameter_type "$value" || return 1
                    _argivo::validate_parameter_default "$value" "$parameter" || return 1
                ;;

                optparam)
                    local optparam="${value%%[[:space:]]*}"

                    # Check @optparam requirements
                    _argivo::validate_declaration_section "$annotation" "$is_function_section" false || return 1
                    _argivo::validate_required_value "$annotation" "$value" || return 1
                    _argivo::validate_optparam_syntax "$value" || return 1
                    _argivo::register_unique_value optparams "$optparam" || return 1
                    _argivo::validate_name_not_reserved "$optparam" help || return 1
                    _argivo::validate_optparam_metadata "$value" "$optparam" || return 1

                    seen_optparam=true
                ;;

                alias)
                    alias="$value"

                    # Check @alias requirements
                    _argivo::validate_declaration_section "$annotation" "$is_function_section" false || return 1
                    _argivo::validate_required_value "$annotation" "$value" || return 1
                    _argivo::validate_value_syntax "$annotation" "$value" "$_ARGIVO_REGEX_IDENTIFIER" || return 1
                    _argivo::validate_name_not_reserved "$value" h || return 1
                    _argivo::validate_value_not_registered _ARGIVO_FUNCTIONS "$value" || return 1
                    _argivo::register_unique_value annotations "$annotation" || return 1
                    _argivo::register_unique_value aliases "$value" || return 1
                ;;

                hidden)
                    hidden=true

                    # Check @hidden requirements
                    _argivo::validate_declaration_section "$annotation" "$is_function_section" false || return 1
                    _argivo::validate_forbidden_value "$annotation" "$value" || return 1
                    _argivo::register_unique_value annotations "$annotation" || return 1
                ;;

                option)
                    option="$value"

                    # Check @option requirements
                    _argivo::validate_declaration_section "$annotation" "$is_function_section" false || return 1
                    _argivo::validate_required_value "$annotation" "$value" || return 1
                    _argivo::validate_value_syntax "$annotation" "$value" "$_ARGIVO_REGEX_IDENTIFIER" || return 1
                    _argivo::register_unique_value annotations "$annotation" || return 1
                ;;

                example)
                    # Check @example requirements
                    _argivo::validate_declaration_section "$annotation" "$is_function_section" false || return 1
                    _argivo::validate_required_value "$annotation" "$value" || return 1
                ;;

                excl)
                    # Check @excl requirements
                    _argivo::validate_declaration_section "$annotation" "$is_function_section" false || return 1
                    _argivo::validate_required_value "$annotation" "$value" || return 1
                    _argivo::validate_value_syntax "$annotation" "$value" "$_ARGIVO_REGEX_IDENTIFIER_LIST" || return 1
                    _argivo::register_unique_value annotations "$annotation" || return 1
                    _argivo::register_exclusion_groups "$value" exclusions || return 1
                ;;

                req)
                    # Check @req requirements
                    _argivo::validate_declaration_section "$annotation" "$is_function_section" false || return 1
                    _argivo::validate_required_value "$annotation" "$value" || return 1
                    _argivo::validate_value_syntax "$annotation" "$value" "$_ARGIVO_REGEX_IDENTIFIER_LIST" || return 1
                    _argivo::register_unique_value annotations "$annotation" || return 1
                    _argivo::register_command_requirements "$value" requires || return 1
                ;;

                # The annotation or directive is not supported
                *)
                    echo "error: unsupported annotation or directive: $annotation"
                    return 1
                ;;
            esac
        fi
    done < "$script"

    # There must not be any annotations without an associated function
    if $pending_annotations; then
        echo "error: annotations are not associated with a function"
        return 1
    fi

    # A function declaration cannot be left without an opening brace
    if $waiting_for_open_brace; then
        echo "error: expected opening brace after function declaration"
        return 1
    fi

    return 0
}

# Check that an annotation is allowed in the current section
function _argivo::validate_declaration_section() {
    local name="$1"
    local current_state="$2"
    local expected_state="$3"

    # The passed annotation can only be defined in
    # certain parts of the Argivo script
    if [[ "$current_state" != "$expected_state" ]]; then
        echo "error: @$name is not allowed in this section"
        return 1
    fi

    return 0
}

# Require ordinary parameters before declarative option parameters
function _argivo::validate_parameter_order() {
    local optparam_declared="$1"

    # Parameters need to always be declared before option parameters
    if [[ "$optparam_declared" == "true" ]]; then
        echo "error: @param cannot be declared after @optparam"
        return 1
    fi

    return 0
}

# Check that the passed annotation has a value
function _argivo::validate_required_value() {
    local name="$1"
    local value="$2"

    # The passed annotation requires a value
    if [[ -z "$value" ]]; then
        echo "error: @$name annotation requires a value"
        return 1
    fi

    return 0
}

# Check that the passed annotation does not have a value
function _argivo::validate_forbidden_value() {
    local name="$1"
    local value="$2"

    # The passed annotation does not require a value
    if [[ -n "$value" ]]; then
        echo "error: @$name annotation should not have a value"
        return 1
    fi

    return 0
}

# Check that the passed annotation has a valid syntax
function _argivo::validate_value_syntax() {
    local name="$1"
    local value="$2"
    local regex="$3"

    # Annotations and directives must conform
    # to their expected syntax
    if ! [[ "$value" =~ $regex ]]; then
        echo "error: invalid @$name syntax"
        return 1
    fi

    return 0
}

# Validate parameter metadata independently of its declaration order
function _argivo::validate_parameter_syntax() {
    local value="$1"

    # Validate the parameter name and general annotation shape
    if ! [[ "$value" =~ $_ARGIVO_REGEX_TYPED_ANNOTATION_SYNTAX ]]; then
        echo "error: invalid @param syntax"
        return 1
    fi

    local -a parts=()

    # Split the annotation into its name, metadata, and description tokens
    if ! _argivo::scan_typed_annotation "$value" parts; then
        echo "error: invalid @param syntax"
        return 1
    fi

    # Track metadata names so each property can only be declared once
    local -A seen=()
    local i token metadata_name

    # Metadata may appear in any order before the description starts
    for ((i = 1; i < ${#parts[@]}; i++)); do
        token="${parts[$i]}"
        metadata_name=""

        # Check for metadata tokens and validate their syntax
        case "$token" in
            type=*)
                # Check type syntax
                if ! [[ "$token" =~ $_ARGIVO_REGEX_TYPE_TOKEN ]]; then
                    echo "error: invalid @param syntax"
                    return 1
                fi

                metadata_name="type"
            ;;

            default=*)
                local decoded_default

                # Check default syntax
                if ! _argivo::decode_default_token "$token" decoded_default; then
                    echo "error: invalid @param syntax"
                    return 1
                fi

                metadata_name="default"
            ;;

            optional)
                # Optional is declared without an assignation
                metadata_name="optional"
            ;;

            # Token is not supported in Argivo
            *=*)
                echo "error: invalid @param syntax"
                return 1
            ;;

            # The first non-metadata token marks the start of the description
            *)
                break
            ;;
        esac

        # Reject a property that has already appeared in this annotation
        if [[ -n "${seen[$metadata_name]:-}" ]]; then
            echo "error: duplicate @param metadata: $metadata_name"
            return 1
        fi

        seen["$metadata_name"]=1
    done

    return 0
}

# Return one parameter metadata value declared before its description
function _argivo::get_typed_metadata() {
    local value="$1"
    local requested="$2"

    local -a parts=()

    # Split the annotation so metadata can be inspected token by token
    _argivo::scan_typed_annotation "$value" parts || return 1

    local i token

    # Search only the metadata prefix, as the first description
    # token ends the operation
    for ((i = 1; i < ${#parts[@]}; i++)); do
        token="${parts[$i]}"

        # Check for token "type"
        if [[ "$token" =~ $_ARGIVO_REGEX_TYPE_TOKEN ]]; then
            if [[ "$requested" == "type" ]]; then
                printf '%s\n' "${BASH_REMATCH[1]}"
                return 0
            fi

            continue
        fi

        local decoded_default

        # Check for token "default"
        if _argivo::decode_default_token "$token" decoded_default; then
            if [[ "$requested" == "default" ]]; then
                printf '%s\n' "$decoded_default"
                return 0
            fi

            continue
        fi

        # Optional is declared without an assignation
        [[ "$token" == "optional" ]] && continue

        # Stop searching when the first description
        # token is encountered
        break
    done

    return 1
}

# Validate the restricted metadata grammar for declarative command options
function _argivo::validate_optparam_syntax() {
    local value="$1"

    # Validate the option name and general annotation shape
    if ! [[ "$value" =~ $_ARGIVO_REGEX_TYPED_ANNOTATION_SYNTAX ]]; then
        echo "error: invalid @optparam syntax"
        return 1
    fi

    local -a parts=()

    # Split the annotation into its name, metadata, and description tokens
    if ! _argivo::scan_typed_annotation "$value" parts; then
        echo "error: invalid @optparam syntax"
        return 1
    fi

    # Track metadata names and the boundary where the description starts
    local -A seen=()
    local description_started=false
    local exclusion_seen=false
    local i token metadata_name

    for ((i = 1; i < ${#parts[@]}; i++)); do
        token="${parts[$i]}"
        metadata_name=""

        # Recognised metadata cannot resume after description text
        if $description_started; then
            if [[ "$token" == type=* || "$token" == default=* || "$token" == excl=* ]]; then
                echo "error: @optparam metadata cannot follow its description"
                return 1
            fi

            continue
        fi

        # Validate the restricted metadata prefix before the description
        case "$token" in
            type=*)
                if $exclusion_seen; then
                    echo "error: @optparam excl metadata must immediately precede its description"
                    return 1
                fi

                # Check type syntax
                if ! [[ "$token" =~ $_ARGIVO_REGEX_TYPE_TOKEN ]]; then
                    echo "error: invalid @optparam syntax"
                    return 1
                fi

                metadata_name="type"
            ;;

            default=*)
                if $exclusion_seen; then
                    echo "error: @optparam excl metadata must immediately precede its description"
                    return 1
                fi

				local decoded_default

                # Check default syntax
                if ! _argivo::decode_default_token "$token" decoded_default; then
                    echo "error: invalid @optparam syntax"
                    return 1
                fi

                metadata_name="default"
            ;;

            excl=*)
                # Check exclusion-group syntax
                if ! [[ "$token" =~ $_ARGIVO_REGEX_EXCL_TOKEN ]]; then
                    echo "error: invalid @optparam syntax"
                    return 1
                fi

                metadata_name="excl"
                exclusion_seen=true
            ;;

            optional)
                # Optional is reserved for command parameters, as @optparam
                # needs to allways be declared with default
                echo "error: unsupported @optparam property: optional"
                return 1
            ;;

            # Token is not supported in Argivo
            *=*)
                echo "error: unsupported @optparam property: ${token%%=*}"
                return 1
            ;;

            # The first non-metadata token marks the start of the description
            *)
                description_started=true
                continue
            ;;
        esac

        # Each supported metadata property may only appear once
        if [[ -n "${seen[$metadata_name]:-}" ]]; then
            echo "error: duplicate @optparam metadata: $metadata_name"
            return 1
        fi

        seen["$metadata_name"]=1
    done

    return 0
}

# Enforce boolean semantics and validate non-boolean defaults
function _argivo::validate_optparam_metadata() {
    local value="$1"
    local optparam="$2"
    local type=""
    local default=""
    local default_declared=false

    # The declared identifier must also produce a valid long option name
    if [[ ! "$(_argivo::get_option_cli_name "$optparam")" =~ $_ARGIVO_REGEX_LONG_OPTION_NAME ]]; then
        echo "error: invalid @optparam name: $optparam"
        return 1
    fi

    type="$(_argivo::get_typed_metadata "$value" type 2>/dev/null || true)"

    # Resolve the shared typed-value metadata before applying optparam rules
    if default="$(_argivo::get_typed_metadata "$value" default 2>/dev/null)"; then
        default_declared=true
    fi

    # Boolean optparams use presence semantics and canonical true/false values
    if [[ "$type" == "boolean" ]]; then
        if $default_declared; then
            echo "error: boolean @optparam '$optparam' cannot declare a default"
            return 1
        fi

        return 0
    fi

    # Non-boolean types use the established public validator registry
    if [[ -n "$type" ]] && ! declare -F "argivo::is_$type" >/dev/null; then
        echo "error: unknown parameter type: $type"
        return 1
    fi

    # Every non-boolean declarative option needs an initial value
    if ! $default_declared; then
        echo "error: non-boolean @optparam '$optparam' requires a default"
        return 1
    fi

    # Typed defaults must satisfy the same validator as supplied values
    if [[ -n "$type" ]] && ! "argivo::is_$type" "$default"; then
        echo "error: invalid default value '$default' for @optparam '$optparam'"
        return 1
    fi

    return 0
}

# Reject CLI names that would make command or option resolution ambiguous
function _argivo::validate_optparam_cli_names() {
    local command optparam cli_name candidate alias target

    # Inspect every declarative option in its parent command namespace
    for command in "${!_ARGIVO_OPTPARAMS[@]}"; do
        for optparam in ${_ARGIVO_OPTPARAMS[$command]}; do
            cli_name="$(_argivo::get_option_cli_name "$optparam")"

            # Command names occupy the same bare token namespace
            for candidate in "${!_ARGIVO_COMMANDS[@]}"; do
                if [[ "$cli_name" == "$candidate" ]]; then
                    echo "error: declarative option '$cli_name' conflicts with command '$candidate'"
                    return 1
                fi
            done

            # Sibling executable handlers share the long-option namespace
            for candidate in "${!_ARGIVO_OPTIONS[@]}"; do
                [[ "${_ARGIVO_OPTIONS[$candidate]}" == "$command" ]] || continue

                if [[ "$cli_name" == "$(_argivo::get_option_cli_name "$candidate")" ]]; then
                    echo "error: duplicate option name for command '$command': $cli_name"
                    return 1
                fi
            done

            # Command aliases and sibling handler aliases must remain unambiguous
            for alias in "${!_ARGIVO_ALIASES[@]}"; do
                target="${_ARGIVO_ALIASES[$alias]}"

                # Check for conflicts with command aliases and sibling option aliases
                if [[ "$cli_name" == "$alias" ]]; then
                    if [[ -n "${_ARGIVO_COMMANDS[$target]:-}" ]] || [[ "${_ARGIVO_OPTIONS[$target]:-}" == "$command" ]]; then
                        echo "error: declarative option '$cli_name' conflicts with alias '$alias'"
                        return 1
                    fi
                fi
            done
        done
    done

    return 0
}

# Validate an Argivo directive value
function _argivo::validate_directive_value() {
    local annotation="$1"
    local directive="$2"
    local value="$3"

    case "$directive" in
        check)
            # Check @argivo check requirements
            _argivo::validate_value_syntax "$annotation $directive" "$value" "$_ARGIVO_REGEX_BOOLEAN" || return 1
        ;;

        version)
            # Check @argivo version requirements
            _argivo::validate_value_syntax "$annotation $directive" "$value" "$_ARGIVO_REGEX_VERSION" || return 1
            _argivo::validate_version_compatibility "$value" || return 1
        ;;

        # Directive is not currently supported in Argivo
        *)
            echo "error: unsupported @$annotation directive: $directive"
            return 1
        ;;
    esac

    return 0
}

# Check that the required Argivo version is compatible
function _argivo::validate_version_compatibility() {
    local required_version="$1"

    # Get the required and current major version
    local required_major="${required_version%%.*}"
    local current_major="${_ARGIVO_VERSION%%.*}"

    # Compatibility requires the script and interpreter
    # to share the same major version
    if [[ "$required_major" != "$current_major" ]]; then
        echo "error: this script requires Argivo $required_major.x.x (current: $_ARGIVO_VERSION)"
        return 1
    fi

    return 0
}

# Check annotations that are not allowed on the main function
function _argivo::validate_main_function_annotations() {
    local function_name="$1"
    local -n required="$2"
    local -n excluded="$3"
    local hidden="$4"
    local alias="$5"
    local option="$6"

    # These requirements are only applied on the main function
    if [[ "$function_name" == "main" ]]; then
        if [[ -n "${required[*]}" || -n "${excluded[*]}" || "$hidden" == true || -n "$alias" || -n "$option" ]]; then
            echo "error: main function cannot use @alias, @req, @excl, @hidden or @option"
            return 1
        fi
    fi

    return 0
}

# Check the declaration and annotation restrictions of a command option
function _argivo::validate_option_annotations() {
    local function_name="$1"
    local parent="$2"
    local hidden="$3"
    local alias="$4"
    local -n required="$5"

    # Regular commands do not declare a parent command
    [[ -n "$parent" ]] || return 0

    # Option handlers must be public functions
    if [[ "$function_name" == _* || "$function_name" == argivo::* ]]; then
        echo "error: private function '$function_name' cannot be a command option"
        return 1
    fi

    # Options cannot be hidden or depend on other commands
    if [[ "$hidden" == "true" || -n "${required[*]}" ]]; then
        echo "error: option '$function_name' cannot use @hidden or @req"
        return 1
    fi

    # The parent must be a public command that can be invoked directly
    if [[ -z "${_ARGIVO_COMMANDS[$parent]:-}" ]] || ! _argivo::is_public_command "$parent"; then
        echo "error: invalid parent command '$parent' for option '$function_name'"
        return 1
    fi

    return 0
}

# Check annotations that conflict with hidden or private command visibility
function _argivo::validate_visibility_annotations() {
    local command="$1"
    local hidden="$2"
    local alias="$3"

    # Commands without aliases have no visibility conflict
    [[ -z "$alias" ]] && return 0

    # Hidden commands cannot expose a public alias
    if [[ "$hidden" == "true" ]]; then
        echo "error: hidden command '$command' cannot define an alias"
        return 1
    fi

    # Private commands cannot expose a public alias
    if [[ "$command" == _* || "$command" == argivo::* ]]; then
        echo "error: private command '$command' cannot define an alias"
        return 1
    fi

    return 0
}

# Reject automatic internal requirements whose arguments cannot be inferred
function _argivo::validate_internal_command_requirements() {
    local command
    local required
    local param
    local key
    local default_set
    local optional
    local visibility
    local missing_params_text

    local -a missing_params=()

    # Inspect the requirements declared by every command
    for command in "${!_ARGIVO_REQUIRES[@]}"; do
        for required in ${_ARGIVO_REQUIRES[$command]}; do
            visibility=""

            # Hidden and private requirements cannot be provided directly by the user
            if [[ "${_ARGIVO_HIDDEN[$required]:-false}" == "true" ]]; then
                visibility="hidden"
            elif [[ "$required" == _* || "$required" == argivo::* ]]; then
                visibility="private"
            else
                continue
            fi

            missing_params=()

            # Collect arguments that cannot be inferred automatically
            for param in ${_ARGIVO_PARAMS[$required]:-}; do
                key="$required:$param"
                default_set="${_ARGIVO_PARAM_DEFAULT_SET[$key]:-false}"
                optional="${_ARGIVO_PARAM_OPTIONAL[$key]:-false}"

                # Parameters without a default or optional marker require user input
                if [[ "$default_set" != "true" && "$optional" != "true" ]]; then
                    missing_params+=("$param")
                fi
            done

            # Internal requirements must be executable without user input
            if ((${#missing_params[@]} > 0)); then
                printf -v missing_params_text '%s, ' "${missing_params[@]}"
                missing_params_text="${missing_params_text%, }"

                echo "error: $visibility command '$required' required by '$command' has mandatory parameters: $missing_params_text"
                return 1
            fi
        done
    done

    return 0
}

# Check that a name is not reserved
function _argivo::validate_name_not_reserved() {
    local name="$1"
    shift

    local reserved

    # The list of passed values must not have any reserved
    # name used by the Argivo interpreter
    for reserved in "$@"; do
        if [[ "$name" == "$reserved" ]]; then
            echo "error: reserved name: $name"
            return 1
        fi
    done

    return 0
}

# Check that the passed parameter type is supported
function _argivo::validate_parameter_type() {
    local value="$1"
    local type

    # Validate the declared type when the annotation provides one
    if type="$(_argivo::get_typed_metadata "$value" type)"; then
        local validator="argivo::is_$type"

        # There must be a public function associated
        # with the passed parameter type
        if ! declare -F "$validator" >/dev/null; then
            echo "error: unknown parameter type: $type"
            return 1
        fi
    fi

    return 0
}

# Check that the default value is valid for its type
function _argivo::validate_parameter_default() {
    local value="$1"
    local parameter="$2"
    local default

    # Defaults require a declared type and must satisfy its validator
    if default="$(_argivo::get_typed_metadata "$value" default)"; then
        local type

        if type="$(_argivo::get_typed_metadata "$value" type)"; then
            local validator="argivo::is_$type"

            # The default value must be valid for the
            # parameter's declared type
            if ! "$validator" "$default"; then
                echo "error: invalid default value '$default' for parameter '$parameter'"
                return 1
            fi
        else
            echo "error: default value '$default' declared without a parameter type for '$parameter'"
            return 1
        fi
    fi

    return 0
}

# Check that a value is not registered in an associative array
function _argivo::validate_value_not_registered() {
    local registry_name="$1"
    local -n registry="$registry_name"
    local value="$2"

    # Values must be unique within their registry
    if [[ -n "${registry[$value]:-}" ]]; then
        echo "error: value '$value' is already registered"
        return 1
    fi

    return 0
}

# Check that a value is registered in an associative array
function _argivo::validate_value_registered() {
    local registry_name="$1"
    local -n registry="$registry_name"
    local value="$2"

    # The value must already exist in the registry
    if [[ -z "${registry[$value]:-}" ]]; then
        echo "error: value '$value' is not registered"
        return 1
    fi

    return 0
}

# Register a unique value in an associative array
function _argivo::register_unique_value() {
    local registry_name="$1"
    local -n registry="$registry_name"
    local key="$2"

    # Ensure the key has not already been registered
    _argivo::validate_value_not_registered "$registry_name" "$key" || return 1

    # Store the key in the registry
    registry["$key"]=1
    return 0
}

# Register exclusion groups and reject duplicate declarations
function _argivo::register_exclusion_groups() {
    local value="$1"
    local registry_name="$2"

    local group

    # Register each exclusion group while enforcing uniqueness
    for group in $value; do
        _argivo::register_unique_value "$registry_name" "$group" || return 1
    done

    return 0
}

# Register command requirements and validate their existence
function _argivo::register_command_requirements() {
    local value="$1"
    local registry_name="$2"

    local required

    # Register each requirement after confirming the command exists
    for required in $value; do
        _argivo::validate_value_registered _ARGIVO_COMMANDS "$required" || return 1
        _argivo::register_unique_value "$registry_name" "$required" || return 1
    done

    return 0
}

# Check that command dependencies do not contain cycles
function _argivo::validate_command_dependencies() {
    local -A dependency_count=()
    local -A dependent_commands=()
    local -a ready_commands=()

    local command
    local required
    local dependent

    # Initialize the number of requirements for every command
    for command in "${!_ARGIVO_COMMANDS[@]}"; do
        dependency_count["$command"]=0
    done

    # Count requirements and build the reverse dependency graph
    for command in "${!_ARGIVO_REQUIRES[@]}"; do
        for required in ${_ARGIVO_REQUIRES[$command]}; do
            dependency_count["$command"]=$((
                ${dependency_count[$command]} + 1
            ))

            if [[ -n "${dependent_commands[$required]:-}" ]]; then
                dependent_commands["$required"]+=" $command"
            else
                dependent_commands["$required"]="$command"
            fi
        done
    done

    # Commands without requirements are ready to be processed
    for command in "${!_ARGIVO_COMMANDS[@]}"; do
        if [[ "${dependency_count[$command]}" == "0" ]]; then
            ready_commands+=("$command")
        fi
    done

    local queue_index=0
    local processed_commands=0

    # Process commands in dependency order and release their dependents
    while ((queue_index < ${#ready_commands[@]})); do
        command="${ready_commands[$queue_index]}"
        queue_index=$((queue_index + 1))
        processed_commands=$((processed_commands + 1))

        for dependent in ${dependent_commands[$command]:-}; do
            dependency_count["$dependent"]=$((
                ${dependency_count[$dependent]} - 1
            ))

            if [[ "${dependency_count[$dependent]}" == "0" ]]; then
                ready_commands+=("$dependent")
            fi
        done
    done

    # Unprocessed commands indicate at least one dependency cycle
    if ((processed_commands != ${#_ARGIVO_COMMANDS[@]})); then
        echo "error: circular command dependency detected"
        return 1
    fi

    return 0
}
