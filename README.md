# zsh-help-complete

[![test](https://github.com/tanaydin/zsh-help-complete/actions/workflows/test.yml/badge.svg)](https://github.com/tanaydin/zsh-help-complete/actions/workflows/test.yml)

Tab completion of options for **every** command that has no completion
definition of its own. Pressing Tab on a word starting with `-` reads the
command's man page (or its fish completion file, or its tldr page) and
suggests its options;
if there are no suggestions, zsh falls back to its normal behavior
(file/directory completion).

> [!NOTE]
> **By default only man pages, fish completion files and tldr pages are
> read: no program is ever run.** Commands with neither (your own scripts, many newer
> CLIs) are completed only after you opt in with
>
> ```sh
> zstyle ':zhc:*' man yes
> ```
>
> Then a command without a man page is run to read its options
> (`tool --help`, `tool sub --help`). `--help` is a convention, not a
> guarantee: a program that doesn't handle it may do its normal job instead.
> The plugin **asks you before running any program for the first time**, and
> again if the program changed since you allowed it, and **runs it in a
> sandbox** (read-only, no network) by default. On Linux that needs
> [bubblewrap](https://github.com/containers/bubblewrap)
> (`apt install bubblewrap`, `dnf install bubblewrap`, `pacman -S bubblewrap`);
> macOS has `sandbox-exec` built in. Without a working sandbox nothing is run.
> Read [Safety](#safety) before turning that on.

![Demo: with the default settings (nothing run), Tab completes subcommands, options and values from a man page and from a fish completion file; zhc explain, zhc generate, and mv --backup](assets/demo.gif)

```
$ claude --sys<Tab>
--system-prompt   --system-prompt-snapshot
$ ./script.py --verb<Tab>
$ ./script.py --verbose
```

Works for commands in `PATH` and through aliases, and for subcommands:
`git commit --<Tab>` reads the `git-commit` man page. With `man yes`, also
for commands without a man page and for executables given by path
(`./script.py`): `tool sub --<Tab>` reads `tool sub --help`.

```
$ claude mcp add --tra<Tab>
$ claude mcp add --transport
```

Subcommand names and option values are completed too:

```
$ mytool <Tab>
build   -- Compile the project
deploy  -- Deploy it
$ mytool deploy --env <Tab>
production  staging
```

So are the environment variables a man page describes, typed before the
command (`RSYNC_<Tab> rsync ...`, see
[Environment variables](#environment-variables)). Options that exclude each
other aren't offered once one is on the line: after `-v`, not `--verbose`;
after `--color`, not `--no-color`. What is read is kept on disk, so the first
Tab in a new shell is fast too.

## Safety

With the default settings nothing is run: options come only from man pages.
This section is about `zstyle ':zhc:*' man yes`, which lets the plugin run
commands that have no man page.

### What can go wrong

- **Scripts that don't parse their arguments.** `./cleanup.sh --<Tab>` runs
  `cleanup.sh --help`. A script that never looks at its arguments ignores
  `--help` and **does its job**. Many small shell scripts are like that.
- **Scripts that dispatch subcommands by hand.** A `manage.sh` with
  `case "$1" in deploy) ...` that lists `deploy` in its usage text would run
  **`manage.sh deploy`** for `./manage.sh deploy --<Tab>`, if it ignores
  `--help`.
- **Short help flags.** `-h` isn't "help" everywhere (host, human-readable,
  halt), and `-help` may be read as `-h -e -l -p`.
- **Untrusted directories.** In a fresh clone or a downloads folder,
  `./x --<Tab>` runs code you haven't read.
- **Side effects of `--help` itself.** Some tools create config files, check
  for updates or make network requests before printing help.

### What the plugin does about it

- **It reads only man pages unless you opt in (default).** With the default
  `man only`, options, subcommands and values come from the man page
  (section 1 or 8) and no program is run. A subcommand's own man page is
  used too (`git commit` -> `git-commit`). With `man yes` the man page is
  still read first and only commands without one have their help run. A man
  page can describe a different version than the one installed;
  `zstyle ':zhc:*' man no` always uses the help output instead.
- **It asks first (default).** The first time a program would be run, the
  plugin asks below the command line:

  ```
  zsh-help-complete: run "mytool --help" (/usr/local/bin/mytool) to read its options?  [y]es  [o]nce  [n]ot now  ne[v]er
  ```

  `y` allows it from now on, `o` for this shell only, `v` never. `n` or any
  other key (including a second Tab pressed out of habit) runs nothing and
  doesn't ask again in this shell. The full path is shown so you can see
  which file would run. An answer covers the program and its subcommands.
- **It asks again when the program changed.** An answer is kept together with
  the file's mtime, size and inode. If the file changed since you allowed it
  (an update, or someone replaced it), you are asked again and the question
  says `CHANGED`.
- **It checks scripts before running them.** The first 256 KB of the file
  is read:
  - Shell scripts are run only if they show signs of handling `--help`
    (`--help`, `usage`, `getopts`) or just pass their arguments on
    (`exec ... "$@"`). Their subcommands are never run: `manage.sh deploy --`
    uses `manage.sh --help`.
  - Scripts given by path (`./x`) in other languages need an argument parser
    (`argparse`, `click`, `typer`, `docopt`, `commander`, `yargs`, ...) or
    signs of handling `--help`.
  - Compiled programs and installed (`PATH`) scripts in other languages are
    run as before.
- **Only `--help` by default.** `-h`, `-hh`, `-help` are tried only for
  commands you configure (see [Settings](#settings)).
- **A denylist.** `rm`, `dd`, `mkfs`, `shred`, `shutdown`, `reboot`, `kill`,
  `fdisk` and similar are never run. Entries may name a subcommand:
  `'mytool deploy'`.
- **stdin is closed and there's a timeout** (5 s), so a program can't wait for
  input or freeze the shell. A timeout doesn't undo anything a program
  already did, though.
- **A sandbox (default).** The help call runs read-only and without network:
  under [bubblewrap](https://github.com/containers/bubblewrap) (`bwrap`) on
  Linux, `sandbox-exec` on macOS. Whether it works is checked once per shell;
  if neither works (not installed, or user namespaces are disabled), nothing
  is run and the completion list says so. A program that needs to write a
  config file or reach the network before printing its help gets no
  completion; `zstyle ':zhc:cmd:mytool' sandbox no` runs that one outside the
  sandbox.
- **Help is run once per program version.** The output is cached; nothing is
  run on later Tabs until the program changes.

### Managing answers

```sh
zhc allow mytool ./build.sh   # allow without being asked
zhc deny  sometool            # never run it
zhc forget mytool             # ask again next time
zhc list                      # show the answers
zhc cache list                # what is cached (help output, man pages)
zhc cache prune               # remove entries of commands and man pages that are gone
zhc cache clear               # remove the cache
zhc install-completion mytool # install mytool's own zsh completion (see below)
zhc generate mytool           # write a zsh completion from what is read (see below)
zhc doctor                    # what the plugin can use here: zsh, man, sandbox, fish, ...
zhc stats                     # what is cached and how big, the answers, what this shell read
zhc warm [N]                  # read now the man pages of the N (50) commands used most
```

`zhc warm` takes the commands you use most from the shell histories (zsh,
bash and fish: `$HISTFILE` or `~/.zsh_history`, `~/.bash_history`,
`fish_history`), and for those without a completion of their own reads
their man page, fish file or tldr page now and keeps it in the cache with
what is parsed from it, so even their first Tab is fast. Nothing is run
and the histories are only read. `zstyle ':zhc:' history-files ...` sets
which files are read. With `zstyle ':zhc:' warm-on-start 20` it is done by
itself, in the background before the first prompt, at most once a day.

`zhc doctor` also points out other completion settings that hide or slow
down the plugin, and how to turn each off (it changes nothing itself): the
plugin loaded twice or from two copies, another completer for commands
without a completion (`-default-`), commands set to `_gnu_generic` with
`compdef` (it only reads `--help`; the plugin reads their man page or fish
file without running anything, and knows option values), an `options`
command style set over the plugin's (`--help` would run without asking and
unsandboxed), and a completer list without `_zhc_fallback`.

In a terminal it asks, for each one it can undo itself, whether to turn it
off (`[y/N]`). What you turn off is done at once and again in each new shell,
after `~/.zshrc` has run, so you don't need to edit it; the list is kept in
`~/.config/zsh-help-complete/fixes`. `zhc fixes` shows it, `zhc fixes clear`
undoes it. A second copy of the plugin can only be removed by hand.

`zhc <Tab>` completes these actions, and the command names after them.

### Why no options? `zhc explain`

`zhc explain <command> [subcommand...]` shows where a command's options come
from and, if nothing is suggested, why. It runs nothing:

```
$ zhc explain mytool deploy
command:     mytool deploy
file:        /usr/local/bin/mytool
man page:    none for mytool-deploy
result:      nothing; man only (the default) never runs a program.
             To read its --help: zstyle ':zhc:cmd:mytool' man yes
```

When options come from a man page, fish file or tldr page it also lists
the values whose kind is read from their description (`values: from the
description: --cache (directories)`) and the deprecated options left out,
so a wrong guess can be seen and turned off. With `man yes` it also shows
the script check, the sandbox, the cache file
and your answer. When the default `man only` finds no man page, the
completion list says so too.

Answers are kept in `~/.config/zsh-help-complete/decisions`
(`$XDG_CONFIG_HOME` is respected).

Only words starting with `-` ask. Subcommand names and option values
(`tool <Tab>`, `tool --env <Tab>`) use the help only of programs you
allowed before; for any other program, Tab just completes files as usual,
without asking or running anything.

If you trust everything you complete, `zstyle ':zhc:*' ask no` turns the
question off. Then the sandbox, script check, denylist, timeout and `--help`-only
default are the only protection, so consider also
`zstyle ':zhc:*' allow-paths no`, which runs only commands found in `PATH`.

## Why not `_gnu_generic`?

zsh's built-in `_gnu_generic` runs `--help` too, but:

- When `--help` output contains bracketed lines such as
  `--system-prompt[-file],`, it fails completely with
  `_arguments:comparguments:327: invalid option definition`, or such a line
  silently swallows the real option of the same name (`--system-prompt`).
  This plugin removes those lines from the help text before it is parsed,
  while keeping GNU style optional values like `--color[=WHEN]`.
- A command that doesn't understand `--help` and hangs will freeze the shell.
  Here `--help` runs with a timeout and with stdin closed (needs GNU
  `timeout`; on macOS run `brew install coreutils` to get `gtimeout`).
- It never asks, and it has no denylist or script check.

## Subcommands

A word right after the command (up to three levels: `tool run fast --`) is
treated as a subcommand when the command's help output lists it at the start
of an indented line, as in

```
Commands:
  build    Compile the project
  run, r   Run it
```

Then `tool build --<Tab>` completes the options of `tool build --help`. Other
words (`mv file.txt --`) are ordinary arguments and the command's own help is
used. Each subcommand has its own cache. Words after an option
(`tool --verbose build --`) are not checked for subcommands. Shell scripts'
subcommands are never run (see [Safety](#safety)).

Some tools print a subcommand's help with `tool help sub` rather than
`tool sub --help` (`go help build`). Tell the plugin per command:

```zsh
zstyle ':zhc:cmd:go' subcommand-help help
```

## Subcommand names

`tool <Tab>` lists the subcommands from the help output, with their
descriptions, followed by files. Sections like `Commands:`,
`Available Commands:` (Go/cobra), `Commands:` with `update|upgrade` aliases
(Node/commander) and argparse's `{serve,build}` are read; wrapped description
lines are not mistaken for names. This needs the program to be allowed
already (see [Safety](#safety)).

## Option values

Options written `--[no-]color` or `--cache/--no-cache` give both names.
Options whose description says they can be repeated ("can be repeated",
"may be given more than once") are offered again after use.

The options you use most come first: `rsync -<Tab>` lists those the shell
histories (zsh, bash, fish) show you use with rsync, most used first, as a
group of their own ("used most"), then all of them as usual. At most five,
only options its help or man page has, and per subcommand (`git commit`);
the histories are read again when they change.
`zstyle ':zhc:*' history-options 3` changes how many, `no` turns it off.
Likewise the values you gave an option before come first when completing
its value (`--env <Tab>`: `staging production`), if the help shows it takes
one; `zstyle ':zhc:*' history-values no` turns that off.

With `zstyle ':zhc:*' option-groups yes`, each option's description starts
with the heading it is under in the help or man page (`--proxy -- (Network)
use this proxy` under "Network options:"), when there are at least two such
headings. (zsh's option list has no group headings of its own here.)

Options whose description says they are deprecated or obsolete
("(deprecated)", "is deprecated", "Obsolete.", "deprecated alias") aren't
offered; "replaces the deprecated --foo" doesn't count against the option
saying it. `zstyle ':zhc:*' deprecated show` offers them again.

Options that exclude each other aren't offered once one is on the line:
the names of one option (`-v, --verbose`: after `-v`, `--verbose` isn't
offered), `--X` and `--no-X`, and options whose description says so
("mutually exclusive with --foo", "cannot be used with -a", "conflicts
with", "incompatible with"), both ways.

A value whose name says nothing (`--cache STRING`) is completed by what the
description starts with: "Directory to keep downloads in" completes
directories, and likewise hosts, URLs, users, ports and files; not for a
value named like a number (`SIZE`, `NUM`, `TIMEOUT`).

Options that take a value are recognized in the forms `--tag TAG`,
`--tag=TAG`, `--color[=WHEN]`, `--env {a,b}`, `--color <WHEN>` and
`--name string` (Go), so `tool --tag v1 --<Tab>` skips the value. Short
options too: `-e ENV, --env ENV` (argparse), `-f FILE, --file=FILE`
(optparse), `-o FILE --output=FILE` (docopt), and `-b, --bind ADDRESS`,
where the short option takes the long one's value. Then:

- listed choices are offered: argparse `{staging,production}`, clap
  `[possible values: auto, always, never]`, commander
  `(choices: "fast", "careful")`, also when they continue on the next line;
- choices written in the description are offered too: `WHEN is 'always',
  'never', or 'auto'` (GNU grep), `The WHEN argument defaults to 'always'
  and can also be 'auto' or 'never'` (ls), `sort by WORD instead of name:
  none (-U), size (-S), ...`, `one of: json, yaml`, and a table below
  `FORMAT is one of the following:` (tar);
- values named like `DIR` complete directories, `FILE` or `PATH` files,
  `HOST` host names, `USER` user names, `URL` URLs, `PORT` ports, `GROUP`
  groups;
- other values (`TAG`) complete nothing, so you don't get a misleading file
  list.

## Man pages in other languages

Man pages are read in your language when one is installed (`LANG=de_DE.UTF-8`
gives the German page): options and their descriptions come from it as they
are, and the SYNOPSIS and COMMANDS sections are recognized also under their
translated names (ÜBERSICHT, SINOPSIS, SÖZDİZİMİ, ОБЗОР, 書式, BEFEHLE,
COMMANDES, KOMUTLAR, ...). In a Turkish locale, where the upper case of `i`
is `İ`, value names like `FILE` and `DIR` are still recognized.

## fish completion files

Many tools install a completion file for the fish shell
(`/usr/share/fish/vendor_completions.d/tool.fish`), even where fish isn't
installed. When a command has no man page, its options, option values and
subcommands are read from that file, without running anything. Only static
`complete` lines are used: files that ask the program itself (cobra's
`__complete`, argcomplete) give nothing, and values that fish code computes
are left out. The directories searched are `~/.config/fish/completions` and
`fish/vendor_completions.d` and `fish/completions` under `$XDG_DATA_DIRS`
(default `/usr/local/share:/usr/share`) and `/opt/homebrew/share`:

```zsh
zstyle ':zhc:*' fish-dirs ~/my-fish-completions   # replaces the list
zstyle ':zhc:*' fish no                           # don't read them
```

## tldr pages

A command with neither a man page nor a fish completion file gets the
options its [tldr](https://tldr.sh) page shows in its examples, with the
example's description, if a tldr client keeps the pages on this machine
(tealdeer, tlrc, the Python or Node client: their caches are looked in).
That is only a few options of each tool, but also for tools installed with
npm, pip or cargo, which seldom have a man page. `{{[-c|--create]}}` gives
both names, `--file {{path}}` an option that takes a value. Examples of a
subcommand with a page of its own (`tool-sub.md`) make it a subcommand.
Reading a page runs nothing. `zstyle ':zhc:*' tldr no` turns it off,
`tldr-dirs` sets where to look.

## Arguments

Words that aren't options complete what the command's man page SYNOPSIS or
its `Usage:` line names: `DIR` or `<directory>` directories, `FILE`, `PATH`,
`SOURCE` or `DEST` files, `HOST` hosts, `URL` URLs, `USER` users, `PORT`
ports. `rmdir [OPTION]... DIRECTORY...` completes only directories.
Placeholders that belong to an option (`-o FILE`) are skipped. When there is
one usage line and its arguments are of different kinds, each position gets
its own: `tool FILE DIR` completes files first, then directories;
`ssh-like HOST PORT` hosts, then ports. When the line names none of these,
kinds that don't go together, or a repeated argument before others
(`cp SOURCE... DIRECTORY`), files etc. are completed as usual.

## Environment variables

The variables a man page describes in its ENVIRONMENT section (or a help
output under `Environment variables:`) are completed before the command:
type the command, go back to the start of the line and type a name.

```
$ RSYNC_<Tab> rsync -av src/ dst/
RSYNC_ICONV   -- Specify a default --iconv setting using this environment variable.
RSYNC_RSH     -- This environment variable allows you to override the default shell ...
...
```

With a subcommand after the command (`GIT_<Tab> git commit`), the
variables of the subcommand's own man page (`git-commit`) are offered
too. `RSYNC_ICO<Tab>` becomes `RSYNC_ICONV=`. The value is completed by what
the name or description says it is: `RSYNC_RSH=<Tab>` (the shell used as
the transport) completes commands, a `*_DIR` or `*_HOME` directories, and
so do hosts, URLs (`*_PROXY`), users and files; anything else completes as
zsh does on its own. Only names that no command matched
are offered, and only from man pages and fish files: nothing is run.
`zhc explain` lists them too; `zstyle ':zhc:*' environment no` turns it off.

## Own completions

Commands with their own `_foo` completion (git, docker, ...) keep it. Only
when that completion finds nothing for a word starting with `-` does the
plugin step in and read the options from the man page (or, with `man yes`,
from the help output, asking first). For example, zsh 5.9's `_mv` declares `--backup=` as taking a
separate argument, so `mv --backup --<Tab>` normally suggests nothing; with
this plugin it lists mv's options. This works through a `_zhc_fallback`
completer that the plugin inserts after `_complete` in the `completer` style.
If you set that style after loading the plugin, add `_zhc_fallback` after
`_complete` yourself:

```zsh
zstyle ':completion:*' completer _expand _complete _zhc_fallback _ignored
```

### Tools that print their own completion

Many newer CLIs (Go/cobra, Rust/clap, ...) have a `completion` subcommand
that prints a real zsh completion, which is better than anything read from
help text. When a tool's help lists `completion` or `completions`, the
completion list points it out, and one command installs it:

```sh
zhc install-completion mytool
```

This runs `mytool completion zsh` (or `completions zsh`) like a help call:
in the sandbox unless `sandbox no`, with the timeout, never for denylisted
commands. The output is kept only if it is a zsh completion (`#compdef`), in
`~/.local/share/zsh-help-complete/completions/_mytool` (`$XDG_DATA_HOME` is
respected), and loaded with the plugin from then on. Delete the file to
undo. `zstyle ':zhc:*' suggest-completion no` stops pointing it out.

### Writing a completion from what is read

For a tool without such a subcommand, `zhc generate mytool` writes a zsh
completion of its own from what the plugin reads (man page, fish completion
file, or with `man yes` its `--help`): an `_arguments` call with the options
and their descriptions, option values, `-v`/`--verbose` as alternatives,
options that may be repeated, subcommand names and what arguments are.
Subcommands with a man page or fish completion of their own
(`mytool-deploy`) get their options too; they are never run for it. It
goes in the same directory as above and is used from then on, so you can
edit it, or send it to the tool's authors. `zhc generate --print mytool`
writes it to the terminal instead.

```zsh
#compdef mytool
# Generated by zsh-help-complete (zhc generate mytool); source: man page mytool.
_arguments -s -S \
  '(-v --verbose)-v[more output]' \
  '(-v --verbose)--verbose[more output]' \
  '--format=[output format]:format:(json yaml)' \
  '*-I+[add DIR (may be given more than once)]:dir:_files -/' \
  '*:arg:_files'
```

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

`zhc setup` asks about the main settings one by one (answer with a number;
Enter keeps the current answer, marked `*`): whether programs may be run,
asking first, the sandbox, the timeout and commands never to run, the
options and values used most, reading man pages when a shell starts,
deprecated options, long descriptions, option headings, environment
variables, fish files, tldr pages and the file cache. `zhc setup mytool`
asks those that can be set per command, for mytool alone. The answers are written as zstyle
lines to `~/.config/zsh-help-complete/config.zsh`, which the plugin reads
when it is loaded, and apply at once; zstyle lines in `~/.zshrc` after the
plugin still win. `zhc setup reset` removes the file. Until there is one,
the first shell with the plugin says so once (`zstyle ':zhc:' setup-hint no`).

All settings can also be set by hand with zstyle.
The context is `:zhc:cmd:<command name>`: `:zhc:*` applies to every command,
`:zhc:cmd:mytool` to one.

```zsh
zstyle ':zhc:*' man yes                         # also run --help of commands without a man page (default: only, never run)
zstyle ':zhc:*' ask no                          # don't ask before the first run (see Safety)
zstyle ':zhc:*' decisions-file ~/.config/zsh-help-complete/decisions  # (default)
zstyle ':zhc:*' script-check no                 # run scripts even without signs of --help handling
zstyle ':zhc:*' man no                          # don't read man pages; always run --help
zstyle ':zhc:*' fish no                         # don't read fish completion files
zstyle ':zhc:*' fish-dirs ~/.config/fish/completions  # where to look for tool.fish
zstyle ':zhc:*' tldr no                         # don't read tldr pages (read after fish files)
zstyle ':zhc:*' tldr-dirs ~/tldr/pages/common   # where to look for tool.md
zstyle ':zhc:*' sandbox no                      # run help outside the sandbox (default: read-only, no network)
zstyle ':zhc:*' help-options --help             # help flags to try (default: only --help)
zstyle ':zhc:cmd:mytool' help-options --help -hh  # also try -hh for mytool
zstyle ':zhc:*' timeout 5                       # seconds allowed per help call
zstyle ':zhc:*' denylist rm dd mkfs shutdown    # replaces the default list
zstyle ':zhc:*' denylist rm 'mytool deploy'     # entries may name a subcommand
zstyle ':zhc:*' allow-paths no                  # never run executables given by path
zstyle ':zhc:*' subcommands no                  # no subcommand names; "tool sub --" uses "tool --help"
zstyle ':zhc:cmd:go' subcommand-help help       # subcommand help is "go help build", not "go build --help"
zstyle ':zhc:*' suggest-completion no           # don't point out "tool completion zsh"
zstyle ':zhc:*' prefetch no                     # don't read man pages in the background as you type
zstyle ':zhc:*' environment no                  # don't complete a command's environment variables before it
zstyle ':zhc:*' fallback no                     # leave commands with their own completion alone
zstyle ':zhc:*' ignore '--foo*'                 # option patterns to drop (default none)
zstyle ':zhc:*' cache no                        # don't keep help output and man pages in files
zstyle ':zhc:*' cache-dir ~/.cache/zsh-help-complete  # where it is kept (default)
zstyle ':zhc:*' max-desc 80                     # cut long descriptions to their first sentence and 80 characters
zstyle ':zhc:*' enabled no                      # disable
```

With several help flags, each is tried in turn and the output with the most
option lines wins. If one times out, the remaining flags are skipped.

Apart from `man`, `fish`, `fish-dirs`, `tldr`, `tldr-dirs`, `subcommands`, `fallback`, `ignore`,
`suggest-completion`, `prefetch`, `environment` and `enabled`, these
settings matter only when commands are run (`man yes` or `man no`).

The help output is kept in files under `~/.cache/zsh-help-complete`
(`$XDG_CACHE_HOME` is respected), so each command is run only once, not once
per shell. A file is used only while the executable is unchanged (same
mtime, size and inode; symlinks are followed) and the `help-options` and
`timeout` settings are the same, so an updated tool is re-read on the next
Tab, without restarting the shell. A help call that timed out is not kept.

Options read from man pages are kept there too (`man%<page>`), keyed by the
man page file and its mtime, size and inode, so a new shell doesn't render the
page again; an updated man page is re-read. What is read from a kept page or
help output (subcommands, argument kinds, option values) is kept next to it
(`<file>.specs`), so the first Tab in a new shell doesn't read a long page
again; it is used only with the same version of the plugin. And as soon as you have typed a
command without a completion of its own and a space, its man page is read in
the background, so even the first Tab finds it ready
(`zstyle ':zhc:*' prefetch no` turns that off; nothing is run either way).

## Demo

The GIF above shows the default settings, where no program is run: `deploy`
is completed from its man pages (subcommands, options, the values named in
a description), `notes` from its fish completion file; then `zhc explain`
and `zhc generate`, and the step-in when zsh's own `mv` completion finds
nothing. The demo tools are in `assets/demo`. It is recorded with
[vhs](https://github.com/charmbracelet/vhs) (needs `vhs` and `ttyd`): run
`vhs assets/demo.tape` from the repo root.

## Tests

```sh
zsh -f tests/run.zsh
```

Drives a real interactive zsh via `zpty`. Using fake commands, it checks man
pages (options, a subcommand's own page and `COMMANDS` section, nothing run
or asked, the `man` style), the
first-run question (each answer, remembered answers, asking again when the
program changed, `zhc allow`, non-option words never asking), the sandbox
(when `bwrap` or `sandbox-exec` works, and that nothing runs without one), option values (choices in three
formats, directories, files, skipping a value), subcommand names (aliases,
wrapped descriptions, nesting, argparse), the script check (shell scripts without signs
of `--help` handling, scripts by path, shell script subcommands not being
run, argparse subcommands), malformed help lines (including one sharing a
name with a real option), `--color[=WHEN]`, completing an option after
another, executables given by path, help flags, subcommands (nested,
unlisted words, denylisted subcommands), the styles, stepping in when a
command's own completion finds nothing (and staying out when it works),
re-reading an updated tool in the same shell, the file cache and the
parsed `.specs` kept next to it, options that exclude each other (one option's
names, `--X`/`--no-X`, "cannot be used with"), tldr pages (both names of
`{{[-c|--create]}}`, a subcommand's own page, nothing run), environment
variables from a man page's ENVIRONMENT section, a hanging `--help`, the
denylist, and the fallback to file completion.

`tests/corpus` holds the real help output of common tools (GNU ls and tar,
ugrep, curl, wget, rsync, jq, ripgrep, Python's argparse, pip, uv, cargo,
gh, docker) with what completing them must give, so a change in parsing
shows up on real formats, not only on the fake commands. To add a tool, put
its output in `tests/corpus/<tool>.txt` and a line in `tests/corpus/expect`.

`zsh -f tests/bench.zsh` times reading each corpus text (what the first Tab
does) and a later Tab (from the session memo). CI runs it after the tests
on Ubuntu and macOS and warns when the corpus takes more than 4 s in all.

CI runs them on Ubuntu and macOS; in containers on Debian, Ubuntu 22.04
(zsh 5.8), Fedora, Arch, openSUSE Tumbleweed and Alpine (busybox, mandoc); in
VMs on FreeBSD, OpenBSD, NetBSD and DragonFly BSD; and, experimentally, on
Windows under MSYS2.

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE)
