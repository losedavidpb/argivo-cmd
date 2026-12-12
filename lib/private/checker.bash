#!/usr/bin/env bash
#
# checker.bash - checker script for argivo

set -Eeuo pipefail

# Prevent loading this module more than once
[[ -n "${_ARGIVO_CHECKER_LOADED:-}" ]] && return 0
_ARGIVO_CHECKER_LOADED=true

# Current source context for validation diagnostics
_ARGIVO_VALIDATION_SCRIPT=""
_ARGIVO_VALIDATION_LINE=""
_ARGIVO_CHECK_MODE="first"
_ARGIVO_VALIDATION_ERRORS=0
_ARGIVO_VALIDATION_STRUCTURE_BLOCKED=false

# Check the syntax of an argivo script
function _argivo::check() {
    # An argivo script must be provided
    if (($# == 0)); then
        echo "error: no script provided for checking" >&2
        echo "usage: argivo --check <script>" >&2
        return 1
    fi

    local script="$1"
    shift

	# Prepare the initial validation state
    _ARGIVO_VALIDATION_SCRIPT="$script"
    _ARGIVO_VALIDATION_LINE=""
    _ARGIVO_CHECK_MODE="first"
    _ARGIVO_VALIDATION_ERRORS=0
    _ARGIVO_VALIDATION_STRUCTURE_BLOCKED=false

    # Verbose is disabled by default to avoid excessive output
    # during script execution and regular checks
    local verbose=false

    # Resolve checker options without exposing them as script arguments
    while (($# > 0)); do
        case "$1" in
            --mode=first|--mode=all)
                _ARGIVO_CHECK_MODE="${1#--mode=}"
            ;;

            --verbose)
                echo "Checking $(basename "$script")..." >&2
                verbose=true
            ;;

            *)
                echo "error: unexpected argument: $1" >&2
                return 1
            ;;
        esac

        shift
    done

    # Check that the script is a valid argivo script
    _argivo::validate_script_structure "$script" || {
        [[ "$_ARGIVO_CHECK_MODE" == "all" ]] || return 1
    }

	# Validate semantics only when structural errors do not prevent it
    if [[ "$_ARGIVO_VALIDATION_STRUCTURE_BLOCKED" != "true" ]]; then
        _argivo::validate_script_semantics "$script" || {
            [[ "$_ARGIVO_CHECK_MODE" == "all" ]] || return 1
        }
    fi

    _ARGIVO_VALIDATION_LINE=""

    # Global metadata checks require a completely reliable semantic model
	if ((_ARGIVO_VALIDATION_ERRORS == 0)); then
		_argivo::validate_optparam_cli_names || _argivo::validation_can_continue || return 1
		_argivo::validate_internal_command_requirements || _argivo::validation_can_continue || return 1
		_argivo::validate_command_dependencies || _argivo::validation_can_continue || return 1
	fi

	# Reject the script if any validation errors have been detected
    ((_ARGIVO_VALIDATION_ERRORS == 0)) || return 1

    # Show validation results if verbose is active
    if [[ "$verbose" == "true" ]]; then
        echo "✓ Script structure and entry point are valid" >&2
        echo "✓ Bash syntax is valid" >&2
        echo "✓ Directives and annotations are valid" >&2
        echo "✓ Function names and aliases are valid and unique" >&2
        echo "✓ Parameter and declarative option definitions are valid" >&2
        echo "✓ Declarative option names have no CLI conflicts" >&2
        echo "✓ Internal command argument requirements are satisfied" >&2
        echo "✓ No circular command dependencies detected" >&2

        echo >&2
        echo "No issues found" >&2
    fi

    return 0
}

# Report a validation failure with its source location when available
function _argivo::validation_error() {
    local message="$1"
    local line="${2:-${_ARGIVO_VALIDATION_LINE:-}}"

	# Consider the error in the total validation error count
	_ARGIVO_VALIDATION_ERRORS=$((_ARGIVO_VALIDATION_ERRORS + 1))

    if [[ -n "${_ARGIVO_VALIDATION_SCRIPT:-}" ]]; then
        local script_name="${_ARGIVO_VALIDATION_SCRIPT##*/}"

        # Identify the exact declaration when validation resolved its line
        if [[ -n "$line" ]]; then
            printf 'error: %s:%s: %s\n' "$script_name" "$line" "$message" >&2

        # Script-wide failures have no single source line
        else
            printf 'error: %s: %s\n' "$script_name" "$message" >&2
        fi

    # Failures raised before selecting a script have no source context
    else
        printf 'error: %s\n' "$message" >&2
    fi
}

# Continue after a failed validation unit only when collecting all diagnostics
function _argivo::validation_can_continue() {
    [[ "${_ARGIVO_CHECK_MODE:-first}" == "all" ]]
}

# Perform basic checks of an Argivo script
function _argivo::validate_script_structure() {
    local script="$1"
    local initial_errors="$_ARGIVO_VALIDATION_ERRORS"

    # The script must exist and be readable
    if [[ ! -f "$script" || ! -r "$script" ]]; then
        echo "error: script not found or is not readable" >&2
        _ARGIVO_VALIDATION_ERRORS=$((_ARGIVO_VALIDATION_ERRORS + 1))
        _ARGIVO_VALIDATION_STRUCTURE_BLOCKED=true
        return 1
    fi

    # The argivo shebang should be included
    # shellcheck disable=SC2337
    if ! head -n1 "$script" | grep -qx "$_ARGIVO_REGEX_SHEBANG"; then
        _argivo::validation_error "missing argivo shebang" 1
        _argivo::validation_can_continue || return 1
    fi

    local syntax_error

    # Check the Bash syntax without executing the script
    if ! syntax_error="$("$BASH" -n "$script" 2>&1)"; then
        _argivo::validation_error "invalid Bash syntax"
        printf '%s\n' "$syntax_error" >&2

        _ARGIVO_VALIDATION_STRUCTURE_BLOCKED=true
        _argivo::validation_can_continue || return 1
    fi

    # Check for the presence of the main function
    if ! grep -Eq "$_ARGIVO_REGEX_MAIN" "$script"; then
        _argivo::validation_error "missing main function"
        _argivo::validation_can_continue || return 1
    fi

    ((_ARGIVO_VALIDATION_ERRORS == initial_errors))
}

# Perform semantic validation of an Argivo script
# shellcheck disable=SC2034
function _argivo::validate_script_semantics() {
    local script="$1"
    local initial_errors="$_ARGIVO_VALIDATION_ERRORS"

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
    local -A annotation_lines=()

    # Flags to track the state of the annotations
    local pending_annotations=false
    local pending_annotation_line=""
    local hidden=false
    local alias=""
    local option=""
    local seen_optparam=false
    local function_declaration_line=""

    local line
    local line_number=0

    while IFS= read -r line; do
        line_number=$((line_number + 1))
        _ARGIVO_VALIDATION_LINE="$line_number"

        # Empty or blank lines should not be considered
        [[ "$line" =~ $_ARGIVO_REGEX_EMPTY ]] && continue

        # Waiting for the opening brace of a function declaration
        if [[ "$waiting_for_open_brace" == true ]]; then
            _argivo::consume_open_brace "$line" waiting_for_open_brace brace_depth && continue

            _argivo::validation_error "expected opening brace after function declaration" "$function_declaration_line"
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

		# Since the function is commented, annotations must be reset so future
		# detected commands or options do not use them
        if [[ -n "$commented_function_name" ]]; then
            pending_annotations=false
            pending_annotation_line=""
            hidden=false
            alias=""
            option=""
            exclusions=()
            requires=()
            parameters=()
            optparams=()
            seen_optparam=false
            annotations=()
            annotation_lines=()
            continue
        fi

        # shellcheck disable=SC2155
        local function_name="$(_argivo::get_function_name "$line")"

        # A new function definition has been declared
        if [[ -n "$function_name" ]]; then
            is_directive_section=false
            pending_annotations=false
            pending_annotation_line=""
            function_declaration_line="$line_number"

            # Initialize function body tracking
            _argivo::start_function_section "$line" is_function_section waiting_for_open_brace brace_depth

            # Validate function
            _ARGIVO_VALIDATION_LINE="$function_declaration_line"

            # Locate the earliest annotation forbidden on the main function
            local restricted_annotation

            for restricted_annotation in alias req excl hidden option; do
                local restricted_line="${annotation_lines[$restricted_annotation]:-}"

                # Ignore annotations that were not declared for this function
                if [[ -n "$restricted_line" ]]; then
                    local is_function_line=$((_ARGIVO_VALIDATION_LINE == function_declaration_line))
                    local is_earlier_line=$((restricted_line < _ARGIVO_VALIDATION_LINE))

                    # Prefer the first annotation and retain the earliest one thereafter
                    if ((is_function_line || is_earlier_line)); then
                        _ARGIVO_VALIDATION_LINE="$restricted_line"
                    fi
                fi
            done

            local function_valid=true

            # Validate main-specific restrictions at the earliest offending annotation
            if ! _argivo::validate_main_function_annotations "$function_name" requires exclusions "$hidden" "$alias" "$option"; then
                function_valid=false
                _argivo::validation_can_continue || return 1
            fi

            # Attribute visibility conflicts to the alias declaration
            _ARGIVO_VALIDATION_LINE="${annotation_lines[alias]:-$function_declaration_line}"

			# Validate visibility annotations only if the function is still valid
            if $function_valid && ! _argivo::validate_visibility_annotations "$function_name" "$hidden" "$alias"; then
                function_valid=false
                _argivo::validation_can_continue || return 1
            fi

            # Resolve the earliest annotation that restricts command options
            local restriction_line="${annotation_lines[hidden]:-${annotation_lines[req]:-}}"

            # Compare declaration order only when @hidden is present and there is a declared requirement
            if [[ -n "${annotation_lines[hidden]:-}" && -n "${annotation_lines[req]:-}" ]]; then
				# A requirement declared before @hidden owns the failure
				# shellcheck disable=SC2004
				if ((${annotation_lines[req]} < ${annotation_lines[hidden]})); then
					restriction_line="${annotation_lines[req]}"
				fi
            fi

            # Attribute option relationship failures to the @option declaration
            _ARGIVO_VALIDATION_LINE="${annotation_lines[option]:-$function_declaration_line}"

            # Pass both relationship and restriction locations to option validation
            if $function_valid && ! _argivo::validate_option_annotations \
                    "$function_name" "$option" "$hidden" "$alias" requires \
                    "${annotation_lines[option]:-$function_declaration_line}" \
                    "${restriction_line:-$function_declaration_line}"; then
                function_valid=false
                _argivo::validation_can_continue || return 1
            fi

            # Function name failures belong to the function declaration itself
            _ARGIVO_VALIDATION_LINE="$function_declaration_line"

            # Ensure the function name is not reserved
			if $function_valid && ! _argivo::validate_name_not_reserved "$function_name" help; then
				function_valid=false
				_argivo::validation_can_continue || return 1
			fi

			# Ensure the function name is unique before registering it
			if $function_valid && ! _argivo::register_unique_value functions "$function_name"; then
				_argivo::validation_can_continue || return 1
			fi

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
            annotation_lines=()

            continue
        fi

        # Check for annotations and directives in the script
        if [[ "$line" =~ $_ARGIVO_REGEX_ANNOTATION ]]; then
            local annotation="${BASH_REMATCH[1]}"
            local value="${BASH_REMATCH[2]}"

            annotation_lines["$annotation"]="$line_number"

            # Annotations end the directive section and wait for a function
            if [[ "$annotation" != "argivo" ]]; then
                is_directive_section=false
                pending_annotations=true
                [[ -n "$pending_annotation_line" ]] || pending_annotation_line="$line_number"
            fi

            case $annotation in
                argivo)
                    # Check @argivo requirements
                    if ! _argivo::validate_declaration_section "$annotation" "$is_directive_section" true ||
                       ! _argivo::validate_required_value "$annotation" "$value" ||
                       ! _argivo::validate_directive_declaration "$value" directives; then
                        unset 'annotation_lines[$annotation]'
                        _argivo::validation_can_continue || return 1
                        continue
                    fi
                ;;

                desc)
                    # Check @desc requirements
                    if ! _argivo::validate_declaration_section "$annotation" "$is_function_section" false ||
                       ! _argivo::validate_required_value "$annotation" "$value" ||
                       ! _argivo::register_unique_value annotations "$annotation"; then
                        unset 'annotation_lines[$annotation]'
                        _argivo::validation_can_continue || return 1
                        continue
                    fi
                ;;

                param)
                    local parameter="${value%%[[:space:]]*}"

                    # Check @param requirements
                    if ! _argivo::validate_declaration_section "$annotation" "$is_function_section" false ||
                       ! _argivo::validate_parameter_order "$seen_optparam" ||
                       ! _argivo::validate_required_value "$annotation" "$value" ||
                       ! _argivo::validate_parameter_syntax "$value" ||
                       ! _argivo::validate_parameter_type "$value" ||
                       ! _argivo::validate_parameter_default "$value" "$parameter" ||
                       ! _argivo::register_unique_value parameters "$parameter"; then
                        unset 'annotation_lines[$annotation]'
                        _argivo::validation_can_continue || return 1
                        continue
                    fi
                ;;

                optparam)
                    local optparam="${value%%[[:space:]]*}"

                    # Check @optparam requirements
                    if ! _argivo::validate_declaration_section "$annotation" "$is_function_section" false ||
                       ! _argivo::validate_required_value "$annotation" "$value" ||
                       ! _argivo::validate_optparam_syntax "$value" ||
                       ! _argivo::validate_name_not_reserved "$optparam" help ||
                       ! _argivo::validate_optparam_metadata "$value" "$optparam" ||
                       ! _argivo::register_unique_value optparams "$optparam"; then
                        unset 'annotation_lines[$annotation]'
                        _argivo::validation_can_continue || return 1
                        continue
                    fi

                    seen_optparam=true
                ;;

                alias)
                    # Check @alias requirements
                    if ! _argivo::validate_declaration_section "$annotation" "$is_function_section" false ||
                       ! _argivo::validate_required_value "$annotation" "$value" ||
                       ! _argivo::validate_value_syntax "$annotation" "$value" "$_ARGIVO_REGEX_IDENTIFIER" ||
                       ! _argivo::validate_name_not_reserved "$value" h ||
                       ! _argivo::validate_value_not_registered _ARGIVO_FUNCTIONS "$value" ||
                       ! _argivo::register_unique_value annotations "$annotation" ||
                       ! _argivo::register_unique_value aliases "$value"; then
                        alias=""
                        unset 'annotation_lines[$annotation]'
                        _argivo::validation_can_continue || return 1
                        continue
                    fi

                    alias="$value"
                ;;

                hidden)
                    # Check @hidden requirements
                    if ! _argivo::validate_declaration_section "$annotation" "$is_function_section" false ||
                       ! _argivo::validate_forbidden_value "$annotation" "$value" ||
                       ! _argivo::register_unique_value annotations "$annotation"; then
                        hidden=false
                        unset 'annotation_lines[$annotation]'
                        _argivo::validation_can_continue || return 1
                        continue
                    fi

                    hidden=true
                ;;

                option)
                    # Check @option requirements
                    if ! _argivo::validate_declaration_section "$annotation" "$is_function_section" false ||
                       ! _argivo::validate_required_value "$annotation" "$value" ||
                       ! _argivo::validate_value_syntax "$annotation" "$value" "$_ARGIVO_REGEX_IDENTIFIER" ||
                       ! _argivo::register_unique_value annotations "$annotation"; then
                        option=""
                        unset 'annotation_lines[$annotation]'
                        _argivo::validation_can_continue || return 1
                        continue
                    fi

                    option="$value"
                ;;

                example)
                    # Check @example requirements
                    if ! _argivo::validate_declaration_section "$annotation" "$is_function_section" false ||
                       ! _argivo::validate_required_value "$annotation" "$value"; then
                        unset 'annotation_lines[$annotation]'
                        _argivo::validation_can_continue || return 1
                        continue
                    fi
                ;;

                excl)
                    # Check @excl requirements
                    if ! _argivo::validate_declaration_section "$annotation" "$is_function_section" false ||
                       ! _argivo::validate_required_value "$annotation" "$value" ||
                       ! _argivo::validate_value_syntax "$annotation" "$value" "$_ARGIVO_REGEX_IDENTIFIER_LIST" ||
                       ! _argivo::register_unique_value annotations "$annotation" ||
                       ! _argivo::register_exclusion_groups "$value" exclusions; then
                        unset 'annotation_lines[$annotation]'
                        _argivo::validation_can_continue || return 1
                        continue
                    fi
                ;;

                req)
                    # Check @req requirements
                    if ! _argivo::validate_declaration_section "$annotation" "$is_function_section" false ||
                       ! _argivo::validate_required_value "$annotation" "$value" ||
                       ! _argivo::validate_value_syntax "$annotation" "$value" "$_ARGIVO_REGEX_IDENTIFIER_LIST" ||
                       ! _argivo::register_unique_value annotations "$annotation" ||
                       ! _argivo::register_command_requirements "$value" requires; then
                        unset 'annotation_lines[$annotation]'
                        _argivo::validation_can_continue || return 1
                        continue
                    fi
                ;;

                # The annotation or directive is not supported
                *)
                    _argivo::validation_error "unsupported annotation or directive: $annotation"
                    unset 'annotation_lines[$annotation]'
                    _argivo::validation_can_continue || return 1
                ;;
            esac
        fi
    done < "$script"

    # There must not be any annotations without an associated function
    if $pending_annotations; then
        _argivo::validation_error "annotations are not associated with a function" "$pending_annotation_line"
        _argivo::validation_can_continue || return 1
    fi

    # A function declaration cannot be left without an opening brace
    if $waiting_for_open_brace; then
        _argivo::validation_error "expected opening brace after function declaration" "$function_declaration_line"
        return 1
    fi

    ((_ARGIVO_VALIDATION_ERRORS == initial_errors))
}

