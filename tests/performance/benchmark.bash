#!/usr/bin/env bash
#
# benchmark.bash - performance benchmark runner for argivo

set -Eeuo pipefail

# Framework paths
# -----------------------

# Absolute path to the performance-test directory
# shellcheck disable=SC2155
readonly ARGIVO_PERFORMANCE_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"

# Absolute path to the benchmark-script directory
readonly ARGIVO_BENCHMARK_SCRIPTS_ROOT="$ARGIVO_PERFORMANCE_ROOT/scripts"
readonly ARGIVO_BENCHMARK_VALID_ROOT="$ARGIVO_BENCHMARK_SCRIPTS_ROOT/valid"
readonly ARGIVO_BENCHMARK_INVALID_ROOT="$ARGIVO_BENCHMARK_SCRIPTS_ROOT/invalid"

# Report paths
# -----------------------

# Resolve the shared report directory configured by the maintainer
if [[ -z "${ARGIVO_REPORTS_ROOT:-}" ]]; then
    echo "error: ARGIVO_REPORTS_ROOT is not defined" >&2
    exit 1
fi

readonly ARGIVO_REPORTS_ROOT

# Absolute path to the consolidated performance report
readonly ARGIVO_PERFORMANCE_REPORT="${ARGIVO_REPORTS_ROOT%/}/performance.md"

# Benchmark configuration
# -----------------------

# Hyperfine settings
readonly ARGIVO_BENCHMARK_WARMUP="${ARGIVO_BENCHMARK_WARMUP:-10}"
readonly ARGIVO_BENCHMARK_RUNS="${ARGIVO_BENCHMARK_RUNS:-100}"

# Resolve the installed Argivo executable unless the maintainer selects one
if [[ -n "${ARGIVO_BENCHMARK_BIN:-}" ]]; then
    ARGIVO_BIN="$ARGIVO_BENCHMARK_BIN"
elif ! ARGIVO_BIN="$(command -v argivo)"; then
    echo "error: argivo not found" >&2
    exit 1
fi

readonly ARGIVO_BIN

# Check that Argivo is executable
if [[ ! -x "$ARGIVO_BIN" ]]; then
    echo "error: argivo is not executable: $ARGIVO_BIN" >&2
    exit 1
fi

# Check that benchmark scripts exist
if [[ ! -d "$ARGIVO_BENCHMARK_VALID_ROOT" || ! -d "$ARGIVO_BENCHMARK_INVALID_ROOT" ]]; then
    echo "error: valid or invalid benchmark directory not found" >&2
    exit 1
fi

# Check that Hyperfine is installed
if ! command -v hyperfine >/dev/null 2>&1; then
    echo "error: hyperfine is not installed" >&2
    exit 1
fi

# Benchmark helpers
# -----------------------

# Build a shell-escaped command for Hyperfine without executing it
function _argivo_test::command() {
    printf '%q ' "$ARGIVO_BIN" "$@"
}

# Build a shell-escaped benchmark-script invocation
function _argivo_test::script_command() {
    local script="$1"
    shift

    _argivo_test::command "$ARGIVO_BENCHMARK_VALID_ROOT/$script" "$@"
}

