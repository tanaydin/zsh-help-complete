#!/usr/bin/env zsh
# Tests Tab completion inside a real interactive zsh driven by zpty.
# Usage: zsh -f tests/run.zsh
emulate -L zsh
setopt extendedglob
zmodload zsh/zpty
root=${0:A:h:h}
tmp=$(mktemp -d); trap 'rm -rf $tmp; zpty -d z 2>/dev/null' EXIT
mkdir -p $tmp/bin $tmp/files; touch $tmp/files/file_one.txt
# PATH in the test shells: the fake commands, the system, and wherever zsh,
# python3, timeout, man etc. live (/usr/local/bin on FreeBSD and OpenBSD,
# /usr/pkg/bin on NetBSD, Homebrew on macOS)
tpath=$tmp/bin:/usr/bin:/bin
for c in zsh python3 timeout gtimeout man col bwrap; do
  (( $+commands[$c] )) && [[ :$tpath: != *:${commands[$c]:h}:* ]] && tpath+=:${commands[$c]:h}
done
cat > $tmp/bin/fakebroken <<'X'
#!/bin/sh
cat <<H
Usage: fakebroken [options]
  --alpha                 first option
  --beta <x>              second option
                          --gamma[-file],
                          --append-gamma[-file], --add-dir
  --gamma <x>             third option
  --gamma-snapshot        fourth option
  --color[=WHEN]          GNU optional value
H
X
cat > $tmp/bin/fakehang <<'X'
#!/bin/sh
# handles --help (but hangs)
sleep 30; echo "  --never"
X
cat > $tmp/bin/fakedanger <<X
#!/bin/sh
# handles --help
touch $tmp/RAN; echo "  --danger"
X
cat > $tmp/files/localtool <<'X'
#!/bin/sh
# handles --help and -hh
echo "  --basic                 basic option"
[ "$1" = -hh ] && echo "  --advanced              advanced option"
X
cat > $tmp/bin/fakemv <<'X'
#!/bin/sh
# handles --help
echo "      --backup[=CONTROL]       make a backup"
echo "  -v, --verbose                explain what is being done"
X
cat > $tmp/bin/fakegood <<X
#!/bin/sh
# handles --help
touch $tmp/RAN_GOOD; echo "  --from-help"
X
# Own completions: fakemv copies the bug in zsh 5.9's _mv ("--backup=" takes a
# separate argument, so "--backup --" finds nothing); fakegood works.
cat > $tmp/comp.zsh <<'X'
_fakemv() { _arguments '--backup=[make a backup]: : _values "backup type" none simple' '--verbose[explain]' }
compdef _fakemv fakemv
compdef '_arguments "--good[own completion]"' fakegood
X
printf '#!/bin/sh\n# usage\necho "  --old-opt   old option"\n' > $tmp/bin/fakever
printf '#!/bin/sh\n# usage\necho "  --new-opt   new option"\n' > $tmp/fakever.v2
cat > $tmp/bin/fakecount <<X
#!/bin/sh
# handles --help
echo run >> $tmp/count; echo "  --counted   counted option"
X
cat > $tmp/bin/fakesub <<X
#!/usr/bin/env python3
import sys, pathlib
a = sys.argv[1:]
if a[:1] == ["build"]:
    print("  --release      build in release mode")
elif a[:1] == ["run"]:
    pathlib.Path("$tmp/RAN_SUB").touch()
    if a[1:2] == ["fast"]:
        print("  --turbo        go even faster")
    else:
        print("  --watch        rerun on change\nCommands:\n  fast           run quickly")
else:
    print("Usage: fakesub [--global] <command>\n  --global       global option\nCommands:\n"
          "  build          compile it\n  run, r         run it\n"
          "                 more words about run\n"
          "  deploy [options] <env>   deploy it\n  update|upgrade   update it")
X
cat > $tmp/bin/fakeask <<X
#!/bin/sh
# handles --help
touch $tmp/RAN_ASK; echo "  --asked     asked option"
X
cat > $tmp/fakeask.v2 <<X
#!/bin/sh
# handles --help (version 2)
touch $tmp/RAN_ASK; echo "  --asked     asked option"
X
cat > $tmp/bin/fakevals <<'X'
#!/bin/sh
# handles --help
cat <<H
Options:
  --env {staging,production}
                        target environment
  --color <WHEN>        coloring [possible values: auto, always, never]
  --config FILE         config file
  --outdir DIR          output directory
  --tag TAG             image tag
  --namespace string    namespace (Go style)
  --dry-run             do nothing
  --mode <mode>         run mode, as commander prints it (choices:
                        "fast", "careful", default: "fast")
H
X
mkdir -p $tmp/files/adir; touch $tmp/files/adfile.txt
# A program with man pages (for itself and its subcommand "sub")
cat > $tmp/bin/fakeman <<X
#!/bin/sh
# handles --help
touch $tmp/RAN_MAN; echo "  --from-help   option from the help output"
X
mkdir -p $tmp/man/man1
cat > $tmp/man/man1/fakeman.1 <<'X'
.TH FAKEMAN 1
.SH NAME
fakeman \- test program
.SH SYNOPSIS
\fBfakeman\fR [\fIOPTION\fR]... \fIDIR\fR
.SH OPTIONS
.TP
\fB\-\-from\-man\fR
option from the man page
.TP
\fB\-\-level\fR \fILEVEL\fR
how much
.SH COMMANDS
.TP
.B sub
the subcommand
X
MANPATH=$tmp/man man 1 fakeman 2>/dev/null | grep -q from && mantests=1 || mantests=0
cat > $tmp/man/man1/fakeman-sub.1 <<'X'
.TH FAKEMAN-SUB 1
.SH NAME
fakeman-sub \- test subcommand
.SH OPTIONS
.TP
\fB\-\-sub\-opt\fR
option of the subcommand
X
cat > $tmp/bin/fakebox <<X
#!/bin/sh
# handles --help; tries to write a file
touch $tmp/WROTE 2>/dev/null; echo "  --boxed     boxed option"
X
# Scripts given by path, for the script check
# Prints its own zsh completion, has "fakegen help build", and its usage
# line names a DIR
cat > $tmp/bin/fakegen <<'X'
#!/usr/bin/env python3
import sys
a = sys.argv[1:]
if a[:2] == ["completion", "zsh"]:
    print('#compdef fakegen\n_fakegen() { _arguments "--from-own[own completion]" }\n'
          'if [ "$funcstack[1]" = "_fakegen" ]; then _fakegen "$@"; else compdef _fakegen fakegen; fi')
elif a == ["help", "build"]:
    print("  --via-help-sub   from fakegen help build")
elif a[:1] == ["build"]:
    print("  --via-sub-help   from fakegen build --help")
else:
    print("Usage: fakegen [OPTIONS] DIR\nCommands:\n  build        build it\n"
          "  completion   print a shell completion\n\nOptions:\n"
          "  --gen-opt    an option\n  --gen-more   another option")
X
# Help formats where the value of a short option comes before the long
# option (argparse, optparse, docopt), click's "--a / --no-a", color codes
# and CRLF line ends
cat > $tmp/bin/fakecorner <<'X'
#!/bin/sh
# handles --help
printf '%s\r\n' \
  '  -e ENV, --env ENV     target env (argparse)' \
  '  -f FILE, --file=FILE  read FILE (optparse)' \
  '  -o FILE --output=FILE  Output file (docopt)' \
  '  --shout / --no-shout  shout it (click)' \
  '  --long LONG, --alias LONG   two long names with a value'
printf '\033[1m  --colored\033[0m   colored help\n'
X
# No man page, but a fish completion file (and running it would be noticed)
cat > $tmp/bin/fakefish <<X
#!/bin/sh
touch $tmp/RAN_FISH
X
mkdir -p $tmp/fish
cat > $tmp/fish/fakefish.fish <<'X'
# static lines, as clap and hand-written files have them
complete -c fakefish -n "__fish_use_subcommand" -s v -l verbose -d 'Be verbose'
complete -c fakefish -n "__fish_use_subcommand" -l format -x -a 'json yaml' -d 'Output format'
complete -c fakefish -n "__fish_use_subcommand" -s o -l output -r \
    -d 'Output file'
complete -c fakefish -n "__fish_use_subcommand" -f -a build -d 'Build it'
complete -c fakefish -n "__fish_use_subcommand" -f -a deploy -d 'Deploy it'
complete -c fakefish -n "__fish_seen_subcommand_from build" -l release -d 'Release build'
# computed by fish code: left out
complete -c fakefish -f -a '(__fakefish_dynamic)'
X
cat > $tmp/files/plain.sh <<X
#!/bin/sh
touch $tmp/RAN_PLAIN; echo "  --plain   plain option"
X
cat > $tmp/files/plain.py <<X
#!/usr/bin/env python3
open("$tmp/RAN_PLAINPY", "w"); print("  --plainpy   option")
X
cat > $tmp/files/manage.sh <<X
#!/bin/sh
case "\$1" in
  deploy) touch $tmp/RAN_DEPLOY; echo "  --prod     deploy to production" ;;
  *)      printf 'usage: manage.sh <command>\\n  --quiet    less output\\nCommands:\\n  deploy     deploy it\\n' ;;
