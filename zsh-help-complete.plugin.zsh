# zsh-help-complete
# For every command that has no completion definition of its own, pressing Tab
# on a word starting with `-` reads the command's man page and suggests its
# options. By default no program is ever run; with "man yes", commands
# without a man page are run with --help (after asking) instead. If nothing is suggested, it falls back to zsh's normal
# completion (_default: files, directories...).
#
# Commands may be in PATH or given as a path to an executable (./script.py).
#
# Settings (via zstyle, before or after sourcing). The context is
# ':zhc:cmd:<command name>', so ':zhc:*' applies to all and
# ':zhc:cmd:mytool' to one command:
#   zstyle ':zhc:*' timeout 5                 # seconds allowed per help call (default 5)
#   zstyle ':zhc:*' help-options --help       # help flags to try (default: only --help)
#   zstyle ':zhc:cmd:mytool' help-options --help -hh   # also try -hh for mytool
#   zstyle ':zhc:*' denylist rm dd mkfs shutdown   # never run with --help
#   zstyle ':zhc:*' denylist rm 'mytool deploy'    # entries may name a subcommand
#   zstyle ':zhc:*' subcommands no            # complete "tool sub --" from "tool --help", not "tool sub --help"
#   zstyle ':zhc:*' ignore '--foo*'           # option patterns to drop (default none)
#   zstyle ':zhc:*' allow-paths no            # never run executables given by path (./x)
#   zstyle ':zhc:*' script-check no           # run scripts even without signs of --help handling
#   zstyle ':zhc:*' fallback no               # don't step in when a command's own completion finds nothing
#   zstyle ':zhc:*' cache no                  # don't keep parsed help output in files
#   zstyle ':zhc:*' cache-dir ~/.cache/zsh-help-complete   # where they are kept (default)
#   zstyle ':zhc:*' man yes                   # man page first, else run the command's --help (default: only, never run)
#   zstyle ':zhc:*' man no                    # don't read man pages: always run --help
#   zstyle ':zhc:*' sandbox no                # run help outside the sandbox (default: read-only, no network, via bwrap / sandbox-exec)
#   zstyle ':zhc:*' ask no                    # don't ask before running a program the first time
#   zstyle ':zhc:*' decisions-file ~/.config/zsh-help-complete/decisions   # where answers are kept (default)
#   zstyle ':zhc:*' enabled no                # disable entirely
#
# The zhc command manages the answers: zhc allow|deny|forget <command>...,
# zhc list, zhc clear-cache.

(( $+functions[compdef] )) || { print -u2 "zsh-help-complete: compinit is required"; return 1 }

# Default denylist: commands that may ignore --help and actually do something
typeset -ga _zhc_default_denylist=(
  rm rmdir dd mkfs shred shutdown reboot poweroff halt init telinit
  kill killall pkill wipefs fdisk sfdisk parted mkswap swapoff swapon
)

# Help flags tried in turn; the output listing the most options wins. Only
# --help by default: -h means something else for some tools (host, halt...)
# and -help may be read as -h -e -l -p. Add -hh etc. per command with the
# help-options style for tools that show the full list only with those.
typeset -ga _zhc_default_help_options=( --help )

# Signs that a script parses its arguments with a library, which handles
# --help (also for subcommands) before doing anything. The last one is the
# wrapper pip writes for console_scripts entry points.
typeset -g _zhc_arg_libs='(argparse|optparse|click|typer|docopt|commander|yargs|minimist|meow|clap|OptionParser|Getopt::|-script\.pyw)'

# Wraps the help call: stdin closed, with a timeout, and with malformed lines
# removed before _arguments parses them. A line is dropped when an option is
# glued to a bracket that is not an optional "=value" (e.g. "--system-prompt[-file],"),
# because _arguments turns it into an invalid spec, or one that swallows the
# real option of the same name. GNU style "--color[=WHEN]" is kept.
# _arguments calls this once per command per session. The result is also kept
# in a file under cache-dir, so new shells don't run the command again; the
# file is used only while the executable and the settings are unchanged.
# Arguments: command [subcommand...] help-flag
_zhc_run() {
  _zhc_help "$@"
  print -r -- "$REPLY"
}