# Check that an annotation is allowed in the current section
function _argivo::validate_declaration_section() {
    local name="$1"
    local current_state="$2"
    local expected_state="$3"

    # The passed annotation can only be defined in
    # certain parts of the Argivo script
    if [[ "$current_state" != "$expected_state" ]]; then
        _argivo::validation_error "@$name is not allowed in this section"
        return 1
    fi

    return 0
}

# Require ordinary parameters before declarative option parameters
function _argivo::validate_parameter_order() {
    local optparam_declared="$1"

    # Parameters need to always be declared before option parameters
    if [[ "$optparam_declared" == "true" ]]; then
        _argivo::validation_error "@param cannot be declared after @optparam"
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
        _argivo::validation_error "@$name annotation requires a value"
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
        _argivo::validation_error "@$name annotation should not have a value"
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
        _argivo::validation_error "invalid @$name syntax"
        return 1
    fi

    return 0
}

# Validate parameter metadata independently of its declaration order
function _argivo::validate_parameter_syntax() {
    local value="$1"

    # Validate the parameter name and general annotation shape
    if ! [[ "$value" =~ $_ARGIVO_REGEX_TYPED_ANNOTATION_SYNTAX ]]; then
        _argivo::validation_error "invalid @param syntax"
        return 1
    fi

    local -a parts=()

    # Split the annotation into its name, metadata, and description tokens
    if ! _argivo::scan_typed_annotation "$value" parts; then
        _argivo::validation_error "invalid @param syntax"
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
                    _argivo::validation_error "invalid @param syntax"
                    return 1
                fi

                metadata_name="type"
            ;;

            default=*)
                local decoded_default

                # Check default syntax
                if ! _argivo::decode_default_token "$token" decoded_default; then
                    _argivo::validation_error "invalid @param syntax"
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
                _argivo::validation_error "invalid @param syntax"
                return 1
            ;;

            # The first non-metadata token marks the start of the description
            *)
                break
            ;;
        esac

        # Reject a property that has already appeared in this annotation
        if [[ -n "${seen[$metadata_name]:-}" ]]; then
            _argivo::validation_error "duplicate @param metadata: $metadata_name"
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
        _argivo::validation_error "invalid @optparam syntax"
        return 1
    fi

    local -a parts=()

    # Split the annotation into its name, metadata, and description tokens
    if ! _argivo::scan_typed_annotation "$value" parts; then
        _argivo::validation_error "invalid @optparam syntax"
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
                _argivo::validation_error "@optparam metadata cannot follow its description"
                return 1
            fi

            continue
        fi

        # Validate the restricted metadata prefix before the description
        case "$token" in
            type=*)
                if $exclusion_seen; then
                    _argivo::validation_error "@optparam excl metadata must immediately precede its description"
                    return 1
                fi

                # Check type syntax
                if ! [[ "$token" =~ $_ARGIVO_REGEX_TYPE_TOKEN ]]; then
                    _argivo::validation_error "invalid @optparam syntax"
                    return 1
                fi

                metadata_name="type"
            ;;

            default=*)
                if $exclusion_seen; then
                    _argivo::validation_error "@optparam excl metadata must immediately precede its description"
                    return 1
                fi

				local decoded_default

                # Check default syntax
                if ! _argivo::decode_default_token "$token" decoded_default; then
                    _argivo::validation_error "invalid @optparam syntax"
                    return 1
                fi

                metadata_name="default"
            ;;

            excl=*)
                # Check exclusion-group syntax
                if ! [[ "$token" =~ $_ARGIVO_REGEX_EXCL_TOKEN ]]; then
                    _argivo::validation_error "invalid @optparam syntax"
                    return 1
                fi

                metadata_name="excl"
                exclusion_seen=true
            ;;

            optional)
                # Optional is reserved for command parameters, as @optparam
                # needs to allways be declared with default
                _argivo::validation_error "unsupported @optparam property: optional"
                return 1
            ;;

            # Token is not supported in Argivo
            *=*)
                _argivo::validation_error "unsupported @optparam property: ${token%%=*}"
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
            _argivo::validation_error "duplicate @optparam metadata: $metadata_name"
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
        _argivo::validation_error "invalid @optparam name: $optparam"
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
            _argivo::validation_error "boolean @optparam '$optparam' cannot declare a default"
            return 1
        fi

        return 0
    fi

    # Non-boolean types use the established public validator registry
    if [[ -n "$type" ]] && ! declare -F "argivo::is_$type" >/dev/null; then
        _argivo::validation_error "unknown parameter type: $type"
        return 1
    fi

    # Every non-boolean declarative option needs an initial value
    if ! $default_declared; then
        _argivo::validation_error "non-boolean @optparam '$optparam' requires a default"
        return 1
    fi

    # Typed defaults must satisfy the same validator as supplied values
    if [[ -n "$type" ]] && ! "argivo::is_$type" "$default"; then
        _argivo::validation_error "invalid default value '$default' for @optparam '$optparam'"
        return 1
    fi

    return 0
}