esac
X
cat > $tmp/files/app.py <<'X'
#!/usr/bin/env python3
import argparse
p = argparse.ArgumentParser()
p.add_argument("--debug", action="store_true", help="debug output")
sub = p.add_subparsers(dest="cmd", title="commands")
serve = sub.add_parser("serve", help="start the server")
serve.add_argument("--port", help="port to listen on")
p.parse_args()
X
chmod +x $tmp/bin/* $tmp/files/*.(sh|py) $tmp/files/localtool $tmp/fakever.v2 $tmp/fakeask.v2

pass=0 fail=0
# $1: load plugin (1/0)  $2: line to type  $3: most seconds to wait  $4: extra setup
# $5: optional first step, typed and completed (output kept) before $2
# -> puts the output in $out
# After Tab, ^X% is typed: zle handles keys in order, so its widget prints
# ZHC_DONE only once the completion has finished. Waiting for that instead
# of a fixed time keeps each test short. (A first-run question would read
# ^X% as its answer; the first step ($5) of the ask tests therefore waits
# until the output goes quiet instead.)
zmodload zsh/datetime
# Each completion runs in a subshell, which gives back its output: what a
# pseudo terminal session leaves behind (OpenBSD stopped this script, silently,
# at the 122nd: it allows a process 128 open files by default) goes away with
# it, and a crash there is a failed check, not the end of the run.
complete_line() {
  # ZHC_TRACE=1: say which line is being completed (to find where a run stops)
  [[ -n $ZHC_TRACE ]] && print -u2 "trace: $2"
  out=$(_complete_line_run "$@")
  # On OpenBSD the shell under test now and then aborts in the middle of a
  # completion with "zsh(pid) in malloc(): recursive call" (about one in a
  # hundred, a different line each run). That is zsh there, not what is
  # tested: the line is completed again (in a new shell), and said so.
  local -i again
  for (( again = 1; again <= 2; again++ )); do
    [[ $out == *'in malloc(): recursive call'* ]] || break
    print -r -- "note - zsh crashed in malloc() completing '$2'; completing it again"
    out=$(_complete_line_run "$@")
  done
}
_complete_line_run() {
  # A slow VM (NetBSD in CI) can run out of pseudo terminals for a while,
  # until those of the shells just closed are freed: wait for one
  local -i try
  for (( try = 1; try <= 60; try++ )); do
    zpty z "env -i HOME=$tmp PATH=$tpath TERM=${zterm:-dumb} zsh -f -i" 2>/dev/null && break
    (( try == 60 )) && print -u2 "complete_line: no pseudo terminal for 30 s"
    sleep 0.5
  done
  zpty -w z "PS1='> '; cd $tmp/files; autoload -U compinit; compinit -C -u -d $tmp/zcd"
  # (spelled so that the echo of this line doesn't contain the marker)
  zpty -w z "zhc_done() { zle -M ZHC_\${:-DONE} }; zle -N zhc_done; bindkey '^X%' zhc_done"
  (( $1 )) && zpty -w z "source $root/zsh-help-complete.plugin.zsh; zstyle ':zhc:*' denylist fakedanger; zstyle ':zhc:*' ask no; zstyle ':zhc:*' man yes; zstyle ':zhc:*' sandbox no"
  (( $1 )) || zpty -w z "compdef _gnu_generic fakebroken"
  [[ -n $4 ]] && zpty -w z "$4"
  zpty -w z 'print SETUP_${:-OK}'
  # Wait until the setup has run (only the output says SETUP_OK, not the echo)
  out=; local chunk junk
  local -F start=$EPOCHREALTIME last
  while (( EPOCHREALTIME - start < 20 )) && [[ $junk != *SETUP_OK* ]]; do
    if zpty -r -t z chunk; then junk+=$chunk; else sleep 0.05; fi
  done
  if [[ -n $5 ]]; then
    zpty -w -n z "$5"$'\t'
    start=$EPOCHREALTIME last=$EPOCHREALTIME
    while (( EPOCHREALTIME - start < 3 && EPOCHREALTIME - last < 1 )); do
      if zpty -r -t z chunk; then out+=$chunk; last=$EPOCHREALTIME; else sleep 0.05; fi
    done
  fi
  # (znotab=1: type the line without Tab, e.g. to see what typing alone does)
  if (( znotab )); then zpty -w -n z "$2"$'\C-x%'; else zpty -w -n z "$2"$'\t\C-x%'; fi
  start=$EPOCHREALTIME
  while (( EPOCHREALTIME - start < ${3:-6} )) && [[ $out != *ZHC_DONE* ]]; do
    if zpty -r -t z chunk; then out+=$chunk; else sleep 0.05; fi
  done
  zpty -d z
  out=${out//$'\e'\[[0-9;?]#[a-zA-Z]/}
  print -rn -- "$out"
}
check() { # name, condition result
  if (( $2 )); then print "ok   - $1"; (( pass++ )); else print "FAIL - $1\n---\n$out\n---"; (( fail++ )); fi
}

# zsh 5.9 behavior: its _gnu_generic errors on malformed help (5.8's
# _arguments reads those lines differently)
autoload -U is-at-least
is-at-least 5.9 && zsh59=1 || zsh59=0
if (( zsh59 )); then
  complete_line 0 'fakebroken --al'
  check "baseline: _gnu_generic errors on malformed help" $(( ${out[(I)*invalid option definition*]} ))
else
  print "skip - zsh 5.9 baseline (_gnu_generic errors) on zsh $ZSH_VERSION"
fi

complete_line 1 'fakebroken --al'
check "--alpha is suggested despite malformed help lines" $(( ${out[(I)*fakebroken --alpha*]} && ! ${out[(I)*invalid option*]} ))

complete_line 1 'fakebroken --gam'$'\t'
check "option sharing a name with a malformed line is kept (--gamma)" $(( ${out[(I)*third option*]} && ${out[(I)*fourth option*]} ))

complete_line 1 'fakebroken --alpha --be'
check "second option after a flag is completed (fakebroken --alpha --be)" $(( ${out[(I)*fakebroken --alpha --beta*]} ))

complete_line 1 'fakesub run --' 6 "zstyle ':zhc:*' denylist fakedanger 'fakesub run'"
[[ ! -e $tmp/RAN_SUB ]]; check "denylisted subcommand ('fakesub run') is not run" $(( ! $? ))

complete_line 1 'fakesub --gl'
check "top level options of a command with subcommands" $(( ${out[(I)*fakesub --global*]} ))

complete_line 1 'fakesub build --'
check "subcommand: 'fakesub build --' reads 'fakesub build --help'" $(( ${out[(I)*fakesub build --release*]} ))

complete_line 1 'fakesub run fast --'
check "nested subcommand: 'fakesub run fast --'" $(( ${out[(I)*fakesub run fast --turbo*]} ))

complete_line 1 'fakesub notlisted --gl'
check "word not listed as a subcommand is an ordinary argument" $(( ${out[(I)*fakesub notlisted --global*]} ))

complete_line 1 'fakesub build --' 6 "zstyle ':zhc:*' subcommands no"
check "subcommands no: top level help is used" $(( ${out[(I)*fakesub build --global*]} && ! ${out[(I)*release*]} ))

complete_line 1 './plain.sh --pl'
[[ ! -e $tmp/RAN_PLAIN ]]; check "shell script with no sign of --help handling is not run" $(( ! $? ))

complete_line 1 './plain.py --pl'
[[ ! -e $tmp/RAN_PLAINPY ]]; check "script by path with no sign of --help handling is not run" $(( ! $? ))

complete_line 1 './plain.sh --pl' 6 "zstyle ':zhc:*' script-check no"
check "script-check no: such a script is run" $(( ${out[(I)*plain.sh --plain*]} ))

complete_line 1 './manage.sh deploy --'
[[ ! -e $tmp/RAN_DEPLOY && ${out[(I)*manage.sh deploy --quiet*]} -gt 0 ]]
check "shell script subcommand is not run (top level help used)" $(( ! $? ))

complete_line 1 './app.py serve --p'
check "argparse subcommand by path: './app.py serve --p'" $(( ${out[(I)*app.py serve --port*]} ))

# Asking before the first run (ask yes; the other tests turn it off)
ask="zstyle ':zhc:*' ask yes"; zterm=xterm   # xterm: zle draws the question line
decisions=$tmp/.config/zsh-help-complete/decisions
complete_line 1 'fakeask ' 4 "$ask"
[[ ! -e $tmp/RAN_ASK && ${out[(I)*zsh-help-complete:*]} -eq 0 ]]
check "ask: a non-option word never asks and doesn't run an unknown program" $(( ! $? ))

complete_line 1 n 4 "$ask" 'fakeask --as'
[[ ! -e $tmp/RAN_ASK && ${out[(I)*zsh-help-complete: run ?fakeask --help?*]} -gt 0 ]]
check "ask: the user is asked; 'n' does not run the program" $(( ! $? ))

complete_line 1 y 4 "$ask" 'fakeask --as'
check "ask: 'y' runs it and remembers the answer" $(( ${out[(I)*fakeask --asked*]} && ${#${(M)${(f)"$(<$decisions)"}:#allow*fakeask}} ))

complete_line 1 'fakeask --as' 4 "$ask"
check "ask: an allowed program is not asked about again" $(( ${out[(I)*fakeask --asked*]} && ! ${out[(I)*zsh-help-complete:*]} ))

command mv -f $tmp/fakeask.v2 $tmp/bin/fakeask
complete_line 1 o 4 "$ask" 'fakeask --as'
check "ask: changed program is asked about again (CHANGED); 'o' runs it once" $(( ${out[(I)*fakeask CHANGED since you allowed it*]} && ${out[(I)*fakeask --asked*]} ))

command rm -f $tmp/RAN_ASK
complete_line 1 v 4 "$ask" 'fakeask --as'
[[ ! -e $tmp/RAN_ASK && ${out[(I)*CHANGED*]} -gt 0 && -n ${(M)${(f)"$(<$decisions)"}:#deny*fakeask} ]]
check "ask: 'once' is not kept; 'v' (never) is" $(( ! $? ))

complete_line 1 'fakeask --as' 4 "$ask"
[[ ! -e $tmp/RAN_ASK && ${out[(I)*zsh-help-complete:*]} -eq 0 ]]
check "ask: a denied program is neither run nor asked about" $(( ! $? ))

complete_line 1 'fakeask --as' 4 "$ask; zhc allow fakeask"
check "ask: zhc allow allows it" $(( ${out[(I)*fakeask --asked*]} && ! ${out[(I)*zsh-help-complete: run*]} ))

zterm=
# Option values
complete_line 1 'fakevals --env '
check "values: argparse choices are offered (--env {staging,production})" $(( ${out[(I)*staging*]} && ${out[(I)*production*]} ))
complete_line 1 'fakevals --'
check "values: argparse choices don't spoil the option list (no ',production}')" $(( ${out[(I)*--env*target environment*]} && ! ${out[(I)*production\}*]} ))
complete_line 1 'fakevals --env=st'
check "values: --env=st completes to --env=staging" $(( ${out[(I)*fakevals --env=staging*]} ))
complete_line 1 'fakevals --color al'
check "values: clap [possible values: ...] are offered" $(( ${out[(I)*fakevals --color always*]} ))
complete_line 1 'fakevals --outdir ad'
check "values: DIR completes directories only" $(( ${out[(I)*fakevals --outdir adir/*]} ))
complete_line 1 'fakevals --config file_'
check "values: FILE completes files" $(( ${out[(I)*fakevals --config file_one.txt*]} ))
complete_line 1 'fakevals --tag v1 --dr'
check "values: an option's value is skipped (--tag v1 --dr)" $(( ${out[(I)*fakevals --tag v1 --dry-run*]} ))
complete_line 1 'fakevals --namespace ns --dr'
check "values: Go style lowercase type (--namespace string)" $(( ${out[(I)*fakevals --namespace ns --dry-run*]} ))

# Sandbox: read-only, no network (bubblewrap on Linux, sandbox-exec on macOS)
if bwrap --ro-bind / / --dev /dev --proc /proc --unshare-net true 2>/dev/null \
   || sandbox-exec -p '(version 1)(allow default)' true 2>/dev/null; then
  complete_line 1 'fakebox --bo' 6 "zstyle -d ':zhc:*' sandbox"
  [[ ! -e $tmp/WROTE && ${out[(I)*fakebox --boxed*]} -gt 0 ]]
  check "sandbox (default): help is read, but the program can't write files" $(( ! $? ))
  complete_line 1 'fakebox --bo' 6 "zstyle ':zhc:*' cache no"
  [[ -e $tmp/WROTE && ${out[(I)*fakebox --boxed*]} -gt 0 ]]
  check "sandbox: without it the same program writes (test sanity)" $(( ! $? ))
else
  # No sandbox here (BSDs, Windows, or a container without namespaces): by
  # default the program must then not run at all. CI sets
  # ZHC_REQUIRE_SANDBOX where bwrap/sandbox-exec should work, so a broken
  # sandbox fails there instead of quietly taking this branch.
  check "a working sandbox (ZHC_REQUIRE_SANDBOX is set)" $(( ! ${ZHC_REQUIRE_SANDBOX:-0} ))
  command rm -f $tmp/WROTE
  complete_line 1 'fakebox --bo' 6 "zstyle -d ':zhc:*' sandbox"
  [[ ! -e $tmp/WROTE && ${out[(I)*fakebox --boxed*]} -eq 0 && ${out[(I)*no working sandbox*]} -gt 0 ]]
  check "sandbox (default) on a system without one: nothing is run, and it says why" $(( ! $? ))
  complete_line 1 'fakebox --bo' 6 "zstyle ':zhc:*' cache no"
  [[ -e $tmp/WROTE && ${out[(I)*fakebox --boxed*]} -gt 0 ]]
  check "sandbox no: the program runs (and writes) there" $(( ! $? ))
fi
command rm -f $tmp/WROTE
complete_line 1 'fakebox --bo' 6 "zstyle -d ':zhc:*' sandbox; _zhc_sandbox_prefix=( - )"
[[ ! -e $tmp/WROTE && ${out[(I)*fakebox --boxed*]} -eq 0 && ${out[(I)*no working sandbox*]} -gt 0 ]]
check "sandbox (default) unavailable: nothing is run, and it says why" $(( ! $? ))

complete_line 1 'fakevals --mode '
check "values: commander (choices: ...) over two lines, without default" $(( ${out[(I)*careful*]} && ${out[(I)*fast*]} && ! ${out[(I)*default*fast*fast*]} ))
complete_line 1 'fakevals --mode ca'
check "values: --mode ca completes to careful" $(( ${out[(I)*fakevals --mode careful*]} ))

# Man pages: read first, without running the program or asking
if MANPATH=$tmp/man man 1 fakeman 2>/dev/null | grep -q from; then
  man="export MANPATH=$tmp/man; zstyle ':zhc:*' ask yes"; zterm=xterm
  complete_line 1 'fakeman --from' 6 "$man"
  [[ ! -e $tmp/RAN_MAN && ${out[(I)*fakeman --from-man*]} -gt 0 && ${out[(I)*zsh-help-complete:*]} -eq 0 ]]
  check "man: options come from the man page; nothing is run or asked" $(( ! $? ))
  complete_line 1 'fakeman sub --' 6 "$man"
  [[ ! -e $tmp/RAN_MAN && ${out[(I)*fakeman sub --sub-opt*]} -gt 0 ]]
  check "man: a subcommand's own man page (fakeman-sub)" $(( ! $? ))
  complete_line 1 'fakeman ' 6 "$man"
  [[ ! -e $tmp/RAN_MAN && ${out[(I)*sub*the subcommand*]} -gt 0 ]]
  check "man: subcommand names from the COMMANDS section, without asking" $(( ! $? ))
  complete_line 1 'fakeman --from-man a' 6 "$man"
  check "man: SYNOPSIS names a DIR: arguments complete directories only" $(( ${out[(I)*adir*]} && ! ${out[(I)*adfile*]} ))
  complete_line 1 'fakeman --level 1 --fr' 6 "$man"
  check "man: an option's value in the man page (--level LEVEL) is skipped" $(( ${out[(I)*fakeman --level 1 --from-man*]} ))
  complete_line 1 'fakeman sub --' 6 "export MANPATH=$tmp/man; zstyle -d ':zhc:*' man"
  [[ ! -e $tmp/RAN_MAN && ${out[(I)*fakeman sub --sub-opt*]} -gt 0 ]]
  check "default (man only): man pages work (also for subcommands)" $(( ! $? ))
  [[ $(head -1 $tmp/.cache/zsh-help-complete/man%fakeman-sub 2>/dev/null) == m3\|*fakeman-sub.1\|* ]]
  check "man: the parsed page is kept in a file, keyed by the man page file" $(( ! $? ))
  command rm -f $tmp/.cache/zsh-help-complete/man%fakeman
  znotab=1 complete_line 1 'fakeman ' 6 "export MANPATH=$tmp/man; zstyle -d ':zhc:*' man"
  for i in {1..30}; do [[ -e $tmp/.cache/zsh-help-complete/man%fakeman ]] && break; sleep 0.1; done
  [[ -e $tmp/.cache/zsh-help-complete/man%fakeman && ! -e $tmp/RAN_MAN ]]
  check "prefetch: typing 'fakeman ' reads its man page in the background (before any Tab)" $(( ! $? ))
  print -r -- "  --from-cache   only in the cache file" >> $tmp/.cache/zsh-help-complete/man%fakeman-sub
  complete_line 1 'fakeman sub --from' 6 "export MANPATH=$tmp/man; zstyle -d ':zhc:*' man"
  check "man: a new shell uses the file instead of rendering the page" $(( ${out[(I)*fakeman sub --from-cache*]} ))
  zterm=
  complete_line 1 'fakeman --from' 6 "export MANPATH=$tmp/man; zstyle ':zhc:*' man no"
  [[ -e $tmp/RAN_MAN && ${out[(I)*fakeman --from-help*]} -gt 0 ]]
  check "man no: the help output is used instead" $(( ! $? ))
else
  print "skip - man page tests (man can't render a page here):"
  MANPATH=$tmp/man man 1 fakeman 2>&1 | head -5 | sed 's/^/    /'
fi

# Subcommand names
complete_line 1 'fakesub '
check "names: 'fakesub <Tab>' lists subcommands with descriptions" $(( ${out[(I)*build*compile it*]} && ${out[(I)*deploy*deploy it*]} ))
complete_line 1 'fakesub bu'
check "names: 'fakesub bu' completes to build" $(( ${out[(I)*fakesub build*]} ))
complete_line 1 'fakesub up'
check "names: 'update|upgrade' style entries" $(( ${out[(I)*fakesub update*]} ))
complete_line 1 'fakesub mo'
check "names: a wrapped description line is not a subcommand" $(( ! ${out[(I)*fakesub more*]} ))
complete_line 1 'fakesub run '
check "names: nested ('fakesub run <Tab>' lists fast)" $(( ${out[(I)*run quickly*]} ))
complete_line 1 './app.py '
check "names: argparse subcommands (./app.py <Tab>)" $(( ${out[(I)*serve*start the server*]} ))

complete_line 1 'fakebroken --col'
check "GNU style --color[=WHEN] is kept" $(( ${out[(I)*fakebroken --color*]} ))

complete_line 1 './localtool --ba'
check "executable given by path (./localtool) is completed" $(( ${out[(I)*localtool --basic*]} ))

complete_line 1 './localtool --adv'
check "only --help is tried by default (-hh is not run)" $(( ! ${out[(I)*localtool --advanced*]} ))

complete_line 1 './localtool --adv' 6 "zstyle ':zhc:cmd:localtool' help-options --help -hh"
check "help-options: the flag listing the most options wins (-hh)" $(( ${out[(I)*localtool --advanced*]} ))

complete_line 1 './localtool --ba' 6 "zstyle ':zhc:*' allow-paths no"
check "allow-paths no: executable given by path is not run" $(( ! ${out[(I)*localtool --basic*]} ))

complete_line 1 'fakemv --backup --' 6 "source $tmp/comp.zsh"
check "own completion finds nothing: options read from help (fakemv --backup --)" $(( ${out[(I)*fakemv --backup --verbose*]} ))

complete_line 1 'fakemv --backup --' 6 "source $tmp/comp.zsh; zstyle ':zhc:*' fallback no"
check "fallback no: own completion is left alone" $(( ! ${out[(I)*fakemv --backup --verbose*]} ))

complete_line 1 'fakegood --' 6 "source $tmp/comp.zsh"
[[ ! -e $tmp/RAN_GOOD && ${out[(I)*fakegood --good*]} -gt 0 ]]
check "working own completion is used, command is not run" $(( ! $? ))

if [[ -x /bin/mv || -x /usr/bin/mv ]] && mv --help 2>/dev/null | grep -q -- '--backup\['; then
  complete_line 1 'mv --backup --verb'
  check "real mv: --backup --verb completes to --verbose" $(( ${out[(I)*mv --backup --verbose*]} ))
fi

# Same session: complete, "update" the tool, complete again (no restart)
complete_line 1 $'\x15'"command mv -f $tmp/fakever.v2 $tmp/bin/fakever"$'\n'"fakever --n" 6 "" "fakever --o"
check "updated tool: new options without restarting the shell" $(( ${out[(I)*fakever --old-opt*]} && ${out[(I)*fakever --new-opt*]} ))

runs() { local -a l; [[ -r $tmp/count ]] && l=( ${(f)"$(<$tmp/count)"} ); print $#l }
complete_line 1 'fakecount --cou'; first=$(runs)
cachefiles() { reply=( $tmp/.cache/zsh-help-complete/*$1(N) ); print $#reply }
check "help output is kept in a file under ~/.cache" $(( first > 0 && $(cachefiles fakecount) ))
complete_line 1 'fakecount --cou'
check "new shell reads options from the file, command not run again" $(( $(runs) == first && ${out[(I)*fakecount --counted*]} ))
complete_line 1 'fakecount --cou' 6 "zstyle ':zhc:*' cache no"
check "cache no: command is run again" $(( $(runs) > first && ${out[(I)*fakecount --counted*]} ))
n=$(runs)
complete_line 1 'fakecount --cou' 6 "zstyle ':zhc:*' cache no; zstyle -d ':zhc:*' man"
check "default (man only): a command without a man page is never run" $(( $(runs) == n && ! ${out[(I)*fakecount --counted*]} ))
check "default (man only): the list says there is no man page and how to read --help" $(( ${out[(I)*no man page or fish completion for fakecount*]} ))

# zhc explain: says where options come from, runs nothing
explain() {
  env -i HOME=$tmp PATH=$tpath MANPATH=$tmp/man zsh -fc "
    autoload -U compinit; compinit -u -d $tmp/zcd-explain
    source $root/zsh-help-complete.plugin.zsh
    zstyle ':zhc:*' denylist fakedanger; $1
    zhc explain $2" 2>&1
}
n=$(runs)
out=( "${(@f)$(explain '' fakecount)}" )
check "explain: no man page, man only: nothing, and how to read --help" $(( ${out[(I)result:*man only*]} && ${out[(I)*man yes*]} ))
out=( "${(@f)$(explain "zstyle ':zhc:*' man yes; zstyle ':zhc:*' sandbox no" fakecount)}" )
check "explain: man yes: --help would run, asking first" $(( ${out[(I)answer:*asked*]} && ${out[(I)result:*fakecount --help*]} ))
check "explain: runs nothing" $(( $(runs) == n ))
out=( "${(@f)$(explain '' fakedanger)}" )
check "explain: denylist" $(( ${out[(I)result:*denylist*]} ))
out=( "${(@f)$(explain "zstyle ':zhc:*' man yes" $tmp/files/plain.sh)}" )
check "explain: script check" $(( ${out[(I)result:*script check*]} ))
if MANPATH=$tmp/man man 1 fakeman 2>/dev/null | grep -q from; then
  out=( "${(@f)$(explain '' 'fakeman sub')}" )
  check "explain: a subcommand's man page" $(( ${out[(I)source:*man page fakeman-sub*--sub-opt*]} && ${out[(I)result:*man page*]} ))
fi

complete_line 1 'fakebroken file_'
check "non-option word falls back to file completion" $(( ${out[(I)*file_one.txt*]} ))

complete_line 1 'fakehang --' 5
check "hanging --help times out, shell does not freeze" $(( ! ${out[(I)*--never*]} ))
check "timed-out result is not kept in a file" $(( ! $(cachefiles fakehang) ))

complete_line 1 'fakecorner --'
check "corner cases: -e ENV, --env ENV / -f FILE, --file=FILE / -o FILE --output=FILE" $(( ${out[(I)*--env*]} && ${out[(I)*--file*]} && ${out[(I)*--output*]} ))
check "corner cases: --shout / --no-shout, a second long name, color codes" $(( ${out[(I)*--no-shout*]} && ${out[(I)*--alias*]} && ${out[(I)*--colored*]} ))
complete_line 1 'fakecorner --env x --fi'
check "corner cases: the short option's value form still marks --env as taking one" $(( ${out[(I)*fakecorner --env x --file*]} ))

# fish completion files: read when there is no man page; nothing is run
fish="zstyle -d ':zhc:*' man; zstyle ':zhc:*' fish-dirs $tmp/fish"
complete_line 1 'fakefish --' 6 "$fish"
[[ ! -e $tmp/RAN_FISH && $out == *--verbose* && $out == *--format* && $out == *--output* ]]
check "fish: options from tool.fish, without running the tool" $(( ! $? ))
complete_line 1 'fakefish --format ' 6 "$fish"
check "fish: values (-a 'json yaml')" $(( ${out[(I)*json*]} && ${out[(I)*yaml*]} ))
complete_line 1 'fakefish ' 6 "$fish"
check "fish: subcommand names with descriptions" $(( ${out[(I)*build*Build it*]} && ${out[(I)*deploy*Deploy it*]} ))
complete_line 1 'fakefish build --rel' 6 "$fish"
check "fish: a subcommand's options (__fish_seen_subcommand_from)" $(( ${out[(I)*fakefish build --release*]} ))
complete_line 1 'fakefish -o ad' 6 "$fish"
check "fish: a short option that takes a file (-s o -r)" $(( ${out[(I)*adfile*]} ))
complete_line 1 'fakefish --' 6 "$fish; zstyle ':zhc:*' fish no"
[[ ! -e $tmp/RAN_FISH && $out != *--verbose* ]]
check "fish no: the file is not read (and nothing is run)" $(( ! $? ))

# Real help output of common tools (tests/corpus): each runs as zc-<tool>
# (a name without a man page or completion of its own)
for f in $root/tests/corpus/*.txt; do
  print -r -- "#!/bin/sh"$'\n'"# handles --help"$'\n'"cat '$f'" > $tmp/bin/zc-${f:t:r}
  chmod +x $tmp/bin/zc-${f:t:r}
done
typeset -a corpus=( "${(@f)$(<$root/tests/corpus/expect)}" )
for l in $corpus; do
  [[ $l == \#* || $l != *\|*\|* ]] && continue
  tool=${${l%%|*}//[[:space:]]/}
  # "tool (5.9)": only on zsh 5.9 and later (older zsh gets no values for
  # "--opt[=ARG]", see _zhc_run)
  if [[ $tool == *\(5.9\) ]]; then
    (( zsh59 )) || continue
    tool=${tool%\(5.9\)}
  fi
  typed=${${${${l#*|}%%|*}##[[:space:]]#}%%[[:space:]]#}
  want=${${l##*|}##[[:space:]]#}
  complete_line 1 "zc-$tool $typed"
  ok=1
  for w in ${=want}; do
    if [[ $w == !* ]]; then [[ $out == *${w#!}* ]] && ok=0
    else [[ $out == *$w* ]] || ok=0
    fi
  done
  check "corpus: $tool $typed -> $want" $ok
done

# A tool's own completion, "tool help sub", usage placeholders
complete_line 1 'fakegen --gen-'
check "a tool that prints its own completion is pointed out" $(( ${out[(I)*fakegen can print its own zsh completion*]} ))
complete_line 1 'fakegen build --via' 6 "zstyle ':zhc:cmd:fakegen' subcommand-help help"
check "subcommand-help help: 'fakegen help build' is read" $(( ${out[(I)*--via-help-sub*]} && ! ${out[(I)*--via-sub-help*]} ))
complete_line 1 'fakegen --gen-opt a'
check "usage names a DIR: arguments complete directories only" $(( ${out[(I)*adir*]} && ! ${out[(I)*adfile*]} ))
out=$(env -i HOME=$tmp PATH=$tpath zsh -fc "autoload -U compinit; compinit -u -d $tmp/zcd-inst
  source $root/zsh-help-complete.plugin.zsh; zstyle ':zhc:*' sandbox no; zhc install-completion fakegen" 2>&1)
[[ $(head -1 $tmp/.local/share/zsh-help-complete/completions/_fakegen 2>/dev/null) == '#compdef fakegen' ]]
check "install-completion: the tool's script is kept" $(( ! $? ))
complete_line 1 'fakegen --from'
check "install-completion: a new shell uses it" $(( ${out[(I)*fakegen --from-own*]} ))

# Two names in one ("--[no-]color", "--cache/--no-cache"), options that may
# be repeated, and zhc generate / doctor / cache
cat > $tmp/bin/fakerep <<'X'
#!/bin/sh
# handles --help
cat <<H
Usage: fakerep [options] DIR
  --[no-]color          colorize
  --cache/--no-cache    use the cache
  -v, --verbose         more output; can be repeated
  -I, --include=DIR     add DIR (may be given more than once)
  --name=NAME           the name
  --format=FMT          output format: one of json, yaml
H
X
chmod +x $tmp/bin/fakerep
complete_line 1 'fakerep --no-c'
check "--[no-]color and --cache/--no-cache: both names" $(( ${out[(I)*--no-color*]} && ${out[(I)*--no-cache*]} && ! ${out[(I)*cache/--no*]} ))
complete_line 1 'fakerep --include x --inc'
check "repeatable: --include is offered again after use" $(( ${out[(I)*fakerep --include x --include*]} ))
complete_line 1 'fakerep -v --verb'
check "repeatable: --verbose after -v" $(( ${out[(I)*fakerep -v --verbose*]} ))
complete_line 1 'fakerep --name x --na'
check "not repeatable: --name is not offered again" $(( ! ${out[(I)*fakerep --name x --name*]} ))
zcmd() {
  env -i HOME=$tmp PATH=$tpath MANPATH=$tmp/man zsh -fc "
    autoload -U compinit; compinit -u -d $tmp/zcd-zcmd
    source $root/zsh-help-complete.plugin.zsh; $1" 2>&1
}
n=$(runs)
out=$(zcmd "zhc generate --print fakerep")
check "generate: default (man only): nothing for a tool without a man page, nothing run" $(( $(runs) == n && ${#out} > 0 ))
[[ $out == *"man yes"* && $out != *_arguments* ]]; check "generate: says how to read --help" $(( ! $? ))
out=$(zcmd "zstyle ':zhc:*' man yes; zstyle ':zhc:*' sandbox no; zhc generate --print fakerep")
[[ $out == '#compdef fakerep'* && $out == *"'*--include=[add DIR"*":dir:_files -/'"* \
   && $out == *"'(--color --no-color)--no-color[colorize]'"* && $out == *"'--format=[output format"*":fmt:(json yaml)'"* \
   && $out == *"'*-v[more output"* && $out == *"'(--cache --no-cache)--cache[use the cache]'"* ]]
check "generate --print: specs with values, repeats and alternatives" $(( ! $? ))
print -r -- "$out" > $tmp/gen.zsh; zsh -n $tmp/gen.zsh
check "generate: the file is valid zsh" $(( ! $? ))
out=$(zcmd "zstyle ':zhc:*' man yes; zstyle ':zhc:*' sandbox no; zhc generate fakerep")
gf=$tmp/.local/share/zsh-help-complete/completions/_fakerep
complete_line 1 'fakerep --format=' 6 "zstyle ':zhc:*' man no"
check "generate: a new shell uses the generated completion" $(( ${out[(I)*json*yaml*]} && $(grep -c '^#compdef fakerep' $gf 2>/dev/null) ))
command rm -f $gf
out=$(zcmd "zhc generate --print fakeman")
[[ $out == '#compdef fakeman'* && $out == *"source: man page fakeman"* ]]; r=$?
(( mantests )) && check "generate: from the man page, without man yes" $(( ! r ))
# A translated man page (Turkish section names), and a Turkish locale,
# where (#i) would not match "DIR" against "dir"
printf '#!/bin/sh\ntouch %s/RAN_TR\n' $tmp > $tmp/bin/faketr; chmod +x $tmp/bin/faketr
cat > $tmp/man/man1/faketr.1 <<'X'
.TH FAKETR 1
.SH AD
faketr \- deneme
.SH SÖZDİZİMİ
\fBfaketr\fR [\fISEÇENEK\fR]... \fIDIR\fR
.SH SEÇENEKLER
.TP
\fB\-a\fR, \fB\-\-ayrinti\fR
daha çok çıktı
.SH KOMUTLAR
.TP
.B kur
kurar
X
if (( mantests )); then
  trl=
  # (a UTF-8 locale is needed for "SÖZDİZİMİ"; Turkish if there is one)
  for l in tr_TR.UTF-8 tr_TR.utf8 C.UTF-8 C.utf8 en_US.UTF-8; do
    [[ $(LC_ALL=$l locale charmap 2>/dev/null) == UTF-8 ]] && { trl=$l; break }
  done
  complete_line 1 'faketr ' 6 "export MANPATH=$tmp/man${trl:+ LANG=$trl}; zstyle -d ':zhc:*' man"
  check "translated man page: KOMUTLAR lists subcommands" $(( ${out[(I)*kur*kurar*]} ))
  complete_line 1 'faketr --ayrinti a' 6 "export MANPATH=$tmp/man${trl:+ LANG=$trl}; zstyle -d ':zhc:*' man"
  if [[ -n $trl ]]; then
    [[ ! -e $tmp/RAN_TR ]] && (( ${out[(I)*adir*]} && ! ${out[(I)*adfile*]} ))
    check "translated man page: SÖZDİZİMİ names a DIR (in $trl)" $(( ! $? ))
  else
    print "skip - translated man page SYNOPSIS (no UTF-8 locale)"
  fi
fi

# Man page COMMANDS entries: a long name with the description on the next
# line, a name as wide as the tag column with it one space after
cat > $tmp/man/man1/fakecmds.1 <<'X'
.TH FAKECMDS 1
.SH NAME
fakecmds \- test
.SH COMMANDS
.TP
.B run
run it
.TP
.B rollback-everything
go back
.TP
.B status
show state
X
printf '#!/bin/sh\ntouch %s/RAN_CMDS\n' $tmp > $tmp/bin/fakecmds; chmod +x $tmp/bin/fakecmds
cat > $tmp/man/man1/fakecmds-run.1 <<'X'
.TH FAKECMDS-RUN 1
.SH NAME
fakecmds-run \- run it
.SH OPTIONS
.TP
\fB\-\-fast\fR
do it quickly
X
if (( mantests )); then
  complete_line 1 'fakecmds ' 6 "export MANPATH=$tmp/man; zstyle -d ':zhc:*' man"
  check "man COMMANDS: a description on the next line, and one space after the name" \
    $(( ${out[(I)*run*run it*]} && ${out[(I)*rollback-everything*go back*]} && ${out[(I)*status*show state*]} ))
  out=$(zcmd "zhc generate --print fakecmds")
  print -r -- "$out" > $tmp/gen2.zsh; zsh -n $tmp/gen2.zsh; r=$?
  [[ $r == 0 && $out == *"(run)"* && $out == *"'--fast[do it quickly]'"* && $out == *"'status:show state'"* && ! -e $tmp/RAN_CMDS ]]
  r=$?
  check "generate: subcommands with their own man page get their options" $(( ! r ))
  (( r )) && { print "--- man 1 fakecmds-run here:"; MANPATH=$tmp/man man 1 fakecmds-run 2>&1 | cat -A | head -15; print --- }
fi

# Values and arguments named HOST, USER, PORT ...; arguments by position
cat > $tmp/bin/fakekinds <<'X'
#!/bin/sh
# handles --help
cat <<H
Usage: fakekinds [OPTION]... FILE DIR
  --host=HOST     the server
  --user=USER     who
H
X
chmod +x $tmp/bin/fakekinds
# (known names via zstyle: /etc/hosts and the users differ between systems)
kinds="zstyle ':completion:*' hosts zzhost.example; zstyle ':completion:*' users zzuser"
complete_line 1 'fakekinds --host zzh' 6 "$kinds"
check "values: HOST completes host names" $(( ${out[(I)*fakekinds --host zzhost.example*]} ))
complete_line 1 'fakekinds --user zzu' 6 "$kinds"
check "values: USER completes user names" $(( ${out[(I)*fakekinds --user zzuser*]} ))
complete_line 1 'fakekinds ad'
check "arguments by position: the first (FILE) completes files" $(( ${out[(I)*adfile*]} ))
complete_line 1 'fakekinds adfile.txt a'
check "arguments by position: the second (DIR) completes directories only" $(( ${out[(I)*fakekinds adfile.txt adir/*]} ))

# The zhc command's own completion
complete_line 1 'zhc gen'
check "zhc completion: actions" $(( ${out[(I)*zhc generate*]} ))
complete_line 1 'zhc cache pr'
check "zhc completion: cache actions" $(( ${out[(I)*zhc cache prune*]} ))

# zhc cache prune: entries of commands or man pages that are gone
cd_=$tmp/.cache/zsh-help-complete; mkdir -p $cd_
print -r -- "v2|$tmp/bin/fakekinds|x" > $cd_/keep
print -r -- "v2|$tmp/bin/nosuchtool|x" > $cd_/gone
print -r -- "m1|$tmp/man/man1/fakeman.1|x" > $cd_/oldformat
out=$(zcmd "zhc cache prune")
[[ -e $cd_/keep && ! -e $cd_/gone && ! -e $cd_/oldformat && $out == *"removed 2 of"* ]]
check "cache prune: removes entries of gone commands and the old format, keeps the rest" $(( ! $? ))

out=$(zcmd "zhc doctor")
[[ $out == *"zsh: "*$ZSH_VERSION* && $out == *"man: "*only* && $out == *"sandbox:"* && $out == *"fish:"* && $out == *"cache:"* ]]
check "doctor: shows zsh, man mode, sandbox, fish, cache" $(( ! $? ))
[[ $out == *"conflicts:    none"* ]]
check "doctor: no conflicts with the plugin alone" $(( ! $? ))
out=$(zcmd "source $root/zsh-help-complete.plugin.zsh; compdef _gnu_generic zzgnu; zstyle ':completion:*' completer _complete _approximate; zhc doctor")
[[ $out == *"conflicts:    3 "* && $out == *"loaded 2 times"* && $out == *"compdef -d zzgnu"* \
   && $out == *"completer _complete _zhc_fallback _approximate"* ]]
check "doctor: points out a second load, _gnu_generic commands and a completer list without _zhc_fallback" $(( ! $? ))
zcmd "compdef _gnu_generic zzgnu; _zhc_fix_add gnu zzgnu; _zhc_fix_add completer" >/dev/null
out=$(zcmd "compdef _gnu_generic zzgnu; zstyle ':completion:*' completer _complete _approximate; _zhc_fixes_hook
  print -r -- \"gnu=\${_comps[zzgnu]:-none}\"; zstyle -L ':completion:\\*' completer; zhc fixes clear")
[[ $out == *"gnu=none"* && $out == *"_complete _zhc_fallback _approximate"* && ! -e $tmp/.config/zsh-help-complete/fixes ]]
check "fixes: conflicts turned off with zhc doctor stay off in new shells; zhc fixes clear undoes them" $(( ! $? ))
mkdir -p $tmp/.cache/zsh-help-complete; touch $tmp/.cache/zsh-help-complete/man%zzcached
out=$(zcmd "zhc cache list")
check "cache list: lists the cached commands" $(( ${#${(M)out:#*zzcached*}} ))
out=$(zcmd "zhc; print rc=\$?")
[[ $out == *"usage: zhc"* && $out == *"rc=2"* && $out != *"shift count"* ]]
check "zhc alone: the usage, no error" $(( ! $? ))
out=$(zcmd "zhc stats")
[[ $out == *"cache:        $tmp/.cache/zsh-help-complete"* && $out == *"man pages:    "<1->* \
   && $out == *"size:         "<1->" KB"* && $out == *"answers:      "<->" allowed, "<->" denied"* && $out == *"this shell:"* ]]
check "stats: cache counts and size, answers, this shell" $(( ! $? ))
# The shell histories: zsh (extended), bash (with timestamps) and fish
print -rl -- ': 1700000000:0;fakeman --from-man' ': 1700000001:0;sudo fakeman sub' 'FOO=1 fakeenv' > $tmp/.zsh_history
print -rl -- '#1700000000' 'fakeman' 'env A=b fakeenv -x' 'time fakeman' > $tmp/.bash_history
mkdir -p $tmp/.local/share/fish
print -rl -- '- cmd: fakeman --level 2' '  when: 1700000000' '- cmd: zzunknown' > $tmp/.local/share/fish/fish_history
out=$(zcmd '_zhc_history_cmds; print -r -- "${(j: :)reply}"')
check "history: commands of zsh, bash and fish histories, most used first" $(( ${#${(M)out:#fakeman fakeenv zzunknown}} ))
# Read again when the files changed, looked at once a minute at most
out=$(zcmd '_zhc_history_load; print -r -- "${+_zhc_hist_cmds[zznewcmd]}"
  print -r -- ": 9:0;zznewcmd -x" >> $HOME/.zsh_history
  _zhc_history_load; print -r -- "${+_zhc_hist_cmds[zznewcmd]}"
  (( _zhc_hist_checked -= 60 )); _zhc_history_load; print -r -- "${+_zhc_hist_cmds[zznewcmd]}"')
check "history: read again when it changed, but not within a minute" $(( ${#${(M)out:#0?0?1}} ))
command rm -f $tmp/.cache/zsh-help-complete/man%fakeman* $tmp/RAN_MAN
if (( mantests )); then
  out=$(zcmd "zhc warm 5")
  [[ $out == *"warm: "<1->" of the "<1->* && -e $tmp/.cache/zsh-help-complete/man%fakeman.specs && ! -e $tmp/RAN_MAN ]]
  check "warm: the man pages of the commands used most are read and parsed; nothing is run" $(( ! $? ))
  # warm-on-start: before the first prompt, in the background, once a day
  command rm -f $tmp/.cache/zsh-help-complete/man%fakeman* $tmp/.cache/zsh-help-complete/.warm
  znotab=1 complete_line 1 'true' 6 "export MANPATH=$tmp/man; zstyle -d ':zhc:*' man; zstyle ':zhc:' warm-on-start 5; add-zsh-hook precmd _zhc_warm_hook"
  for i in {1..50}; do [[ -e $tmp/.cache/zsh-help-complete/man%fakeman.specs ]] && break; sleep 0.1; done
  [[ -e $tmp/.cache/zsh-help-complete/man%fakeman.specs && -e $tmp/.cache/zsh-help-complete/.warm && ! -e $tmp/RAN_MAN ]]
  check "warm-on-start: the commands used most are read in the background before the first prompt" $(( ! $? ))
  command rm -f $tmp/.cache/zsh-help-complete/man%fakeman*(N)
  znotab=1 complete_line 1 'true' 6 "export MANPATH=$tmp/man; zstyle -d ':zhc:*' man; zstyle ':zhc:' warm-on-start 5; add-zsh-hook precmd _zhc_warm_hook"
  sleep 1
  g=( $tmp/.cache/zsh-help-complete/man%fakeman*(N) )
  check "warm-on-start: not again the same day" $(( ! $#g ))
fi
out=$(zcmd "zhc cache clear")
check "cache clear: removes the cache" $(( ! $(ls $tmp/.cache/zsh-help-complete 2>/dev/null | wc -l) ))

# What a value is, from the start of the option's description when its
# name says nothing; not for a value named like a number
cat > $tmp/bin/fakekind <<'X'
#!/bin/sh
# handles --help
cat <<H
Usage: fakekind [options]
  --cache STRING        Directory to keep downloads in
  --max-filesize SIZE   Maximum file size
  --note TEXT           A note on the user who ran it
H
X
chmod +x $tmp/bin/fakekind
complete_line 1 'fakekind --cache a'
check "value kinds: 'Directory to keep ...' completes directories" $(( ${out[(I)*fakekind --cache adir/*]} ))
out=$(zcmd "zstyle ':zhc:*' man yes; zstyle ':zhc:*' ask no; zstyle ':zhc:*' sandbox no; zhc generate --print fakekind")
[[ $out == *--cache=*_files\ -/* && $out == *--max-filesize=*:size:\ * && $out != *--max-filesize=*_files* \
   && $out == *--note=*:text:\ * && $out != *--note=*_users* ]]
check "value kinds: SIZE (Maximum file size) isn't a file, a later mention of a user isn't users" $(( ! $? ))
# The values given to an option before (shell history) come first
print -rl -- ': 1:0;fakekind --cache /opt/dl' ': 2:0;fakekind --cache /opt/dl' ': 3:0;fakekind --cache=/srv/x' > $tmp/.zsh_history
complete_line 1 'fakekind --cache '
i=${#${out%%/opt/dl*}} j=${#${out%%/srv/x*}}
check "history values: --cache <Tab> offers /opt/dl (twice) then /srv/x" $(( ${out[(I)*/opt/dl*]} && ${out[(I)*/srv/x*]} && i < j ))
complete_line 1 'fakekind --cache ' 6 "zstyle ':zhc:*' history-values no"
check "history-values no: not offered" $(( ! ${out[(I)*/opt/dl*]} ))
command rm -f $tmp/.zsh_history

