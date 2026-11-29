# zsh-help-complete

Tab completion of options for **every** command that has no completion
definition of its own. Pressing Tab on a word starting with `-` reads the
command's help output and suggests its options; if there are no
suggestions, zsh falls back to its normal behavior (file/directory completion).

```
$ claude --sys<Tab>
--system-prompt   --system-prompt-snapshot
$ ./script.py --verb<Tab>
$ ./script.py --verbose
```

Works for commands in `PATH`, for executables given by path (`./script.py`)
and through aliases.

## Why?

zsh's built-in `_gnu_generic` does the same job, but:

- When `--help` output contains bracketed lines such as
  `--system-prompt[-file],`, it fails completely with
  `_arguments:comparguments:327: invalid option definition`, or such a line
  silently swallows the real option of the same name (`--system-prompt`).
  This plugin removes those lines from the help text before it is parsed,
  while keeping GNU style optional values like `--color[=WHEN]`.
- A command that doesn't understand `--help` and hangs will freeze the shell.
  Here `--help` runs with a timeout and with stdin closed (needs GNU
  `timeout`; on macOS run `brew install coreutils` to get `gtimeout`).
- Several help flags are tried (`--help`, `-h`, `-hh`, `-help`) and the output
  listing the most options is used, so tools whose `--help` shows only basic
  options and `-hh` the full list are covered without per-command setup.
- Commands that might ignore `--help` and actually do something (`rm`, `dd`,
  `shutdown`...) are never run (denylist).

Commands with their own `_foo` completion (git, docker, ...) are untouched;
only zsh's `-default-` context is changed.

## Installation

```sh
./install.sh            # with oh-my-zsh: symlinks into custom/plugins
```

Then add `zsh-help-complete` to `plugins=( ... )` in `.zshrc` and run
`exec zsh`. Without oh-my-zsh, `install.sh` appends a `source` line to the end
of `.zshrc` (it must come after `compinit`).

Plugin managers (load it after `compinit`):

```zsh
zinit light tanaydin/zsh-help-complete       # zinit
antidote bundle tanaydin/zsh-help-complete   # antidote (or add to .zsh_plugins.txt)
```

Manually:

```sh
git clone https://github.com/tanaydin/zsh-help-complete ~/.zsh/zsh-help-complete
echo "source ~/.zsh/zsh-help-complete/zsh-help-complete.plugin.zsh" >> ~/.zshrc
```

## Settings

The context is `:zhc:cmd:<command name>`: `:zhc:*` applies to every command,
`:zhc:cmd:mytool` to one.

```zsh
zstyle ':zhc:*' timeout 5                       # seconds allowed per help call
zstyle ':zhc:*' help-options --help -h -hh -help  # help flags to try (default)
zstyle ':zhc:cmd:mytool' help-options -hh       # only try -hh for mytool
zstyle ':zhc:*' denylist rm dd mkfs shutdown    # replaces the default list
zstyle ':zhc:*' ignore '--foo*'                 # option patterns to drop (default none)
zstyle ':zhc:*' allow-paths no                  # never run executables given by path
zstyle ':zhc:*' enabled no                      # disable
```

Each flag is tried in turn and the output with the most option lines wins.
If one times out, the remaining flags are skipped. This happens once per
command per shell session.

The completion cache lasts for the shell session; run `exec zsh` to pick up
the options of a newer version of a tool.

## Security

Completing options means **running the command** with `--help` (and `-h`,
`-hh`, `-help`). For commands in `PATH` that is usually harmless, but pressing
Tab on `./script --` in a directory you don't trust (a fresh clone, a
downloads folder) executes that script. If that worries you, set
`zstyle ':zhc:*' allow-paths no` so only commands found in `PATH` are run, and
extend the `denylist` for tools that ignore `--help`.

## Tests

```sh
zsh -f tests/run.zsh
```

Drives a real interactive zsh via `zpty`. Using fake commands, it checks
malformed help lines (including one sharing a name with a real option),
`--color[=WHEN]`, executables given by path, picking the richest help flag, the `help-options` and `allow-paths` styles, a hanging `--help`, the denylist,
and the fallback to file completion.

## License

[MIT](LICENSE)
