#!/usr/bin/env zsh
# Tests Tab completion inside a real interactive zsh driven by zpty.
# Usage: zsh -f tests/run.zsh
emulate -L zsh
setopt extendedglob
zmodload zsh/zpty
root=${0:A:h:h}
tmp=$(mktemp -d); trap 'rm -rf $tmp; zpty -d z 2>/dev/null' EXIT
mkdir -p $tmp/bin $tmp/files; touch $tmp/files/file_one.txt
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
    print("Usage: fakesub [--global] <command>\n  --global       global option\nCommands:\n  build          compile it\n  run, r         run it")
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
# Scripts given by path, for the script check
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
# $1: load plugin (1/0)  $2: line to type  $3: seconds to wait  $4: extra setup
# $5: optional first step, typed and completed (output kept) before $2
# -> puts the output in $out
complete_line() {
  zpty z "env -i HOME=$tmp PATH=$tmp/bin:/usr/bin:/bin TERM=${zterm:-dumb} zsh -f -i"
  zpty -w z "PS1='> '; cd $tmp/files; autoload -U compinit; compinit -u -d $tmp/zcd"
  (( $1 )) && zpty -w z "source $root/zsh-help-complete.plugin.zsh; zstyle ':zhc:*' denylist fakedanger; zstyle ':zhc:*' ask no"
  (( $1 )) || zpty -w z "compdef _gnu_generic fakebroken"
  [[ -n $4 ]] && zpty -w z "$4"
  zpty -w z "print SETUP_DONE"
  local junk; zpty -r -t z junk '*SETUP_DONE*SETUP_DONE*' 
  out=; local chunk deadline
  if [[ -n $5 ]]; then
    zpty -w -n z "$5"$'\t'
    deadline=$(( SECONDS + 3 ))
    while (( SECONDS < deadline )); do zpty -r -t z chunk && out+=$chunk || sleep 0.2; done
  fi
  zpty -w -n z "$2"$'\t'
  deadline=$(( SECONDS + ${3:-6} ))
  while (( SECONDS < deadline )); do
    zpty -r -t z chunk && out+=$chunk || sleep 0.2
  done
  zpty -d z
  out=${out//$'\e'\[[0-9;?]#[a-zA-Z]/}
}
check() { # name, condition result
  if (( $2 )); then print "ok   - $1"; (( pass++ )); else print "FAIL - $1\n---\n$out\n---"; (( fail++ )); fi
}

complete_line 0 'fakebroken --al'
check "baseline: _gnu_generic errors on malformed help" $(( ${out[(I)*invalid option definition*]} ))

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

complete_line 1 'fakebroken file_'
check "non-option word falls back to file completion" $(( ${out[(I)*file_one.txt*]} ))

complete_line 1 'fakehang --' 5
check "hanging --help times out, shell does not freeze" $(( ! ${out[(I)*--never*]} ))
check "timed-out result is not kept in a file" $(( ! $(cachefiles fakehang) ))

complete_line 1 'fakedanger --'
[[ -e $tmp/RAN ]]; check "denylisted command is not run with --help" $?

print "\n$pass passed, $fail failed"
(( fail == 0 ))