# Reject CLI names that would make command or option resolution ambiguous
function _argivo::validate_optparam_cli_names() {
    local command optparam cli_name candidate alias target
    local initial_errors="$_ARGIVO_VALIDATION_ERRORS"

    # Inspect every declarative option in its parent command namespace
    for command in "${!_ARGIVO_OPTPARAMS[@]}"; do
        for optparam in ${_ARGIVO_OPTPARAMS[$command]}; do
            cli_name="$(_argivo::get_option_cli_name "$optparam")"

            # Command names occupy the same bare token namespace
            for candidate in "${!_ARGIVO_COMMANDS[@]}"; do
                if [[ "$cli_name" == "$candidate" ]]; then
                    _argivo::validation_error \
                        "declarative option '$cli_name' conflicts with command '$candidate'" \
                        "${_ARGIVO_SOURCE_LINES["optparam:$command:$optparam"]:-}"
                    _argivo::validation_can_continue || return 1
                fi
            done

            # Sibling executable handlers share the long-option namespace
            for candidate in "${!_ARGIVO_OPTIONS[@]}"; do
                [[ "${_ARGIVO_OPTIONS[$candidate]}" == "$command" ]] || continue

                if [[ "$cli_name" == "$(_argivo::get_option_cli_name "$candidate")" ]]; then
                    _argivo::validation_error \
                        "duplicate option name for command '$command': $cli_name" \
                        "${_ARGIVO_SOURCE_LINES["optparam:$command:$optparam"]:-}"

                    _argivo::validation_can_continue || return 1
                fi
            done

            # Command aliases and sibling handler aliases must remain unambiguous
            for alias in "${!_ARGIVO_ALIASES[@]}"; do
                target="${_ARGIVO_ALIASES[$alias]}"

                # Check for conflicts with command aliases and sibling option aliases
                if [[ "$cli_name" == "$alias" ]]; then
                    if [[ -n "${_ARGIVO_COMMANDS[$target]:-}" ]] || [[ "${_ARGIVO_OPTIONS[$target]:-}" == "$command" ]]; then
                        _argivo::validation_error \
                            "declarative option '$cli_name' conflicts with alias '$alias'" \
                            "${_ARGIVO_SOURCE_LINES["optparam:$command:$optparam"]:-}"

                        _argivo::validation_can_continue || return 1
                    fi
                fi
            done
        done
    done

    ((_ARGIVO_VALIDATION_ERRORS == initial_errors))
}

