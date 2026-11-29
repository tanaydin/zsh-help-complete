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
chmod +x $tmp/bin/* $tmp/files/localtool

pass=0 fail=0
# $1: load plugin (1/0)  $2: line to type  $3: seconds to wait  $4: extra setup
# -> puts the output in $out
complete_line() {
  zpty z "env -i HOME=$tmp PATH=$tmp/bin:/usr/bin:/bin TERM=dumb zsh -f -i"
  zpty -w z "PS1='> '; cd $tmp/files; autoload -U compinit; compinit -u -d $tmp/zcd"
  (( $1 )) && zpty -w z "source $root/zsh-help-complete.plugin.zsh; zstyle ':zhc:*' denylist fakedanger"
  (( $1 )) || zpty -w z "compdef _gnu_generic fakebroken"
  [[ -n $4 ]] && zpty -w z "$4"
  zpty -w z "print SETUP_DONE"
  local junk; zpty -r -t z junk '*SETUP_DONE*SETUP_DONE*' 
  zpty -w -n z "$2"$'\t'
  out=; local chunk deadline=$(( SECONDS + ${3:-6} ))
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

complete_line 1 'fakebroken file_'
check "non-option word falls back to file completion" $(( ${out[(I)*file_one.txt*]} ))

complete_line 1 'fakehang --' 5
check "hanging --help times out, shell does not freeze" $(( ! ${out[(I)*--never*]} ))

complete_line 1 'fakedanger --'
[[ -e $tmp/RAN ]]; check "denylisted command is not run with --help" $?

print "\n$pass passed, $fail failed"
(( fail == 0 ))