# Options that exclude each other: the names of one option, --X / --no-X,
# and what a description says
cat > $tmp/bin/fakeexcl <<'X'
#!/bin/sh
# handles --help
cat <<H
Usage: fakeexcl [options]
  -v, --verbose   explain what is done
  --color         colorize the output
  --no-color      don't colorize the output
  --fast          go fast; cannot be used with --safe
  --safe          be safe
H
X
chmod +x $tmp/bin/fakeexcl
complete_line 1 'fakeexcl --verb'
check "exclusions: --verbose alone completes" $(( ${out[(I)*fakeexcl --verbose*]} ))
complete_line 1 'fakeexcl -v --verb'
check "exclusions: after -v, --verbose (its other name) isn't offered" $(( ! ${out[(I)*fakeexcl -v --verbose*]} ))
complete_line 1 'fakeexcl --color --no-c'
check "exclusions: after --color, --no-color isn't offered" $(( ! ${out[(I)*fakeexcl --color --no-color*]} ))
complete_line 1 'fakeexcl --safe --fa'
check "exclusions: 'cannot be used with --safe' works both ways" $(( ! ${out[(I)*fakeexcl --safe --fast*]} ))
complete_line 1 'fakeexcl --fa'
check "exclusions: without --safe, --fast completes" $(( ${out[(I)*fakeexcl --fast*]} ))
# zstyle option-groups yes: the heading an option is under, in front of
# its description
cat > $tmp/bin/fakegrp <<'X'
#!/bin/sh
# handles --help
cat <<H
Usage: fakegrp [options]