# Validate one complete Argivo directive declaration
function _argivo::validate_directive_declaration() {
    local value="$1"
    local registry_name="$2"
    local -a parts=()
    local part
    local directive
    local directive_value
    local mode=""

    read -r -a parts <<< "$value"

    # Every directive attribute is a whitespace-delimited key=value token
    for part in "${parts[@]}"; do
        if [[ ! "$part" =~ $_ARGIVO_REGEX_DIRECTIVE_VALUE ]]; then
            _argivo::validation_error "invalid @argivo syntax"
            return 1
        fi
    done

    directive="${parts[0]%%=*}"
    directive_value="${parts[0]#*=}"

    case "$directive" in
        check)
            # Check accepts only the optional mode attribute
            if ((${#parts[@]} > 2)) ||
               [[ -n "${parts[1]:-}" && "${parts[1]%%=*}" != "mode" ]]; then
                _argivo::validation_error "invalid @argivo check syntax"
                return 1
            fi

            _argivo::validate_value_syntax "argivo check" "$directive_value" "$_ARGIVO_REGEX_BOOLEAN" || return 1

			# Validate that the mode is supported
            if [[ -n "${parts[1]:-}" ]]; then
                mode="${parts[1]#*=}"

                # Disabled checking deliberately ignores its configured mode
                if [[ "$directive_value" == "true" && "$mode" != "first" && "$mode" != "all" ]]; then
                    _argivo::validation_error "unsupported checking mode: $mode"
                    return 1
                fi
            fi

            _argivo::register_unique_value "$registry_name" "$directive" || return 1
        ;;

        version)
			# Version accepts only the version attribute
            if ((${#parts[@]} != 1)); then
                _argivo::validation_error "invalid @argivo version syntax"
                return 1
            fi

            _argivo::validate_value_syntax "argivo version" "$directive_value" "$_ARGIVO_REGEX_VERSION" || return 1
            _argivo::validate_version_compatibility "$directive_value" || return 1
            _argivo::register_unique_value "$registry_name" "$directive" || return 1
        ;;

        # Directive is not currently supported in Argivo
        *)
            _argivo::validation_error "unsupported @argivo directive: $directive"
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
        _argivo::validation_error "this script requires Argivo $required_major.x.x (current: $_ARGIVO_VERSION)"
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
            _argivo::validation_error "main function cannot use @alias, @req, @excl, @hidden or @option"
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
    local option_line="$6"
    local restriction_line="$7"

    # Regular commands do not declare a parent command
    [[ -n "$parent" ]] || return 0

    # Option handlers must be public functions
    if [[ "$function_name" == _* || "$function_name" == argivo::* ]]; then
        _argivo::validation_error "private function '$function_name' cannot be a command option" "$option_line"
        return 1
    fi

    # Options cannot be hidden or depend on other commands
    if [[ "$hidden" == "true" || -n "${required[*]}" ]]; then
        _argivo::validation_error "option '$function_name' cannot use @hidden or @req" "$restriction_line"
        return 1
    fi

    # The parent must be a public command that can be invoked directly
    if [[ -z "${_ARGIVO_COMMANDS[$parent]:-}" ]] || ! _argivo::is_public_command "$parent"; then
        _argivo::validation_error "invalid parent command '$parent' for option '$function_name'" "$option_line"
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
        _argivo::validation_error "hidden command '$command' cannot define an alias"
        return 1
    fi

    # Private commands cannot expose a public alias
    if [[ "$command" == _* || "$command" == argivo::* ]]; then
        _argivo::validation_error "private command '$command' cannot define an alias"
        return 1
    fi

    return 0
}

# Reject automatic internal requirements whose arguments cannot be inferred
function _argivo::validate_internal_command_requirements() {
    local initial_errors="$_ARGIVO_VALIDATION_ERRORS"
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

                _argivo::validation_error \
                    "$visibility command '$required' required by '$command' has mandatory parameters: $missing_params_text" \
                    "${_ARGIVO_SOURCE_LINES["requirement:$command:$required"]:-}"
                _argivo::validation_can_continue || return 1
            fi
        done
    done

    ((_ARGIVO_VALIDATION_ERRORS == initial_errors))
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
            _argivo::validation_error "reserved name: $name"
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
            _argivo::validation_error "unknown parameter type: $type"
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

            # The default value must be valid for the parameter's declared type
            if ! "$validator" "$default"; then
                _argivo::validation_error "invalid default value '$default' for parameter '$parameter'"
                return 1
            fi
        else
            _argivo::validation_error "default value '$default' declared without a parameter type for '$parameter'"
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
        _argivo::validation_error "value '$value' is already registered"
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
        _argivo::validation_error "value '$value' is not registered"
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
    local cycle_line=""
    local requirement_line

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
        # Anchor the graph failure to the earliest unresolved requirement so
        # associative-array iteration cannot affect the reported location
        for command in "${!_ARGIVO_REQUIRES[@]}"; do
            ((${dependency_count[$command]:-0} > 0)) || continue

            for required in ${_ARGIVO_REQUIRES[$command]}; do
                ((${dependency_count[$required]:-0} > 0)) || continue
                requirement_line="${_ARGIVO_SOURCE_LINES["requirement:$command:$required"]:-}"
                [[ -n "$requirement_line" ]] || continue

                if [[ -z "$cycle_line" ]] || ((requirement_line < cycle_line)); then
                    cycle_line="$requirement_line"
                fi
            done
        done

        _argivo::validation_error "circular command dependency detected" "$cycle_line"
        return 1
    fi

    return 0
}
