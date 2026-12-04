# Changelog

All notable changes, newest first. The same notes are on the
[releases page](https://github.com/tanaydin/zsh-help-complete/releases).

## Unreleased

### Tests
- CI on more systems: ARM64 Linux and Intel macOS, Debian oldstable, Rocky Linux 9, Amazon Linux 2023, Void Linux, and (experimental) Solaris and OmniOS.

### Changed
- **The shell histories are read again when they change** (looked at once a minute at most), so what you typed since the shell started counts too.

### Added
- **`zhc setup` asks more** (the timeout, commands never to run, values used before, option headings, the file cache), and **`zhc setup mytool`** sets them for one command; the file keeps the other commands' lines.
- **`zstyle ':zhc:*' option-groups yes`**: each option's description starts with the heading it is under in the help or man page ("Network options:" gives `(Network) use this proxy`), when there are at least two. Off by default.
- **Values you gave before come first**: completing an option's value (`--env <Tab>`, `--env=<Tab>`) offers the values the shell histories show you gave it, most used first, as a group of their own; only if the help shows the option takes a value. `zstyle ':zhc:*' history-values no`.
- **A hint to run `zhc setup`**, once, in the first interactive shell with the plugin and no setup file. `zstyle ':zhc:' setup-hint no` turns it off.

### Fixed
- `zhc` alone printed "shift count must be <= $#" instead of its usage.
- A test that failed now and then on DragonFly BSD, where the line is redrawn after completing it.

## 0.12.0 (2026-12-04)

### Added
- **`zhc setup`**: a few questions about the main settings (whether programs may be run, the sandbox, the options used most, reading man pages at start, deprecated options, long descriptions, environment variables, fish and tldr), answered by number; the answers are kept as zstyle lines in `~/.config/zsh-help-complete/config.zsh`, read when the plugin is loaded. `zhc setup reset` removes them.

## 0.11.0 (2026-12-04)

### Added
- **`zhc explain`** lists the option values whose kind is read from their description (`--cache (directories)`) and the deprecated options left out.
- **Deprecated and obsolete options are left out**: those whose description says "(deprecated)", "is deprecated", "Obsolete." and the like, on their line or (man pages) the lines below. `zstyle ':zhc:*' deprecated show` offers them again.
- **`zstyle ':zhc:' warm-on-start N`**: `zhc warm N` by itself, in the background before the first prompt, at most once a day. Off by default.
- **The options you use most come first**: `rsync -<Tab>` lists, as a group of their own, the options the zsh, bash and fish histories show you use most with it (per subcommand too: `git commit -<Tab>`), at most five and only real ones. `zstyle ':zhc:*' history-options N|no`.

### Fixed
- **`zstyle ':zhc:*' ignore`** works: its patterns were handed to `_arguments -i` one by one, which takes an array's name or a `(pattern ...)` list, so nothing was left out.

## 0.10.0 (2026-12-04)

### Added
- **`zhc warm [N]`**: reads now the man pages (or fish files, tldr pages) of the N (50) commands used most in the zsh, bash and fish histories that have no completion of their own, and keeps them with what is parsed from them, so their first Tab is fast too. Nothing is run. `zstyle ':zhc:' history-files` sets the histories read.
- **What a value is, from the description**: `--cache STRING  Directory to keep downloads in` completes directories; likewise hosts, URLs, users, ports and files, from the first words of the description, when the value's name says nothing and isn't a number, size, mode or the like.

## 0.9.0 (2026-12-04)

### Added
- **Environment variables of subcommands**: `GIT_<Tab> git commit` also offers the variables of the `git-commit` man page.
- **Values of environment variables**: `RSYNC_RSH=<Tab> rsync` completes commands (the man page says it's the shell used as the transport), `FOO_DIR=` / `FOO_HOME=` directories, and hosts, URLs, users and files by name or description; other variables complete as before.
- **`zstyle ':zhc:*' max-desc N`** cuts long descriptions (man pages such as bwrap's fill the screen) to their first sentence and N characters. Off by default.
- **`zhc stats`**: what is in the cache (man pages, help output, parsed `.specs`) and its size, the answers given, and how many man pages, fish files and tldr pages this shell has read.

### Removed
- `tests/corpus` (the help output of 14 tools and what completing them must give) and the benchmark that read it.

## 0.8.0 (2026-12-04)

### Added
- **Environment variables**: the variables a man page describes (ENVIRONMENT section) are completed before the command, as `NAME=`: `RSYNC_<Tab> rsync ...`, `SSH_A<Tab> ssh ...`. Nothing is run. `zhc explain` lists them; `zstyle ':zhc:*' environment no` turns it off.
- **tldr pages as a source**, after man pages and fish files: the options a tool's tldr page shows in its examples, with their descriptions, read from the cache of a tldr client (tealdeer, tlrc, the Python or Node one). Subcommands with a page of their own are subcommands. Nothing is run. `zstyle ':zhc:*' tldr no` turns it off, `tldr-dirs` sets where to look.
- **Options that exclude each other**: after `-v`, `--verbose` isn't offered (one option's names), nor `--no-color` after `--color`, nor options whose description says they can't be used together ("mutually exclusive with", "cannot be used with", "conflicts with", "incompatible with"), both ways.

### Changed
- **The first Tab in a new shell is fast too.** What is read from a man page or help output is kept in a file next to it in the cache (`<file>.specs`), so a new shell doesn't read the page again: `rsync` 0.8 s to 60 ms, `curl` 0.35 s to 50 ms. It is used only with the same version of the plugin; `zhc cache prune` removes the rest.

## 0.7.1 (2026-12-04)

### Changed
- **Faster completion with long man pages.** What is read from a man page, fish file or help output (subcommands, argument kinds, option values) is kept for the shell, so each later Tab only looks it up: for `rsync` a Tab took 2.7 s, now about 10 ms (`curl` 0.7 s to 10 ms). The first Tab in a shell is faster too (`rsync` 2.7 s to 0.8 s): value names are looked up in a long text without splitting and copying it for each name. The suggestions are the same.

## 0.7.0 (2026-12-04)

### Added
- **`zhc generate` writes subcommands' options too**: a subcommand with a man page or fish completion of its own (`tool-sub` man page) gets an `_arguments` call of its own in the generated file. Subcommands are never run for it.
- **Option values named `HOST`, `USER`, `URL`, `PORT` or `GROUP`** complete host names, user names, URLs, ports or groups (before, only `DIR` and `FILE`/`PATH` were recognized for option values).
- **Arguments by position**: when the one usage line names arguments of different kinds (`tool FILE DIR`, `tool HOST PORT`), each argument completes its own kind. With repeated arguments before others (`cp SOURCE... DIRECTORY`) it stays as before.
- **Completion for the `zhc` command** itself: its actions, command names, `zhc cache list|prune|clear`.
- **`zhc cache prune`** removes cache entries of commands and man pages that are gone, and entries in an older format.
- **`zhc doctor` points out conflicts**: the plugin loaded twice or from two copies, another `-default-` completer, commands set to `_gnu_generic`, an `options` command style set over the plugin's, a completer list without `_zhc_fallback`. In a terminal it asks whether to turn each off; what you turn off stays off in new shells (after `~/.zshrc`), without editing it. **`zhc fixes [list|clear]`** shows or undoes them.
- This changelog.

### Fixed
- In man pages, an option as wide as the tag column (`--zero`, `--help`, `--acls`) was read as taking a value, the first word of its description (`--zero end`), because only one space separates them there.
- Man pages that list only subcommands (no options) were ignored.

## 0.6.1 (2026-12-03)

### Fixed
- Subcommands in a man page's COMMANDS section were missed when the description is on the next line (a long name such as `rollback`) or only one space after the name (a name as wide as the tag column, such as `status show ...`). This affects completion of subcommand names and `zhc generate`.

### Demo
- The demo GIF shows more, all with the default settings (nothing is run): a tool completed from its man pages (subcommands, options, values named in a description), a tool completed from its fish completion file, `zhc explain`, `zhc generate`, and the step-in when zsh's own `mv` completion finds nothing.



## 0.6.0 (2026-12-03)

### Added
- **fish completion files as a source.** When a command has no man page, its options, option values and subcommands are read from its fish completion file (`/usr/share/fish/vendor_completions.d/tool.fish` and the like), which many tools install even where fish isn't used. Nothing is run. Only static `complete` lines are used. `zstyle ':zhc:*' fish no` turns it off, and `fish-dirs` sets where to look.
- **Value lists written in descriptions** are offered: `WHEN is 'always', 'never', or 'auto'` (GNU grep), `can also be 'auto' or 'never'` (ls), `sort by WORD instead of name: none (-U), size (-S), ...`, `one of: json, yaml`, and a value table below `FORMAT is one of the following:` (tar).
- **Short options that take a value** get their value completed too: `-e ENV, --env ENV`, `-f FILE, --file=FILE`, and `-b, --bind ADDRESS` (the short option takes the long one's value).
- **`zhc generate [--print] <command>`** writes a zsh completion of the command's own from what the plugin reads: options with descriptions, values, `-v`/`--verbose` as alternatives, options that may be repeated, subcommand names and the argument kind. It is kept, loaded from then on and can be edited or shared. With the default settings nothing is run.
- **`zhc doctor`** shows what the plugin can use here: zsh version, compinit, man/timeout/bwrap, man mode, whether the sandbox works, fish directories, cache. **`zhc cache list|clear`** shows or removes the cache.
- **Options that may be repeated** (the description says "can be repeated" or "may be given more than once") are still offered after use. `--cache/--no-cache` gives both names.
- **Translated man pages**: SYNOPSIS and COMMANDS are also recognized under their translated names (ÜBERSICHT, SINOPSIS, SÖZDİZİMİ, ОБЗОР, 書式, BEFEHLE, KOMUTLAR, ...).
- **Prefetch:** once you've typed a command without a completion of its own, followed by a space, its man page is read in the background, so even the first Tab finds it ready. `zstyle ':zhc:*' prefetch no` turns it off. Nothing is run either way.

### Changed
- Man pages are read without `col`: bold, underline and tabs are removed in zsh on every system (OpenBSD's `col` garbled characters that aren't ASCII). Cached man pages are re-read once.

### Fixed
- **zsh 5.8:** the plugin now also steps in when a command's own completion finds nothing (`mv --backup --<Tab>`). zsh 5.8's `_arguments` read `--backup[=CONTROL]` as taking a required value, which it then took from the next word; on 5.8 such options are now plain options.
- In a Turkish locale, value names like `DIR` and `FILE` weren't recognized: `(#i)` lowercases `I` to `ı` there.
- Help output with placeholders containing spaces (curl's `<file name>`) and ugrep's `---[FILE]` option no longer make zsh reject the whole option list.
- Reading value lists from long help texts was slow (seconds for ugrep and tar); it now takes milliseconds.

### Tests and CI
- `tests/corpus`: the real help output of 14 common tools (GNU ls and tar, ugrep, curl, wget, rsync, jq, ripgrep, Python's argparse, pip, uv, cargo, gh, docker), with what completing them must give.
- The tests that used to be skipped on zsh 5.8 now run there too.
- The test harness waits for a free pseudo terminal (NetBSD), and says why man tests are skipped.

### Demo
- The demo GIF was re-recorded with the default settings (man pages only, nothing run). It now also shows `zhc explain`.



## 0.5.0 (2026-12-03)

### Added
- **`zhc explain <command> [subcommand...]`** shows where a command's options come from (man page, help output or nothing) and why: man page, script check, sandbox, cache, your answer. It runs nothing. The "Help output parsed wrong" issue template asks for its output.
- **A hint when nothing is suggested**: with the default `man only`, a command without a man page now says so in the completion list, with the setting that reads its `--help`.
- **Tools that print their own zsh completion** (`tool completion zsh`, Go/cobra, Rust/clap, ...) are pointed out, and `zhc install-completion <command>` installs it: it runs in the sandbox with the timeout, is kept only if it is a `#compdef` script (in `~/.local/share/zsh-help-complete/completions`) and is loaded from then on. `zstyle ':zhc:*' suggest-completion no` turns the hint off.
- **`subcommand-help`** style for tools whose subcommand help is `tool help sub` (`zstyle ':zhc:cmd:go' subcommand-help help`).
- **Argument kinds**: non-option words complete what the man page SYNOPSIS or the `Usage:` line names: `DIR` directories, `FILE`/`PATH`/`SOURCE`/`DEST` files, `HOST` hosts, `URL` URLs, `USER` users.

### Changed
- Options read from man pages are cached on disk too, keyed by the man page file, so a new shell doesn't render the page again.

### Fixed
- Long options that follow a short option's value were lost: `-e ENV, --env ENV` (argparse's default format), `-f FILE, --file=FILE` (optparse), `-o FILE --output=FILE` (docopt); also the second option of click's `--shout / --no-shout`. Every `--opt VALUE` on a line is now recognized, and color codes and carriage returns in help output are ignored.
- Man pages are read on systems without `col` (Alpine/busybox): bold and underline are stripped in zsh.
- On Windows (MSYS2/Cygwin), directories that `mkdir -m 700` created but couldn't chmod are accepted, so caching and `zhc install-completion` work there.

### Known limitations
- On zsh 5.8, the plugin doesn't step in when a command's own completion finds nothing (e.g. `mv --backup --<Tab>`); that needs zsh 5.9.

### Tests and CI
- Tests now also run in containers on Debian, Ubuntu 22.04 (zsh 5.8), Fedora, Arch, openSUSE Tumbleweed and Alpine, in VMs on FreeBSD, OpenBSD, NetBSD and DragonFly BSD, and on Windows (MSYS2).
- The sandbox is tested everywhere: for real where bwrap/sandbox-exec works (containers run privileged), and where there is none, that nothing is run.
- The suite waits for each completion to finish instead of a fixed time: about 30 seconds instead of 8 minutes.

Tested with zsh 5.9 and 5.8 on Linux (Ubuntu, Debian, Fedora, Arch, openSUSE, Alpine), macOS, FreeBSD, OpenBSD, NetBSD, DragonFly BSD and Windows (MSYS2).



## 0.4.0 (2026-12-03)

### Changed (breaking)
- **By default no program is ever run.** Options, subcommand names and option values are read only from man pages (sections 1 and 8; a subcommand's own page, `git commit` -> `git-commit`, is used too). A command without a man page gets normal file completion.
- To complete commands without a man page from their `--help` output as before (asking before the first run), add:
  ```zsh
  zstyle ':zhc:*' man yes
  ```
  `zstyle ':zhc:*' man no` skips man pages and always runs `--help`.
- **Help calls run in a sandbox by default** (read-only, no network): bubblewrap on Linux (`apt install bubblewrap`), `sandbox-exec` on macOS. Without a working sandbox nothing is run and the completion list says why. `zstyle ':zhc:*' sandbox no` (or per command, `':zhc:cmd:mytool'`) turns it off.

### Added
- Man page reading: `man 1`/`man 8` pages are rendered as plain text and their options, `COMMANDS` sections and option values are used. Reading a man page never runs the program, so there is no question either.

### Fixed
- A `bwrap` that is installed but can't run (user namespaces disabled) no longer leads to empty, cached help: the sandbox is checked once per shell.

Tested with zsh 5.9 on Linux and macOS (66 tests).



## 0.3.1 (2026-11-30)

### Fixed
- Options with argparse choices (`--env {staging,production}`) showed a broken description (`,production}`) in the option list: `_arguments` splits help lines at commas, which cut the option in two. The choices are still offered as values.

### Other
- New issue template for help output the plugin parses wrong: it asks for the command, its full help output, what you typed, expected and got, and the versions.
- The demo GIF now shows subcommand names and option values.

Tested with zsh 5.9 on Linux and macOS (58 tests).


## 0.3.0 (2026-11-29)

### New
- **Subcommand names**: `tool <Tab>` lists the subcommands from the help output, with their descriptions, then files. Reads `Commands:`, `Available Commands:` (Go/cobra), commander's `update|upgrade` aliases and argparse's `{serve,build}`; wrapped description lines are not mistaken for names. Only for programs you allowed before: for any other program `tool <Tab>` completes files as usual, without asking or running anything.
- **Option values**: `--env <Tab>` offers the listed choices: argparse `{staging,production}`, clap `[possible values: ...]`, commander `(choices: "a", "b")`, also when they continue on the next line. Values named like `DIR` complete directories, `FILE`/`PATH` files; others (like `TAG`) complete nothing instead of a misleading file list.
- **Optional sandbox**: `zstyle ':zhc:*' sandbox yes` runs the help call read-only and without network, under bubblewrap (`bwrap`) on Linux or `sandbox-exec` on macOS. If neither is available, nothing is run and a message says why.

### Fixed
- `tool --tag v1 --<Tab>` found nothing: options written as `--tag TAG`, `--color <WHEN>` or Go's `--name string` weren't known to take a value, so `v1` was taken as an argument. They are now recognized.

### Notes
- The help cache format changed; existing caches are re-read automatically on first use.
- Tested with zsh 5.9 on Linux and macOS (57 tests), including the sandbox on both.


## 0.2.0 (2026-11-29)

### ⚠️ Behavior change: the plugin now asks before running a program

Completing options means running the program (`tool --help`). From this release on, the first time a program would be run you are asked below the command line:

```
zsh-help-complete: run "mytool --help" (/usr/local/bin/mytool) to read its options?  [y]es  [o]nce  [n]ot now  ne[v]er
```

So after updating you'll see this once for commands that completed silently before. If the program changes after you allowed it, you're asked again (marked `CHANGED`). Answers are managed with `zhc allow|deny|forget|list`; `zstyle ':zhc:*' ask no` turns the question off. See [Safety](https://github.com/tanaydin/zsh-help-complete#safety) in the README.

### New
- **Subcommands**: `tool sub --<Tab>` reads `tool sub --help` (up to three levels), when the command's help lists `sub`. Each subcommand has its own cache; denylist entries may name a subcommand (`'mytool deploy'`).
- **Script check**: shell scripts with no sign of handling `--help` are not run, and shell scripts' subcommands are never run (so `./manage.sh deploy --<Tab>` can't trigger a deploy). Scripts given by path need an argument parser or signs of handling `--help`.
- **`zhc` command**: `zhc allow|deny|forget <command>`, `zhc list`, `zhc clear-cache`.

### Changed
- Only `--help` is tried by default. `-h` isn't help everywhere and `-help` may be read as `-h -e -l -p`; other flags can be set per command with the `help-options` style.

Tested with zsh 5.9 on Linux and macOS (39 tests).


## 0.1.0 (2026-11-29)

First release.

Tab completion of options for every command that has no completion of its own: pressing Tab on a word starting with `-` reads the command's help output and suggests its options.

![demo](https://raw.githubusercontent.com/tanaydin/zsh-help-complete/v0.1.0/assets/demo.gif)

### Features
- Works for commands in `PATH`, executables given by path (`./script.py`) and aliases.
- Tries `--help`, `-h`, `-hh`, `-help` and uses the output listing the most options.
- Removes help lines that break zsh's `_gnu_generic` (e.g. `--system-prompt[-file],`), keeps GNU style `--color[=WHEN]`.
- Steps in when a command's own completion finds nothing for an option word, e.g. `mv --backup --<Tab>` (zsh 5.9's `_mv` can't complete it).
- Never freezes the shell: help runs with a timeout and with stdin closed (GNU `timeout`, or `gtimeout` on macOS).
- Never runs denylisted commands (`rm`, `dd`, `shutdown`, ...); `allow-paths no` stops running executables given by path.
- Help output is cached in `~/.cache/zsh-help-complete` and re-read automatically when the tool is updated, no `exec zsh` needed.
- Tested on Linux and macOS with zsh 5.9.

See the README for installation (oh-my-zsh, zinit, antidote, manual) and settings.