Output options:
  --json            print JSON
  --color WHEN      colorize the output
Network options:
  --proxy URL       use this proxy
H
X
chmod +x $tmp/bin/fakegrp
complete_line 1 'fakegrp --' 6 "zstyle ':zhc:*' option-groups yes"
check "option-groups: (Output) and (Network) before the descriptions" \
  $(( ${out[(I)*\(Output\) print JSON*]} && ${out[(I)*\(Output\) colorize*]} && ${out[(I)*\(Network\) use this proxy*]} ))
complete_line 1 'fakegrp --'
check "without option-groups the descriptions are as they are" $(( ${out[(I)*-- print JSON*]} && ! ${out[(I)*\(Output\)*]} ))

# Deprecated and obsolete options are left out
cat > $tmp/bin/fakedep <<'X'
#!/bin/sh
# handles --help
cat <<H
Usage: fakedep [options]
  --old             the old way (deprecated)
  --legacy MODE     Obsolete. Use --new.
  --new             This replaces the deprecated --old
  --keep            keep it
H
X
chmod +x $tmp/bin/fakedep
complete_line 1 'fakedep --'
check "deprecated: (deprecated) and Obsolete. are left out; 'replaces the deprecated' isn't" \
  $(( ${out[(I)*--new*]} && ${out[(I)*--keep*]} && ! ${out[(I)*--legacy*]} && ! ${out[(I)*the old way*]} ))
