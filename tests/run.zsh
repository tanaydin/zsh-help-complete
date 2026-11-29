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
sleep 30; echo "  --never"
X
cat > $tmp/bin/fakedanger <<X
#!/bin/sh
touch $tmp/RAN; echo "  --danger"
X
cat > $tmp/files/localtool <<'X'
#!/bin/sh
echo "  --basic                 basic option"
[ "$1" = -hh ] && echo "  --advanced              advanced option"
X
cat > $tmp/bin/fakemv <<'X'
#!/bin/sh
echo "      --backup[=CONTROL]       make a backup"
echo "  -v, --verbose                explain what is being done"
X
cat > $tmp/bin/fakegood <<X
#!/bin/sh
touch $tmp/RAN_GOOD; echo "  --from-help"
X
# Own completions: fakemv copies the bug in zsh 5.9's _mv ("--backup=" takes a
# separate argument, so "--backup --" finds nothing); fakegood works.
cat > $tmp/comp.zsh <<'X'
_fakemv() { _arguments '--backup=[make a backup]: : _values "backup type" none simple' '--verbose[explain]' }
compdef _fakemv fakemv
compdef '_arguments "--good[own completion]"' fakegood
X
printf '#!/bin/sh\necho "  --old-opt   old option"\n' > $tmp/bin/fakever
printf '#!/bin/sh\necho "  --new-opt   new option"\n' > $tmp/fakever.v2
cat > $tmp/bin/fakecount <<X
#!/bin/sh
echo run >> $tmp/count; echo "  --counted   counted option"
X
chmod +x $tmp/bin/* $tmp/files/localtool $tmp/fakever.v2

pass=0 fail=0
# $1: load plugin (1/0)  $2: line to type  $3: seconds to wait  $4: extra setup
# $5: optional first step, typed and completed (output kept) before $2
# -> puts the output in $out
complete_line() {
  zpty z "env -i HOME=$tmp PATH=$tmp/bin:/usr/bin:/bin TERM=dumb zsh -f -i"
  zpty -w z "PS1='> '; cd $tmp/files; autoload -U compinit; compinit -u -d $tmp/zcd"
  (( $1 )) && zpty -w z "source $root/zsh-help-complete.plugin.zsh; zstyle ':zhc:*' denylist fakedanger"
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

complete_line 1 'fakebroken --col'
check "GNU style --color[=WHEN] is kept" $(( ${out[(I)*fakebroken --color*]} ))

complete_line 1 './localtool --ba'
check "executable given by path (./localtool) is completed" $(( ${out[(I)*localtool --basic*]} ))

complete_line 1 './localtool --adv'
check "help flag listing the most options wins (-hh over --help)" $(( ${out[(I)*localtool --advanced*]} ))

complete_line 1 './localtool --adv' 6 "zstyle ':zhc:cmd:localtool' help-options --help"
check "help-options style limits the flags tried" $(( ! ${out[(I)*localtool --advanced*]} ))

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

runs() { [[ -r $tmp/count ]] && print ${#${(f)"$(<$tmp/count)"}} || print 0 }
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
