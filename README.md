# Argivo

Declarative command-line framework for Bash scripts.

Argivo turns Bash functions into documented command-line commands through a simple annotation-based syntax.

## Features

* Function-based commands
* Command-specific options
* Declarative command metadata
* Built-in standard library
* Self-documenting scripts

## Example

```bash
#!/usr/bin/env argivo

greeting_suffix="!"

# @desc Greet current user.
function main() {
    hello "$USER"
}

# @desc Print a greeting message for a user.
# @param name Name of the user to greet.
# @alias hi
function hello() {
    if (($# == 0)); then
        echo "Hello, world${greeting_suffix}"
    else
        echo "Hello, $1${greeting_suffix}"
    fi
}

# @option hello
# @alias e
# @desc Use an enthusiastic greeting.
function enthusiastic() {
    greeting_suffix="!!!"
}
```

Once the script is executable, it can be used directly as a command:

```bash
./hello.avo
./hello.avo hello David
./hello.avo hi David --enthusiastic
./hello.avo hello David -e
./hello.avo --help
```

No additional argument parsing, or help generation is required.

## Requirements

Argivo requires Bash 4.4 or later.

## Installation

```bash
git clone https://github.com/losedavidpb/argivo-cmd
cd argivo-cmd

./install.bash
rm -rf argivo-cmd
```