complete_line 1 'fakedep --' 6 "zstyle ':zhc:*' deprecated show"
check "deprecated show: they are offered" $(( ${out[(I)*the old way*]} && ${out[(I)*--legacy*]} ))
if (( mantests )); then
  cat > $tmp/man/man1/fakekindm.1 <<'X'
.TH FAKEKINDM 1
.SH NAME
fakekindm \- test program
.SH OPTIONS
.TP
\fB\-\-cache\fR \fISTRING\fR
Directory to keep downloads in
.TP
\fB\-\-old\fR
the old way (deprecated)
X
  print -r -- '#!/bin/sh' > $tmp/bin/fakekindm; chmod +x $tmp/bin/fakekindm
  out=$(zcmd "zhc explain fakekindm")
  [[ $out == *"values:      from the description: --cache (directories)"* && $out == *"left out:    --old (deprecated"* ]]
  check "explain: value kinds read from descriptions, and the deprecated options left out" $(( ! $? ))
fi
complete_line 1 'fakedep --' 6 "zstyle ':zhc:*' ignore '--kee*'"
check "ignore: options matching the patterns aren't offered" $(( ${out[(I)*--new*]} && ! ${out[(I)*keep it*]} ))

# The options used most (shell history) come first, only real ones
print -rl -- ': 1:0;fakeexcl --fast' ': 2:0;fakeexcl --fast x' ': 3:0;fakeexcl --color' \
  ': 4:0;fakeexcl --fast=1' ': 5:0;fakeexcl --typo' > $tmp/.zsh_history
