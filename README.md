# Argivo

Declarative command-line framework for Bash scripts.

Argivo turns Bash functions into documented command-line commands through a simple annotation-based syntax.

## Features

- Declarative commands and options
- Typed parameters and validation
- Automatic help generation
- Command dependencies and exclusions
- Built-in standard library

## Quick start

```bash
#!/usr/bin/env argivo

# @desc Print a greeting
# @param name type=text default="world" Person to greet
# @optparam excited type=boolean Add extra enthusiasm
# @alias hi
function hello() {
    local name="$1"
    local excited="$2"
    local suffix="!"

    $excited && suffix="!!!"
    printf 'Hello, %s%s\n' "$name" "$suffix"
}

# @desc Print the default greeting
function main() {
    hello world false
}
```

Once the script is executable, it can be used directly as a command:

```bash
./hello.avo
./hello.avo hello David
./hello.avo hi David --excited
./hello.avo hello --help
./hello.avo --help
```

No additional argument parsing or help generation is required.

## Core concepts

An Argivo script uses the exact `#!/usr/bin/env argivo` shebang, defines a `main` function and places annotations immediately before the functions they describe.

Public functions become invokable commands. Parameters and command-specific options are declared through metadata and delivered to their functions in declaration order. Functions beginning with `_` or `argivo::` remain internal.

Commands may be chained in one invocation. Requirements, exclusions, aliases, visibility and typed values are resolved into a complete execution plan before any command or option handler runs. The same parsed metadata drives validation and generated help.

## Annotations

| Annotation | Purpose |
| --- | --- |
| `@desc TEXT` | Describe a command or executable option. |
| `@param NAME ...` | Declare a positional command parameter. |
| `@optparam NAME ...` | Declare a typed command option delivered as an argument. |
| `@option COMMAND` | Attach an executable option handler to a command. |
| `@alias NAME` | Add a command or option alias. |
| `@example TEXT` | Add an invocation example to generated help. |
| `@hidden` | Hide a command from normal help and direct invocation. |
| `@req COMMANDS` | Declare commands that must run first. |
| `@excl GROUPS` | Place commands or executable options in exclusion groups. |
| `@argivo KEY=VALUE` | Configure validation or version compatibility. |

## Requirements and installation

Argivo requires Bash 4.4 or later and a Unix-like environment. It has no additional runtime dependencies.

```bash
git clone https://github.com/losedavidpb/argivo-cmd
cd argivo-cmd

./install.bash
```

To uninstall Argivo:

```bash
./uninstall.bash
```

## Framework commands

```text
argivo --help
argivo --about
argivo --version
argivo --check <script>
```

`--check` validates an Argivo script without executing its commands.

## Examples

The [`examples`](examples/) directory contains complete scripts covering greetings, typed parameters, options, exclusions, dependencies, logging and other common patterns.

Validate an example without running it:

```bash
argivo --check examples/docker.avo
```