# Same as _zhc_run, but sets REPLY instead of printing (no subshell needed).
# Returns 1 when the program was not run (sandbox on but unavailable).
typeset -g _zhc_memo_key _zhc_memo_text
_zhc_help() {
  setopt localoptions extendedglob
  local t h out best st to key cf dir sb ctx=":zhc:cmd:${1:t}"
  local -i n max=-1 timedout=0
  local -a helps lines cached pre
  zstyle -s $ctx timeout t || t=5
  zstyle -a $ctx help-options helps || helps=( $_zhc_default_help_options )
  zstyle -s $ctx sandbox sb || sb=yes
  [[ $argv[-1] == --help ]] || helps=( $argv[-1] )
  argv[-1]=()

  _zhc_man_mode $ctx; local mm=$REPLY
  [[ $mm == no ]] || { _zhc_man "$@" && return 0 }
  [[ $mm == only ]] && { REPLY=; return 1 }

  _zhc_resolve $1; h=$REPLY
  _zhc_stamp $h
  key="v2|$h|$REPLY|$helps|$t|$sb|${argv[2,-1]}"
  # The same help is wanted twice per Tab (by _zhc_options and _arguments)
  [[ $key == $_zhc_memo_key ]] && { REPLY=$_zhc_memo_text; return 0 }

  if [[ -n $h ]] && zstyle -T $ctx cache; then
    zstyle -s $ctx cache-dir dir || dir=${XDG_CACHE_HOME:-$HOME/.cache}/zsh-help-complete
    dir=${~dir}
    cf=$dir/${h//\//%}
    (( $# > 1 )) && cf+="%%${${(j:%%:)argv[2,-1]}//\//%}"   # subcommands
    if [[ -r $cf ]]; then
      cached=( "${(@f)$(<$cf)}" )
      if [[ $cached[1] == $key ]]; then
        REPLY=${(F)cached[2,-1]}
        _zhc_memo_key=$key _zhc_memo_text=$REPLY
        return 0
      fi
    fi
  fi

  if [[ $sb == (yes|true|on|1) ]]; then
    _zhc_sandbox || { REPLY=; return 1 }
    pre=( $reply )
  fi
  # GNU timeout; on macOS it comes from Homebrew coreutils as gtimeout
  if (( $+commands[timeout] )); then to=timeout
  elif (( $+commands[gtimeout] )); then to=gtimeout
  fi
  for h in $helps; do
    if [[ -n $to ]]; then
      out=$($to -k 1 "$t" $pre "$@" $h </dev/null 2>&1); st=$?
    else
      out=$($pre "$@" $h </dev/null 2>&1); st=$?
    fi
    _zhc_clean "$out"; out=$REPLY
    lines=( ${(M)${(f)out}:#[[:space:]]#-*} ); n=$#lines
    (( n > max )) && { max=n; best=$out }
    (( st == 124 || st == 137 )) && { timedout=1; break }   # timed out: don't try the others
  done
  REPLY=$best
  (( timedout )) && return 0
  _zhc_memo_key=$key _zhc_memo_text=$REPLY
  # A timeout may be transient (cold start), so that result is not kept
  if [[ -n $cf ]] && command mkdir -p -m 700 $dir 2>/dev/null; then
    { print -r -- $key; print -r -- "$best" } >| $cf.$$ 2>/dev/null \
      && command mv -f $cf.$$ $cf 2>/dev/null
  fi
  return 0
}

# REPLY = help text ($1) made fit for _arguments:
# 1. drop lines that break _arguments (see above)
# 2. "--tag TAG", "--env {a,b}", "--color <WHEN>", "--name string" (Go)
#    -> "--tag=TAG" etc., so _arguments knows the option takes a value
# 3. "--env={a,b}" -> "--env={a|b}": _arguments splits help lines at
#    commas ("-h, --help"), which would cut the option in two
_zhc_clean() {
  REPLY=$(print -r -- "$1" | command sed -E \
    -e '/(^|[[:space:],])--?[[:alnum:]][[:alnum:]_-]*\[[^=]/d' \
    -e 's/(^|[[:space:],])(--[[:alnum:]][[:alnum:]_-]*) (\{[^}]*\}|<[^>]+>|[A-Z][A-Z0-9_-]*|[a-z][a-zA-Z0-9]*)([[:space:]][[:space:]]|,|$)/\1\2=\3\4/' \
    -e ':a' -e 's/(--[[:alnum:]][[:alnum:]_-]*=\{[^},]*),/\1|/' -e 'ta')
}

# REPLY = how man pages are used for zstyle context $1: only (the default:
# never run a program), yes (man page first, then the help output) or no
_zhc_man_mode() {
  local m
  zstyle -s $1 man m || m=only
  case $m in
    (no|false|off|0) REPLY=no ;;
    (yes|true|on|1) REPLY=yes ;;
    (*) REPLY=only ;;
  esac
}

# REPLY = the man page of a command, or of "cmd-sub" for its subcommand
# (git's convention: "git commit" -> git-commit), as plain text made fit for
# _arguments. Returns 1 if there is none or it lists no options. Reading a
# man page doesn't run the program. Commands given by path have none.
typeset -gA _zhc_man_cache
_zhc_man() {
  setopt localoptions extendedglob
  local page=$1 text
  REPLY=
  [[ -n $page && $page != */* ]] || return 1
  (( $# > 1 )) && page+=-${(j:-:)argv[2,-1]}
  if (( ! ${+_zhc_man_cache[$page]} )); then
    if (( $+commands[man] )); then
      text=$( { MANWIDTH=120 MANPAGER=cat PAGER=cat command man 1 $page \
                || MANWIDTH=120 MANPAGER=cat PAGER=cat command man 8 $page } 2>/dev/null </dev/null )
      (( $+commands[col] )) && text=$(print -r -- "$text" | command col -bx)
      text=${text//(‐|‑|−)/-}             # typographic hyphens -> "-"
      _zhc_clean "$text"; text=$REPLY
      # (not in (( )): it would join the lines before matching)
      local -a optlines=( ${(M)${(f)text}:#[[:space:]]#-*} )
      (( $#optlines )) || text=
    fi
    _zhc_man_cache[$page]=$text
  fi
  REPLY=${_zhc_man_cache[$page]}
  [[ -n $REPLY ]]
}

# reply = command prefix that runs a program read-only and without network:
# bubblewrap on Linux, sandbox-exec on macOS. Returns 1 if neither works
# (checked once per shell: bwrap fails where user namespaces are disabled).
typeset -ga _zhc_sandbox_prefix
_zhc_sandbox() {
  if (( ! $#_zhc_sandbox_prefix )); then
    local -a p
    if (( $+commands[bwrap] )); then
      p=( bwrap --ro-bind / / --dev /dev --proc /proc --unshare-net
          --die-with-parent --new-session -- )
    elif (( $+commands[sandbox-exec] )); then
      p=( sandbox-exec -p '(version 1)(allow default)(deny network*)(deny file-write*)(allow file-write* (literal "/dev/null") (literal "/dev/tty") (regex #"^/dev/fd/"))' )
    fi
    if (( $#p )) && $p true </dev/null >/dev/null 2>&1; then
      _zhc_sandbox_prefix=( $p )
    else
      _zhc_sandbox_prefix=( - )
    fi
  fi
  reply=( $_zhc_sandbox_prefix )
  [[ $reply != - ]]
}

# REPLY = absolute path of the executable a command word runs (symlinks resolved)
_zhc_resolve() {
  local f=$1
  REPLY=
  [[ $f == */* ]] || f=${commands[$f]}
  [[ -n $f && -f $f ]] && REPLY=${f:A}
}

# REPLY = a stamp that changes whenever the file is replaced or modified
_zhc_stamp() {
  local -A st
  zmodload -F zsh/stat b:zstat 2>/dev/null
  [[ -n $1 ]] && zstat -H st -- $1 2>/dev/null
  REPLY="$st[mtime]|$st[size]|$st[inode]"
}

# REPLY = how far the executable may be run to get help:
#   full  "cmd --help" and "cmd sub --help"
#   top   only "cmd --help" (scripts that dispatch subcommands by hand
#         would run the subcommand and ignore --help)
#   none  not at all (a script with no sign of handling --help would just
#         do its job: ./cleanup.sh --help cleans up)
# Compiled programs and installed (PATH) non-shell scripts get full; shell
# scripts at most top; scripts given by path need a sign of --help handling.
# $1: resolved file  $2: 1 if the command was given by path
typeset -gA _zhc_trust_cache
_zhc_trust() {
  setopt localoptions extendedglob
  local file=$1 stamp body first
  local -i bypath=$2
  REPLY=full
  [[ -n $file ]] || return
  _zhc_stamp $file; stamp="$REPLY|$bypath"
  if [[ ${_zhc_trust_cache[$file]%|*} == $stamp ]]; then
    REPLY=${_zhc_trust_cache[$file]##*|}; return
  fi
  REPLY=full
  zmodload -F zsh/system b:sysread 2>/dev/null
  { sysread -s 262144 body } < $file 2>/dev/null   # the first 256 KB is enough
  if [[ $body == '#!'* ]]; then
    first=${body%%$'\n'*}
    if [[ $first == (#i)*[/[:space:]](ba|da|k|a|z|fi|)sh([[:space:]]*|) ]]; then
      # shell script: argument handling is hand written
      if [[ $body == (#i)*(--help|usage|getopt)* || $body == *exec*'"$@"'* ]]; then
        REPLY=top
      else
        REPLY=none
      fi
    elif [[ $body == *${~_zhc_arg_libs}* ]]; then
      REPLY=full
    elif (( bypath )); then
      [[ $body == (#i)*(--help|usage)* ]] && REPLY=top || REPLY=none
    fi
  fi
  _zhc_trust_cache[$file]="$stamp|$REPLY"
}

# Asking before a program is run for the first time. Answers are kept in the
# decisions file, one per line: "allow<TAB>stamp<TAB>path" or
# "deny<TAB>-<TAB>path". An "allow" counts only while the file has the same
# stamp: if the program changed since, the user is asked again.
typeset -gA _zhc_session_ok _zhc_session_no

# REPLY = the decisions file
_zhc_decisions_file() {
  zstyle -s ':zhc:' decisions-file REPLY \
    || REPLY=${XDG_CONFIG_HOME:-$HOME/.config}/zsh-help-complete/decisions
  REPLY=${~REPLY}
}

# Records a decision for a file (action: allow, deny, or forget to remove it)
_zhc_record() {
  local action=$1 stamp=$2 file=$3 df line
  local -a keep
  _zhc_decisions_file; df=$REPLY
  if [[ -r $df ]]; then
    for line in "${(@f)$(<$df)}"; do
      [[ ${line##*$'\t'} == $file || -z $line ]] || keep+=( "$line" )
    done
  fi
  [[ $action == forget ]] || keep+=( "$action"$'\t'"$stamp"$'\t'"$file" )
  command mkdir -p -m 700 ${df:h} 2>/dev/null
  print -rl -- $keep >| $df.$$ && command mv -f $df.$$ $df
}

# Returns 0 when the program may be run. Asks the user the first time, and
# again when the program changed since it was allowed.
# $1: resolved file  $2: the command as typed  $3: zstyle context
# $4: 1 = don't ask, only say whether it was allowed before
_zhc_allowed() {
  local file=$1 show=$2 ctx=$3 stamp line df key msg
  local -i changed=0
  local -a f
  zstyle -T $ctx ask || return 0
  [[ -n $file ]] || return 1   # unknown program: never run without asking
  _zhc_stamp $file; stamp=$REPLY
  [[ ${_zhc_session_ok[$file]} == $stamp ]] && return 0
  (( ${+_zhc_session_no[$file]} )) && return 1
  _zhc_decisions_file; df=$REPLY
  if [[ -r $df ]]; then
    for line in "${(@f)$(<$df)}"; do
      f=( "${(@ps:\t:)line}" )
      [[ $f[3] == $file ]] || continue
      [[ $f[1] == deny ]] && return 1
      [[ $f[1] == allow && $f[2] == $stamp ]] && return 0
      changed=1
    done
  fi
  (( $4 )) && return 1
  show="\"$show --help\""
  [[ ${~2} == $file ]] || show+=" ($file)"
  if (( changed )); then
    msg="zsh-help-complete: $file CHANGED since you allowed it. Run $show to read its options?"
  else
    msg="zsh-help-complete: run $show to read its options?"
  fi
  zle -R "$msg  [y]es  [o]nce  [n]ot now  ne[v]er"
  read -k key || key=n
  zle -R ''
  case $key in
    [yY]) _zhc_record allow "$stamp" $file; return 0 ;;
    [oO]) _zhc_session_ok[$file]=$stamp; return 0 ;;
    [vV]) _zhc_record deny - $file; return 1 ;;
    *)    _zhc_session_no[$file]=1; return 1 ;;   # incl. a second Tab
  esac
}

# zhc allow|deny|forget <command>...  zhc list  zhc clear-cache
zhc() {
  local action=$1 c dir; shift
  case $action in
    allow|deny|forget)
      (( $# )) || { print -u2 "usage: zhc $action <command>..."; return 2 }
      for c; do
        _zhc_resolve ${~c}
        [[ -n $REPLY ]] || { print -u2 "zhc: $c: not found"; continue }
        local file=$REPLY
        _zhc_stamp $file
        [[ $action == allow ]] || REPLY=-
        _zhc_record $action "$REPLY" $file
        unset "_zhc_session_ok[$file]" "_zhc_session_no[$file]"
        print -r -- "$action: $file"
      done ;;
    list)
      _zhc_decisions_file
      [[ -r $REPLY ]] && print -rl -- ${${(f)"$(<$REPLY)"}/$'\t'*$'\t'/  } ;;
    clear-cache)
      zstyle -s ':zhc:' cache-dir dir || dir=${XDG_CACHE_HOME:-$HOME/.cache}/zsh-help-complete
      command rm -rf -- ${~dir} && print "removed ${~dir}" ;;
    *)
      print -u2 "usage: zhc allow|deny|forget <command>...  |  zhc list  |  zhc clear-cache"
      return 2 ;;
  esac
}

# reply = "name:description" for each subcommand a help text lists, in
# sections like "Commands:", "Available Commands:" or argparse's
# "positional arguments:" with a "{a,b}" line. _zhc_names = names and
# aliases ("run, r", "update|upgrade"). Only lines with the indentation of
# the first entry count, so wrapped descriptions are not taken as names.
typeset -ga _zhc_names
_zhc_commands() {
  setopt localoptions extendedglob
  local line ind
  local -i in=0
  reply=() _zhc_names=()
  for line in "${(@f)1}"; do
    if [[ $line == [^[:space:]]* ]]; then   # a header ends the section
      if [[ $line == (#i)(*command*|positional arguments):[[:space:]]# \
         || $line == [[:upper:][:space:]]#COMMANDS[[:upper:][:space:]]# ]]; then
        [[ $line == (#i)positional* ]] && in=2 || in=1
        ind=
      else
        in=0
      fi
      continue
    fi
    (( in )) || continue
    [[ $line == [[:space:]]##\{*\}* ]] && { in=1; continue }   # argparse "{a,b}"
    (( in == 1 )) || continue
    [[ $line =~ '^([[:space:]]+)([[:alnum:]][[:alnum:]_.:-]*)(((, ?|\|)[[:alnum:]][[:alnum:]_.:-]*)*)( [<[][^ ]*)*([[:space:]]{2,}(.*))?$' ]] || continue
    [[ -z $ind ]] && ind=$match[1]
    [[ $match[1] == $ind ]] || continue
    reply+=( "${match[2]//:/\\:}:${match[8]}" )
    _zhc_names+=( $match[2] ${(s:,:)${${match[3]//[[:space:]]/}//|/,}} )
  done
}

# Action for non-option words: right after the command (or subcommand) its
# subcommands, then files etc. zhc_cmds comes from _zhc_options.
_zhc_args() {
  local ret=1
  if (( CURRENT == 2 && $#zhc_cmds )); then
    _describe -t commands command zhc_cmds && ret=0
  fi
  _default && ret=0
  return ret
}

# REPLY = the help text for the command and subcommands $@: its man page if
# it has one, otherwise its help output. Only the latter runs the program,
# so only then the script check, the sandbox and the question apply (at most
# once per Tab). Uses _zhc_options' locals: cmd path_cmd ctx trust noask zhc_ok
_zhc_text() {
  _zhc_man_mode $ctx; local mm=$REPLY
  [[ $mm == no ]] || { _zhc_man $path_cmd "$@" && return 0 }
  [[ $mm == only ]] && return 1
  if (( zhc_ok == 0 )); then
    zhc_ok=-1
    if [[ $trust == none ]]; then
      :
    elif zstyle -T $ctx sandbox && ! _zhc_sandbox; then
      _message -r "zsh-help-complete: not running $cmd: no working sandbox (install bubblewrap, or zstyle ':zhc:*' sandbox no)"
    else
      _zhc_resolve $path_cmd
      _zhc_allowed "$REPLY" "$cmd" $ctx $noask && zhc_ok=1
    fi
  fi
  (( zhc_ok > 0 )) || return 1
  (( $# == 0 )) || [[ $trust == full ]] || return 1
  _zhc_help $path_cmd "$@" --help
}

# Completes the options of words[1] from its help output. Returns non-zero
# when the plugin does not apply (disabled, denylisted, not an option word...)
# or nothing was suggested.
_zhc_options() {
  setopt localoptions extendedglob
  local cmd=${words[1]} enabled allow_paths subcommands path_cmd w trust=full
  local ctx=":zhc:cmd:${cmd:t}"
  local -a deny ignore subs owords zhc_cmds vargs
  local -i i ocur ret noask zhc_ok

  zstyle -s $ctx enabled enabled || enabled=yes
  zstyle -a $ctx denylist deny || deny=( $_zhc_default_denylist )
  zstyle -a $ctx ignore ignore || ignore=()
  zstyle -s $ctx allow-paths allow_paths || allow_paths=yes
  zstyle -s $ctx subcommands subcommands || subcommands=yes
  path_cmd=${~cmd} 2>/dev/null

  [[ $enabled == (yes|true|on|1) && -n $cmd ]] || return 1
  # Only option words may ask; other words (subcommand names, values) use
  # the help only of programs allowed before, so "tool <Tab>" for a file
  # never asks
  [[ $PREFIX == -* ]] || noask=1
  (( ${deny[(Ie)${cmd:t}]} == 0 )) || return 1
  (( $+commands[$cmd] )) \
    || [[ $allow_paths == (yes|true|on|1) && $path_cmd == */* && -f $path_cmd && -x $path_cmd ]] \
    || return 1

  if zstyle -T $ctx script-check; then
    _zhc_resolve $path_cmd
    _zhc_trust "$REPLY" $(( ${#${(M)cmd:#*/*}} > 0 ))
    trust=$REPLY
  fi

  # Subcommands: words right after the command (up to 3 levels) that its
  # help output lists in a commands section (see _zhc_commands). Other
  # words are ordinary arguments.
  # Without full trust (shell scripts), a subcommand counts only if it has
  # its own man page: its help would have to be run.
  if [[ $subcommands == (yes|true|on|1) ]]; then
    for (( i = 2; i < CURRENT && $#subs < 3; i++ )); do
      w=${(Q)words[i]}
      [[ $w == [[:alnum:]][[:alnum:]_.:-]# ]] || break
      _zhc_text $subs || return 1
      _zhc_commands "$REPLY"
      (( ${_zhc_names[(Ie)$w]} )) || break
      # Without full trust, or with "man only", it needs its own man page
      _zhc_man_mode $ctx
      [[ $trust == full && $REPLY != only ]] \
        || { [[ $REPLY != no ]] && _zhc_man $path_cmd $subs $w } || break
      subs+=( $w )
      # A denylist entry may name a subcommand: 'mytool deploy'
      (( ${deny[(Ie)${cmd:t} ${(j: :)subs}]} == 0 )) || return 1
    done
  fi

  local -a iargs
  local p l o v
  for p in $ignore; do iargs+=( -i "$p" ); done

  # The help of the command (or subcommand) being completed: its subcommand
  # names, and the values its options take
  _zhc_text $subs || return 1
  if [[ $subcommands == (yes|true|on|1) ]]; then
    _zhc_commands "$REPLY"; zhc_cmds=( $reply )
  fi
  # One entry per option: its line plus the indented lines after it (the
  # description, where the choices may be)
  local -a ents vals
  local cur
  for l in "${(@f)REPLY}"; do
    if [[ $l == [[:space:]]#-* ]]; then
      [[ -n $cur ]] && ents+=( "$cur" ); cur=$l
    elif [[ -n $cur && $l == [[:space:]]##[^[:space:]]* ]]; then
      cur+=" ${l##[[:space:]]#}"
    else
      [[ -n $cur ]] && ents+=( "$cur" ); cur=
    fi
  done
  [[ -n $cur ]] && ents+=( "$cur" )
  for l in $ents; do
    [[ $l =~ '(--[[:alnum:]][[:alnum:]_-]*)=' ]] || continue   # takes a value
    o=$match[1]
    if [[ $l =~ '=\{([^}]*)\}' ]]; then                      # argparse {a,b}
      vals=( ${(s:|:)${match[1]//[[:space:]]/}} )
    elif [[ $l =~ '\[possible values: ([^]]*)\]' ]]; then    # clap
      vals=( ${(s:,:)${match[1]//[[:space:]]/}} )
    elif [[ $l =~ '\(choices: ([^)]*)\)' ]]; then            # commander
      v=${match[1]%%default:*}
      vals=( ${(Q)${(z)${v//,/ }}} )
    else
      continue
    fi
    (( $#vals )) && vargs+=( "$o=*:${o#--}:(${(j: :)${(@q)vals}})" )
  done

  # Complete as if "cmd sub" were the command: _call_program evals the help
  # call, so it runs "cmd sub --help", and _arguments keeps a separate cache
  # for it. words and CURRENT are restored afterwards for later completers.
  if (( $#subs )); then
    owords=( "${words[@]}" ); ocur=$CURRENT
    words=( "$words[1] ${(j: :)${(@q)subs}}" "${(@)words[$#subs+2,-1]}" )
    (( CURRENT -= $#subs ))
  fi
  _zhc_check_cache "$path_cmd${subs:+ ${(j: :)${(@q)subs}}}" "$ctx" "$ignore" "$path_cmd"
  # Non-option words: files etc. This spec must come before "--": after it,
  # "pattern:descr:action" would give every option a mandatory argument.
  # After "--": values of options with listed choices, then directories and
  # files for options whose value is named like DIR, FILE or PATH.
  _arguments -s '*:arg:_zhc_args' -- "${iargs[@]}" "${vargs[@]}" \
    '*=*(DIR|dir)*:directory:_files -/' '*=*(FILE|file|PATH|path)*:file:_files'
  ret=$?
  if (( $#subs )); then
    words=( "${owords[@]}" ); CURRENT=$ocur
  fi
  return ret
}

# _arguments keeps parsed options in $_args_cache_<command> for the whole
# session. Drop that cache when the executable changed (e.g. the tool was
# updated) or the settings that shape it changed, so the next Tab reads the
# help output again without restarting the shell.
typeset -gA _zhc_cache_keys
_zhc_check_cache() {
  local name=$1 ctx=$2 key t
  local -a helps
  [[ $name == [^/]*/* ]] && name="$PWD/$name"   # same naming as _arguments
  name="_args_cache_${name}"
  name=${name//[^a-zA-Z0-9_]/_}
  zstyle -a $ctx help-options helps || helps=( $_zhc_default_help_options )
  zstyle -s $ctx timeout t || t=5
  _zhc_resolve $4; _zhc_stamp $REPLY
  key="$REPLY|$helps|$t|$3"
  if [[ ${_zhc_cache_keys[$name]} != $key ]]; then
    unset $name 2>/dev/null
    _zhc_cache_keys[$name]=$key
  fi
}

# Commands without a completion of their own (the -default- context).
_zhc_default() {
  _zhc_options && return 0
  _default "$@"
}

# Completer run after _complete: when a command's own completion suggested
# nothing for an option word (e.g. zsh 5.9's _mv declares "--backup=" as
# taking a separate argument, so "mv --backup --<Tab>" finds nothing), the
# options are read from its help output instead.
_zhc_fallback() {
  local fallback
  zstyle -s ":zhc:cmd:${words[1]:t}" fallback fallback || fallback=yes
  [[ $fallback == (yes|true|on|1) && $PREFIX == -* ]] || return 1
  (( compstate[nmatches] == 0 )) || return 1
  # -default- commands were already tried by _zhc_default
  [[ -n ${_comps[${words[1]}]} && ${_comps[${words[1]}]} != _zhc_default ]] || return 1
  local curcontext=${curcontext/:[^:]#:/:zhc-fallback:}
  _zhc_options
}

# _arguments runs --help through _call_program with the "options" tag; a
# command style starting with '-' is prepended to the original command.
zstyle ':completion:*:*:*:options' command '-_zhc_run'

compdef _zhc_default -default-

# Insert _zhc_fallback right after _complete in the completer list (the
# default list is "_complete _ignored"). A completer style set after this
# plugin is loaded replaces it; add _zhc_fallback there yourself.
() {
  local -a c
  zstyle -g c ':completion:*' completer || c=( _complete _ignored )
  (( ${c[(Ie)_zhc_fallback]} )) && return
  local -i i=${c[(Ie)_complete]}
  (( i )) || return
  c[i]=( _complete _zhc_fallback )
  zstyle ':completion:*' completer $c
}