complete_line 1 'fakeexcl --'
i=${#${out%%--fast*}} j=${#${out%%--color*}} k=${#${out%%--no-color*}}
check "history options: --fast (3 times), then --color, first; not --typo" $(( i < j && j < k && ! ${out[(I)*--typo*]} ))
complete_line 1 'fakeexcl --' 6 "zstyle ':zhc:*' history-options no"
i=${#${out%%--fast*}} j=${#${out%%--color*}}
check "history-options no: in the usual order" $(( j < i ))
command rm -f $tmp/.zsh_history
complete_line 1 'fakeexcl --' 6 "zstyle ':zhc:*' max-desc 12"
check "max-desc 12: a long description is cut, with …" $(( ${out[(I)*go fast*ca…*]} && ! ${out[(I)*with --safe*]} ))
complete_line 1 'fakeexcl --'
check "without max-desc the whole description is shown" $(( ${out[(I)*cannot be used with --safe*]} ))

# tldr pages: options from a tldr client's cache, nothing run
cat > $tmp/bin/fakeldr <<X
#!/bin/sh
touch $tmp/RAN_TLDR; echo "  --from-help"
X
chmod +x $tmp/bin/fakeldr
mkdir -p $tmp/.cache/tealdeer/tldr-pages/pages.en/common
cat > $tmp/.cache/tealdeer/tldr-pages/pages.en/common/fakeldr.md <<'X'
# fakeldr

> A fake tool.

- [c]reate an archive:

`fakeldr {{[-c|--create]}} --file {{path/to/archive}}`

- Push it:

`fakeldr push --force`
X
cat > $tmp/.cache/tealdeer/tldr-pages/pages.en/common/fakeldr-push.md <<'X'
# fakeldr push

- Push even if behind:

`fakeldr push {{[-f|--force]}}`
X
nom="zstyle -d ':zhc:*' man"
complete_line 1 'fakeldr --cr' 6 "$nom"
[[ ! -e $tmp/RAN_TLDR && ${out[(I)*fakeldr --create*]} -gt 0 ]]
check "tldr: options from the tldr page; the tool isn't run" $(( ! $? ))
complete_line 1 'fakeldr -c --cr' 6 "$nom"
check "tldr: {{[-c|--create]}} gives both names (after -c, no --create)" $(( ! ${out[(I)*fakeldr -c --create*]} ))
complete_line 1 'fakeldr push --fo' 6 "$nom"
[[ ! -e $tmp/RAN_TLDR && ${out[(I)*fakeldr push --force*]} -gt 0 ]]
check "tldr: a subcommand's own page (fakeldr-push.md)" $(( ! $? ))
complete_line 1 'fakeldr --cr' 6 "$nom; zstyle ':zhc:*' tldr no"
check "tldr no: the page isn't read" $(( ! ${out[(I)*fakeldr --create*]} ))

if (( mantests )); then
  cat > $tmp/man/man1/fakeenv.1 <<'X'
.TH FAKEENV 1
.SH NAME
fakeenv \- test program
.SH OPTIONS
.TP
\fB\-\-quiet\fR
say less
.SH ENVIRONMENT
.TP
.B FAKEENV_HOME
where fakeenv keeps its files
.TP
.B FAKEENV_DEBUG
print debug output
.TP
.B FAKEENV_TRANSPORT
the shell used as the transport
.TP
.B FAKEENV_PROXY
a proxy to go through
X
  print -r -- "#!/bin/sh"$'\n'"touch $tmp/RAN_ENV" > $tmp/bin/fakeenv; chmod +x $tmp/bin/fakeenv
  envm="export MANPATH=$tmp/man; $nom"
  # Type the command, go back to the start of the line, type a name
  zterm=xterm complete_line 1 $' fakeenv\C-aFAKEENV_HO' 6 "$envm"
  check "environment: FAKEENV_HO<Tab> fakeenv completes FAKEENV_HOME= from the man page" $(( ${out[(I)*FAKEENV_HOME=*]} ))
  zterm=xterm complete_line 1 $' fakeenv\C-aFAKEENV_HO' 6 "$envm; zstyle ':zhc:*' environment no"
  check "environment no: variables aren't completed" $(( ! ${out[(I)*FAKEENV_HOME=*]} ))
  cat > $tmp/man/man1/fakeenv-sub.1 <<'X'
.TH FAKEENV-SUB 1
.SH NAME
fakeenv-sub \- a subcommand
.SH ENVIRONMENT
.TP
.B FAKEENV_SUBVAR
only for the subcommand
X
  zterm=xterm complete_line 1 $' fakeenv sub\C-aFAKEENV_SU' 6 "$envm"
  # (the end of the name: a terminal that redraws the line may split it)
  check "environment: a subcommand's man page (fakeenv sub: fakeenv-sub) adds its variables" $(( ${out[(I)*BVAR=*]} ))
  zterm=xterm complete_line 1 $' fakeenv other\C-aFAKEENV_SU' 6 "$envm"
  check "environment: a word without a man page of its own adds nothing" $(( ! ${out[(I)*BVAR*]} ))
  zterm=xterm complete_line 1 $' fakeenv\C-aFAKEENV_HOME=a' 6 "$envm"
  check "environment: FAKEENV_HOME=a<Tab> (where it keeps its files) completes directories only" $(( ${out[(I)*FAKEENV_HOME=adir/*]} ))
  print -r -- '#!/bin/sh' > $tmp/bin/zzenvcmd; chmod +x $tmp/bin/zzenvcmd
  zterm=xterm complete_line 1 $' fakeenv\C-aFAKEENV_TRANSPORT=zzenv' 6 "$envm"
  check "environment: a value described as 'the shell used' completes commands" $(( ${out[(I)*FAKEENV_TRANSPORT=zzenvcmd*]} ))
  zterm=xterm complete_line 1 $' fakeenv\C-aFAKEENV_PROXY=htt' 6 "$envm"
  check "environment: *_PROXY completes URLs (htt -> http, as of http/https)" $(( ${out[(I)*FAKEENV_PROXY=http*]} ))
  zterm=xterm complete_line 1 $' fakeenv\C-aFAKEENV_DEBUG=adf' 6 "$envm"
  check "environment: a value the description says nothing about completes files" $(( ${out[(I)*FAKEENV_DEBUG=adfile.txt*]} ))
  complete_line 1 'fakeenv --qu' 6 "$envm"
  for i in {1..30}; do [[ -e $tmp/.cache/zsh-help-complete/man%fakeenv.specs ]] && break; sleep 0.1; done
  [[ ${out[(I)*fakeenv --quiet*]} -gt 0 && $(head -1 $tmp/.cache/zsh-help-complete/man%fakeenv.specs 2>/dev/null) == s1\|* ]]
  check "specs: what is read from a man page is kept in <file>.specs" $(( ! $? ))
  complete_line 1 'fakeenv --qu' 6 "$envm"
  check "specs: a new shell completes from the .specs file" $(( ${out[(I)*fakeenv --quiet*]} ))
else
  print "skip - environment and .specs tests: man can't read the test's man pages"
fi
# zhc setup: answers by number (Enter keeps the current one), written as
# zstyle lines to the config file, read when the plugin is loaded
cfg=$tmp/.config/zsh-help-complete/config.zsh
# (all questions: man ask sandbox timeout denylist history-options
# history-values warm-on-start deprecated max-desc option-groups environment
# fish tldr cache)
out=$(print -l 2 2 '' '' 'zzbad' 2 '' 2 '' '' '' '' '' '' '' | zcmd "zhc setup")
[[ -r $cfg && "$(<$cfg)" == *"man yes"*"ask no"*"denylist zzbad"*"history-options 3"*"warm-on-start 20"* && "$(<$cfg)" != *sandbox* ]]
check "setup: the answers are written as zstyle lines (defaults left out)" $(( ! $? ))
out=$(zcmd 'zstyle -s ":zhc:cmd:x" man v; print -r -- "man=$v"')
check "setup: a new shell reads them" $(( ${#${(M)out:#*man=yes*}} ))
out=$(print -l '' '' '' '' '' '' '' '' '' '' '' '' '' '' '' | zcmd "zhc setup")
[[ $out == *"run their --help to read their options (sandboxed, asking first)  *"* && "$(<$cfg)" == *"man yes"*"denylist zzbad"*"warm-on-start 20"* ]]
check "setup: the current answers are marked and kept with Enter" $(( ! $? ))
# per command: (man ask sandbox timeout history-options history-values
# deprecated max-desc option-groups environment fish tldr cache)
out=$(print -l '' '' '' '' '' '' 2 '' '' '' '' '' '' | zcmd "zhc setup fakekind")
[[ "$(<$cfg)" == *":zhc:cmd:fakekind deprecated show"* && "$(<$cfg)" == *"man yes"* && $out != *"Read the man pages of the commands"* ]]
check "setup fakekind: its own lines, the others kept, no questions only for all" $(( ! $? ))
out=$(print -l 1 '' '' '' '' '' '' '' '' '' '' | zcmd "zhc setup")
[[ $out != *"Before running a program"* && "$(<$cfg)" != *"man yes"* && "$(<$cfg)" != *"ask no"* \
   && "$(<$cfg)" == *":zhc:cmd:fakekind deprecated show"* ]]
check "setup: with man only, ask and sandbox aren't asked (nor kept); per-command lines stay" $(( ! $? ))
zcmd "zhc setup reset" >/dev/null
[[ ! -e $cfg ]]; check "setup reset: removes the file" $(( ! $? ))
command rm -f $tmp/.config/zsh-help-complete/.setup-hint
hint() { env -i HOME=$tmp PATH=$tpath zsh -f -i -c "autoload -U compinit; compinit -u -d $tmp/zcd-hint; source $root/zsh-help-complete.plugin.zsh; _zhc_setup_hint" 2>&1 }
out=$(hint)
check "setup hint: shown once when there is no setup file" $(( ${#${(M)out:#*run \'zhc setup\' to choose*}} ))
out=$(hint)
check "setup hint: not again" $(( ! ${#${(M)out:#*zhc setup*}} ))

complete_line 1 'fakedanger --'
[[ -e $tmp/RAN ]]; check "denylisted command is not run with --help" $?

print "\n$pass passed, $fail failed"
(( fail == 0 ))