# Run one Hyperfine comparison and append its native Markdown export
function _argivo_test::benchmark() {
    local title="$1"
    local allow_failure="$2"
    local section_report
    local benchmark_status=0
    local -a options=(
        --shell=bash
        --warmup "$ARGIVO_BENCHMARK_WARMUP"
        --runs "$ARGIVO_BENCHMARK_RUNS"
    )
    local -a commands=()

    shift 2

    # Validate the description and command pairs supplied by the benchmark plan
    if (($# == 0 || $# % 2 != 0)); then
        echo "error: benchmark commands must be name/command pairs" >&2
        return 2
    fi

    # Expected failure scenarios must still produce timing results
    if [[ "$allow_failure" == true ]]; then
        options+=(--ignore-failure)
    fi

    # Descriptions organise this runner; Hyperfine receives the commands only
    while (($# > 0)); do
        commands+=("$2")
        shift 2
    done

    # Export each independent comparison through Hyperfine's native formatter
    section_report="$(mktemp "${ARGIVO_REPORTS_ROOT%/}/.section.XXXXXX.md")"
    options+=(--export-markdown "$section_report")

    # Keep Hyperfine attached to the terminal so its default styling is preserved
    printf '== %s ==\n\n' "$title"
    hyperfine "${options[@]}" "${commands[@]}" || benchmark_status=$?
    echo

    # Consolidate the exported section without recalculating its statistics
    if [[ -s "$section_report" ]]; then
        {
            printf '## %s\n\n' "$title"
            cat -- "$section_report"
            echo
        } >> "$_ARGIVO_PERFORMANCE_REPORT_TMP"
    else
        echo "error: Hyperfine did not generate the Markdown report" >&2
        benchmark_status=1
    fi

    rm -f -- "$section_report"
    return "$benchmark_status"
}

# Benchmark both checker diagnostic modes against the appropriate input class
function _argivo_test::benchmark_validation() {
    local title="$1"
    local script="$2"
    local allow_failure="$3"
    local script_root="$ARGIVO_BENCHMARK_VALID_ROOT"

    # Validation failures use deliberately invalid scripts
    if [[ "$allow_failure" == true ]]; then
        script_root="$ARGIVO_BENCHMARK_INVALID_ROOT"
    fi

    _argivo_test::benchmark "$title" "$allow_failure" \
        "check=first" "$(_argivo_test::command --check=first "$script_root/$script")" \
        "check=all" "$(_argivo_test::command --check=all "$script_root/$script")"
}

# Benchmark plan
# -----------------------

# Generate the complete benchmark report
function _argivo_test::run() {
    local argivo_version

    # Identify the installed Argivo build in both console and report output
    argivo_version="$($ARGIVO_BIN --version | cut -d ' ' -f 2)"
    printf 'Check Argivo (%s)\n\n' "$argivo_version"
    printf '# Check Argivo (%s)\n\n' "$argivo_version" \
        > "$_ARGIVO_PERFORMANCE_REPORT_TMP"

    # Built-in public CLI paths and interpreter startup
    _argivo_test::benchmark "Startup" false \
        "no arguments" "$(_argivo_test::command)" \
        "version" "$(_argivo_test::command --version)" \
        "about" "$(_argivo_test::command --about)" \
        "help" "$(_argivo_test::command --help)"

    # Valid scripts span focused features and increasing parser workloads
    _argivo_test::benchmark_validation "Validation: minimal script" "minimal.avo" false
    _argivo_test::benchmark_validation "Validation: commands and aliases" "commands.avo" false
    _argivo_test::benchmark_validation "Validation: parameters and defaults" "parameters.avo" false
    _argivo_test::benchmark_validation "Validation: options" "options.avo" false
    _argivo_test::benchmark_validation "Validation: dependencies" "dependencies.avo" false
    _argivo_test::benchmark_validation "Validation: exclusions" "exclusions.avo" false
    _argivo_test::benchmark_validation "Validation: combined features" "complex.avo" false
    _argivo_test::benchmark_validation "Validation: large command set" "large.avo" false

    # Invalid scripts exercise early termination and accumulated diagnostics
    _argivo_test::benchmark_validation \
        "Validation failure: early structural error" "early.avo" true

    _argivo_test::benchmark_validation \
        "Validation failure: multiple independent errors" "multiple.avo" true

    # Each script has multiple successful execution paths
    _argivo_test::benchmark "Execution: minimal script" false \
        "main" "$(_argivo_test::script_command minimal.avo)" \
        "script help" "$(_argivo_test::script_command minimal.avo --help)"

    _argivo_test::benchmark "Execution: commands, aliases and chaining" false \
        "main" "$(_argivo_test::script_command commands.avo)" \
        "single command" "$(_argivo_test::script_command commands.avo start)" \
        "alias" "$(_argivo_test::script_command commands.avo s)" \
        "command chain" "$(_argivo_test::script_command commands.avo start status stop)"

    _argivo_test::benchmark "Execution: parameters and defaults" false \
        "required parameter" "$(_argivo_test::script_command parameters.avo greet argivo)" \
        "default values" "$(_argivo_test::script_command parameters.avo send message)" \
        "explicit values" "$(_argivo_test::script_command parameters.avo send message archive 3)" \
        "chained parameter commands" "$(_argivo_test::script_command parameters.avo greet argivo send message)"

    _argivo_test::benchmark "Execution: options" false \
        "flag handler" "$(_argivo_test::script_command options.avo start --verbose)" \
        "option parameter" "$(_argivo_test::script_command options.avo start --output archive)" \
        "declarative defaults" "$(_argivo_test::script_command options.avo publish stable)" \
        "mixed options" "$(_argivo_test::script_command options.avo publish stable --force --retries 5)"

    _argivo_test::benchmark "Execution: dependencies" false \
        "direct command" "$(_argivo_test::script_command dependencies.avo prepare)" \
        "dependency chain" "$(_argivo_test::script_command dependencies.avo deploy)" \
        "alias with dependencies" "$(_argivo_test::script_command dependencies.avo d)" \
        "explicit dependency chain" "$(_argivo_test::script_command dependencies.avo prepare configure deploy)"

    _argivo_test::benchmark "Execution: exclusions" false \
        "single group member" "$(_argivo_test::script_command exclusions.avo red)" \
        "independent commands" "$(_argivo_test::script_command exclusions.avo red neutral neutral)" \
        "separate exclusion groups" "$(_argivo_test::script_command exclusions.avo red cold)"

    _argivo_test::benchmark "Execution failure: exclusion conflict" true \
        "same exclusion group" "$(_argivo_test::script_command exclusions.avo red blue)" \
        "repeated excluded command" "$(_argivo_test::script_command exclusions.avo red red)"

    _argivo_test::benchmark "Execution: combined features" false \
        "main defaults" "$(_argivo_test::script_command complex.avo)" \
        "aliased dependency chain" "$(_argivo_test::script_command complex.avo r production)" \
        "options and defaults" "$(_argivo_test::script_command complex.avo release production --tag stable --force)" \
        "chained releases" "$(_argivo_test::script_command complex.avo release staging release production --tag latest)"

    _argivo_test::benchmark "Execution: large command set" false \
        "main" "$(_argivo_test::script_command large.avo)" \
        "first command" "$(_argivo_test::script_command large.avo command_001)" \
        "last command" "$(_argivo_test::script_command large.avo command_100)" \
        "distant command chain" "$(_argivo_test::script_command large.avo command_001 command_050 command_100)"
}

# Report generation
# -----------------------

# Prepare an isolated report before replacing the previous completed result
mkdir -p -- "$ARGIVO_REPORTS_ROOT"
_ARGIVO_PERFORMANCE_REPORT_TMP="$(mktemp "${ARGIVO_REPORTS_ROOT%/}/.performance.XXXXXX.md")"
trap 'rm -f -- "$_ARGIVO_PERFORMANCE_REPORT_TMP"' EXIT

# Preserve the benchmark status while publishing any report Hyperfine produced
benchmark_status=0
_argivo_test::run || benchmark_status=$?
mv -- "$_ARGIVO_PERFORMANCE_REPORT_TMP" "$ARGIVO_PERFORMANCE_REPORT"

# Propagate benchmark failures to the caller
exit "$benchmark_status"
