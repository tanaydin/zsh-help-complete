# zsh-help-complete
# For every command that has no completion definition of its own, pressing Tab
# on a word starting with `-` reads the command's man page and suggests its
# options. By default no program is ever run; with "man yes", commands
# without a man page are run with --help (after asking) instead. If nothing is suggested, it falls back to zsh's normal
# completion (_default: files, directories...).
#
# Commands may be in PATH or given as a path to an executable (./script.py).
#
# Settings: zhc setup asks about the main ones and keeps the answers in
# ~/.config/zsh-help-complete/config.zsh. All of them via zstyle, before or after sourcing. The context is
# ':zhc:cmd:<command name>', so ':zhc:*' applies to all and
# ':zhc:cmd:mytool' to one command:
#   zstyle ':zhc:*' timeout 5                 # seconds allowed per help call (default 5)
#   zstyle ':zhc:*' help-options --help       # help flags to try (default: only --help)
#   zstyle ':zhc:cmd:mytool' help-options --help -hh   # also try -hh for mytool
#   zstyle ':zhc:*' denylist rm dd mkfs shutdown   # never run with --help
#   zstyle ':zhc:*' denylist rm 'mytool deploy'    # entries may name a subcommand
#   zstyle ':zhc:*' subcommands no            # complete "tool sub --" from "tool --help", not "tool sub --help"
#   zstyle ':zhc:cmd:go' subcommand-help help # subcommand help is "go help build", not "go build --help"
#   zstyle ':zhc:*' ignore '--foo*'           # option patterns to drop (default none)
#   zstyle ':zhc:*' allow-paths no            # never run executables given by path (./x)
#   zstyle ':zhc:*' script-check no           # run scripts even without signs of --help handling
#   zstyle ':zhc:*' fallback no               # don't step in when a command's own completion finds nothing
#   zstyle ':zhc:*' cache no                  # don't keep parsed help output and man pages in files
#   zstyle ':zhc:*' cache-dir ~/.cache/zsh-help-complete   # where they are kept (default)
#   zstyle ':zhc:*' max-desc 80                 # cut long descriptions (first sentence, 80 characters)
#   zstyle ':zhc:*' option-groups yes           # put the heading an option is under before its description
#   zstyle ':zhc:' history-files ~/.zsh_history   # what zhc warm reads (default: zsh, bash, fish)
#   zstyle ':zhc:*' history-options no          # don't put the options used most first (default: 5)
#   zstyle ':zhc:*' history-values no           # don't offer the values given to an option before first
#   zstyle ':zhc:' warm-on-start 20           # zhc warm 20 in the background, once a day (default: off)
#   zstyle ':zhc:*' deprecated show            # offer deprecated and obsolete options too (default: hide)
#   zstyle ':zhc:' setup-hint no              # don't point out zhc setup (once, without a setup file)
#   zstyle ':zhc:*' man yes                   # man page first, else run the command's --help (default: only, never run)
#   zstyle ':zhc:*' man no                    # don't read man pages: always run --help
#   zstyle ':zhc:*' fish no                   # don't read fish completion files (read after man pages)
#   zstyle ':zhc:*' fish-dirs ~/.config/fish/completions   # where to look for tool.fish
#   zstyle ':zhc:*' tldr no                   # don't read tldr pages (read after fish files)
#   zstyle ':zhc:*' tldr-dirs ~/tldr/pages/common   # where to look for tool.md
#   zstyle ':zhc:*' sandbox no                # run help outside the sandbox (default: read-only, no network, via bwrap / sandbox-exec)
#   zstyle ':zhc:*' ask no                    # don't ask before running a program the first time
#   zstyle ':zhc:*' decisions-file ~/.config/zsh-help-complete/decisions   # where answers are kept (default)
#   zstyle ':zhc:*' prefetch no               # don't read a command's man page in the background as you type it
#   zstyle ':zhc:*' environment no            # don't complete its environment variables before a command (NAME<Tab> cmd)
#   zstyle ':zhc:*' suggest-completion no     # don't point out "tool completion zsh"
#   zstyle ':zhc:*' enabled no                # disable entirely
#
# The zhc command manages the answers: zhc allow|deny|forget <command>...,
# zhc list, zhc cache [list|prune|clear], zhc install-completion <command>,
# zhc generate [--print] <command>. zhc explain <command> [subcommand...]
# shows where its options come from and why (it runs nothing); zhc doctor
# shows what the plugin can use here, and other completion settings that work
# against it, offering to turn them off (zhc fixes [list|clear]).

(( $+functions[compdef] )) || { print -u2 "zsh-help-complete: compinit is required"; return 1 }

# The settings zhc setup wrote (zstyle lines), read first: zstyle lines in
# ~/.zshrc after the plugin is loaded still win
[[ -r ${XDG_CONFIG_HOME:-$HOME/.config}/zsh-help-complete/config.zsh ]] \
  && source ${XDG_CONFIG_HOME:-$HOME/.config}/zsh-help-complete/config.zsh

# Where the plugin was loaded from, each time (zhc doctor points out a second
# copy, or the same one loaded twice)
typeset -ga _zhc_sources
_zhc_sources+=( ${${(%):-%x}:A} )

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
  setopt localoptions extendedglob
  _zhc_help "$@"
  # zsh before 5.9 turns "--backup[=CONTROL]" into an option that must take
  # a value, also from the next word, so "mv --backup --<Tab>" would take
  # "--" as that value and offer nothing. There it is a plain option.
  (( _zhc_old_arguments )) \
    && REPLY=${REPLY//(#b)(--[[:alnum:]][[:alnum:]_-]#)\[=[^[:space:],]#/$match[1]}
  zstyle -t ":zhc:cmd:${${1%% *}:t}" option-groups && _zhc_option_groups "$REPLY"
  print -r -- "$REPLY"
}
autoload -Uz is-at-least
is-at-least 5.9 && typeset -gi _zhc_old_arguments=0 || typeset -gi _zhc_old_arguments=1

# _zhc_tid names the text last set in REPLY by _zhc_man, _zhc_fish or
# _zhc_help, briefly: the same name always stands for the same text, so
# what is read from a text can be kept under it (a long man page takes
# milliseconds just to copy or compare). Empty: the text has no name.
# _zhc_tfile and _zhc_tkey: the cache file the text is kept in and its key
# (its first line), when it is kept in one: what is read from the text is
# kept next to it, for new shells (see _zhc_specs_load).
typeset -g _zhc_tid _zhc_tfile _zhc_tkey

# Same as _zhc_run, but sets REPLY instead of printing (no subshell needed).
# Returns 1 when the program was not run (sandbox on but unavailable).
# _zhc_memo_gen counts the texts put in _zhc_memo_text (it names them);
# _zhc_memo_file is the cache file that holds it, if any.
typeset -g _zhc_memo_key _zhc_memo_text _zhc_memo_file
typeset -gi _zhc_memo_gen
_zhc_help() {
  setopt localoptions extendedglob
  local t h out best st to key cf dir sb subhelp ctx=":zhc:cmd:${1:t}"
  local -i n max=-1 timedout=0
  local -a helps lines cached pre run
  _zhc_tid= _zhc_tfile= _zhc_tkey=
  zstyle -s $ctx timeout t || t=5
  zstyle -a $ctx help-options helps || helps=( $_zhc_default_help_options )
  zstyle -s $ctx sandbox sb || sb=yes
  [[ $argv[-1] == --help ]] || helps=( $argv[-1] )
  argv[-1]=()

  _zhc_man_mode $ctx; local mm=$REPLY
  _zhc_static "$@" && return 0
  [[ $mm == only ]] && { REPLY=; return 1 }

  _zhc_resolve $1; h=$REPLY
  _zhc_stamp $h
  # "tool help sub" instead of "tool sub --help" (zstyle subcommand-help help)
  run=( "$@" )
  if (( $# > 1 )) && zstyle -s $ctx subcommand-help subhelp; then
    run=( $1 ${=subhelp} "${(@)argv[2,-1]}" ) helps=( '' )
  fi
  key="v2|$h|$REPLY|$helps|$t|$sb|$subhelp|${argv[2,-1]}"
  # The same help is wanted twice per Tab (by _zhc_options and _arguments)
  if [[ $key == $_zhc_memo_key ]]; then
    REPLY=$_zhc_memo_text _zhc_tid=help\|$_zhc_memo_gen
    [[ -n $_zhc_memo_file ]] && _zhc_tfile=$_zhc_memo_file _zhc_tkey=$key
    return 0
  fi

  if [[ -n $h ]] && zstyle -T $ctx cache; then
    zstyle -s $ctx cache-dir dir || dir=${XDG_CACHE_HOME:-$HOME/.cache}/zsh-help-complete
    dir=${~dir}
    cf=$dir/${h//\//%}
    (( $# > 1 )) && cf+="%%${${(j:%%:)argv[2,-1]}//\//%}"   # subcommands
    if [[ -r $cf ]]; then
      cached=( "${(@f)$(<$cf)}" )
      if [[ $cached[1] == $key ]]; then
        REPLY=${(F)cached[2,-1]}
        _zhc_memo_key=$key _zhc_memo_text=$REPLY _zhc_tid=help\|$(( ++_zhc_memo_gen ))
        _zhc_memo_file=$cf _zhc_tfile=$cf _zhc_tkey=$key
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
  for h in "${helps[@]}"; do
    if [[ -n $to ]]; then
      out=$($to -k 1 "$t" $pre $run $h </dev/null 2>&1); st=$?
    else
      out=$($pre $run $h </dev/null 2>&1); st=$?
    fi
    _zhc_clean "$out"; out=$REPLY
    lines=( ${(M)${(f)out}:#[[:space:]]#-*} ); n=$#lines
    (( n > max )) && { max=n; best=$out }
    (( st == 124 || st == 137 )) && { timedout=1; break }   # timed out: don't try the others
  done
  REPLY=$best
  (( timedout )) && return 0
  _zhc_memo_key=$key _zhc_memo_text=$REPLY _zhc_tid=help\|$(( ++_zhc_memo_gen ))
  _zhc_memo_file=
  # A timeout may be transient (cold start), so that result is not kept
  if [[ -n $cf ]] && _zhc_mkdir $dir; then
    { print -r -- $key; print -r -- "$best" } >| $cf.$$ 2>/dev/null \
      && command mv -f $cf.$$ $cf 2>/dev/null \
      && _zhc_memo_file=$cf _zhc_tfile=$cf _zhc_tkey=$key
  fi
  return 0
}

# REPLY = help text ($1) made fit for _arguments (see its "--" part, which
# reads an option line up to the first word that isn't an option):
# 1. drop color codes and carriage returns; "<file name>" -> "<file-name>"
# 2. drop lines that break _arguments (see above)
# 3. "-e ENV, --env ENV" (argparse), "-f FILE, --file=FILE" (optparse),
#    "-o FILE --output=FILE" (docopt) -> "--env ENV, -e ENV" etc.: the value
#    of the short option would end the line's options before the long one.
#    Behind it, _arguments drops it as the start of the description, and
#    _zhc_options still sees that -e takes a value.
# 4. "--shout / --no-shout" (click) -> "--shout, --no-shout", same reason
# 5. "--tag TAG", "--env {a,b}", "--color <WHEN>", "--name string" (Go)
#    -> "--tag=TAG" etc., so _arguments knows the option takes a value
# 6. "--env={a,b}" -> "--env={a|b}": _arguments splits help lines at
#    commas ("-h, --help"), which would cut the option in two
# The sed for _zhc_clean: one with -E. Solaris' and illumos' /usr/bin/sed
# have none; GNU sed is /usr/gnu/bin/sed there (or gsed).
typeset -g _zhc_sed=sed
if [[ $OSTYPE == solaris* ]]; then
  for _zhc_sed in /usr/gnu/bin/sed ${commands[gsed]} sed; do
    [[ $_zhc_sed == sed || -x $_zhc_sed ]] && break
  done
fi
_zhc_clean() {
  setopt localoptions extendedglob
  local t=${1//$'\e'\[[0-9;]#m/}
  t=${t//$'\r'/}
  # "<file name>", "<a[:b]>" (curl): one word without [ ] : inside
  t=${t//(#b)<([^>$'\n']##)>/<${match[1]//[^[:alnum:]_|.-]/-}>}
  REPLY=$(print -r -- "$t" | command $_zhc_sed -E \
    -e '/(^|[[:space:],])--?[[:alnum:]][[:alnum:]_-]*\[[^=]/d' \
    -e 's/,?[[:space:]]+---[^[:space:],]*//g' \
    -e 's/^([[:space:]]*)(-[[:alnum:]]) (\{[^}]*\}|<[^>]+>|[A-Z][A-Z0-9_-]*)(,[[:space:]]*|[[:space:]]+)(--[[:alnum:]][[:alnum:]_-]*(=[^[:space:],]+| \{[^}]*\}| <[^>]+>| [A-Z][A-Z0-9_-]*)?)/\1\5, \2 \3  /' \
    -e 's/([[:alnum:]_-]) \/ (--?[[:alnum:]])/\1, \2/g' \
    -e 's/(--[[:alnum:]][[:alnum:]_-]*)\/(--?[[:alnum:]])/\1, \2/g' \
    -e 's/(^|[[:space:],])(--[[:alnum:]][[:alnum:]_-]*) (\{[^}]*\}|<[^>]+>|[A-Z][A-Z0-9_-]*|[a-z][a-zA-Z0-9]*)([[:space:]][[:space:]]|,|$)/\1\2=\3\4/g' \
    -e 's/(^|[[:space:],])(--[[:alnum:]][[:alnum:]_-]*) (<[^>]+>) /\1\2=\3  /g' \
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
typeset -gA _zhc_man_cache _zhc_man_file _zhc_man_key
_zhc_man() {
  setopt localoptions extendedglob
  local page=$1 text mpath key dir cf ctx=":zhc:cmd:${1:t}"
  local -a cached
  REPLY=
  [[ -n $page && $page != */* ]] || return 1
  (( $# > 1 )) && page+=-${(j:-:)argv[2,-1]}
  if (( ! ${+_zhc_man_cache[$page]} )) && (( $+commands[man] )); then
    # The parsed page is also kept in a file, keyed by the man page file and
    # its stamp, so a new shell doesn't render it again ("man -w" only finds
    # the file; where it isn't supported, the page is rendered every time)
    mpath=$( { command man -w 1 $page || command man -w 8 $page } 2>/dev/null </dev/null )
    mpath=${mpath%%$'\n'*}
    if [[ -f $mpath ]] && zstyle -T $ctx cache; then
      _zhc_stamp $mpath
      key="m3|$mpath|$REPLY|$LANG|$LC_ALL|$LC_MESSAGES"
      zstyle -s $ctx cache-dir dir || dir=${XDG_CACHE_HOME:-$HOME/.cache}/zsh-help-complete
      cf=${~dir}/man%${page//\//%}
      if [[ -r $cf ]]; then
        cached=( "${(@f)$(<$cf)}" )
        if [[ $cached[1] == $key ]]; then
          _zhc_man_cache[$page]=${(F)cached[2,-1]}
          _zhc_man_file[$page]=$cf _zhc_man_key[$page]=$key
        fi
      fi
    fi
  fi
  if (( ! ${+_zhc_man_cache[$page]} )); then
    if (( $+commands[man] )); then
      text=$( { MANWIDTH=120 MANPAGER=cat PAGER=cat command man 1 $page \
                || MANWIDTH=120 MANPAGER=cat PAGER=cat command man 8 $page } 2>/dev/null </dev/null )
      # Bold and underline are "X<BS>X" and "_<BS>X": keep the last character
      # (what col -b does; in zsh, as col isn't everywhere (Alpine) and some
      # (OpenBSD) garble characters that aren't ASCII); tabs -> spaces
      text=${text//?$'\b'/}
      text=${text//$'\t'/        }
      text=${text//(‐|‑|−)/-}             # typographic hyphens -> "-"
      # A ".TP" tag as wide as its column ("--fast"): the description follows
      # after one space; give it two, so it isn't taken for a value. Only
      # when words follow ("--size N", "-e PATTERNS, --regexp" are tags with
      # values). The indentation differs (groff: 7, mandoc), so any up to 10
      # (descriptions are further in).
      local -a mlines=( "${(@f)text}" )
      mlines=( "${(@)mlines/(#b)(#s)( (#c1,10))(-[^[:space:]](#c5))( [[:alpha:]][^[:upper:][:space:]][^[:space:]]# [^[:space:]])/$match[1]$match[2] $match[3]}" )
      text=${(F)mlines}
      _zhc_clean "$text"; text=$REPLY
      # (not in (( )): it would join the lines before matching)
      # (a page that lists only subcommands is of use too)
      local -a optlines=( ${(M)${(f)text}:#[[:space:]]#-*} )
      if (( ! $#optlines )); then
        # (or only environment variables: a subcommand's page)
        # (a command's own page without either is left to fish files etc.)
        _zhc_commands "$text"; (( $#reply )) || { (( $# > 1 )) && _zhc_envvars "$text" && (( $#reply )) } || text=
      fi
      if [[ -n $cf ]] && _zhc_mkdir ${cf:h}; then
        print -r -- "$key"$'\n'"$text" >| $cf.$$ 2>/dev/null \
          && command mv -f $cf.$$ $cf 2>/dev/null \
          && _zhc_man_file[$page]=$cf _zhc_man_key[$page]=$key
      fi
    fi
    _zhc_man_cache[$page]=$text
  fi
  # (a page is read once per shell: its text stays the same)
  REPLY=${_zhc_man_cache[$page]} _zhc_tid=man\|$page
  _zhc_tfile=${_zhc_man_file[$page]} _zhc_tkey=${_zhc_man_key[$page]}
  [[ -n $REPLY ]]
}

# The fish completion file of a command ("tool.fish"), in fish's own and
# the vendor completion directories (zstyle fish-dirs replaces the list)
# reply = the directories searched for fish completion files (context $1)
_zhc_fish_dirs() {
  local d
  zstyle -a $1 fish-dirs reply && return
  reply=( ${XDG_CONFIG_HOME:-$HOME/.config}/fish/completions )
  for d in ${(s.:.)${XDG_DATA_DIRS:-/usr/local/share:/usr/share}} /opt/homebrew/share; do
    reply+=( $d/fish/vendor_completions.d $d/fish/completions )
  done
}
_zhc_fish_file() {
  local d
  local -a dirs
  _zhc_fish_dirs ":zhc:cmd:$1"; dirs=( $reply )
  for d in $dirs; do
    [[ -r ${~d}/$1.fish ]] && { REPLY=${~d}/$1.fish; return 0 }
  done
  REPLY=; return 1
}

# REPLY = the options (and subcommands) a fish completion file describes for
# the command and subcommands $@, written like help output, so the rest of
# the plugin reads it the same way. Reading it runs nothing. Only static
# "complete" lines are used: files that ask the program itself (cobra's
# "__complete", argcomplete) give nothing, and values computed by a
# function are left out.
typeset -gA _zhc_fish_cache
_zhc_fish() {
  setopt localoptions extendedglob
  local name=${1:t} file key line text w c v cond sub desc long arg ch val
  local -a lines words names vals subsof opts cmds longs
  local -i i j r x f F
  [[ $1 != */* ]] || return 1
  _zhc_fish_file $name || return 1
  file=$REPLY
  _zhc_stamp $file
  key="$file|$REPLY|${argv[2,-1]}"
  _zhc_tid=fish\|$key _zhc_tfile= _zhc_tkey=
  if (( ${+_zhc_fish_cache[$key]} )); then
    REPLY=${_zhc_fish_cache[$key]}
    [[ -n $REPLY ]]; return
  fi
  sub=${argv[-1]}; (( $# > 1 )) || sub=
  # Join continuation lines
  line=
  for w in "${(@f)$(<$file)}"; do
    if [[ $w == *\\ ]]; then line+="${w%\\} "; continue; fi
    lines+=( "$line$w" ); line=
  done
  for line in $lines; do
    [[ $line == [[:space:]]#complete[[:space:]]* ]] || continue
    words=( "${(@Q)${(z)line}}" )
    c= cond= desc= names=() vals=() r=0 x=0 f=0 F=0 v=
    for (( i = 2; i <= $#words; i++ )); do
      w=$words[i]
      case $w in
        (-c|--command)        c=$words[++i] ;;
        (--command=*)         c=${w#*=} ;;
        (-s|--short-option)   names+=( -$words[++i] ) ;;
        (-l|--long-option)    names+=( --$words[++i] ) ;;
        (--long-option=*)     names+=( --${w#*=} ) ;;
        (-o|--old-option)     names+=( -$words[++i] ) ;;
        (-d|--description)    desc=$words[++i] ;;
        (--description=*)     desc=${w#*=} ;;
        (-a|--arguments)      v=$words[++i] ;;
        (--arguments=*)       v=${w#*=} ;;
        (-n|--condition)      cond=$words[++i] ;;
        (--condition=*)       cond=${w#*=} ;;
        (-r|--require-parameter) r=1 ;;
        (-x|--exclusive)      x=1 ;;
        (-f|--no-files)       f=1 ;;
        (-F|--force-files)    F=1 ;;
        (-e|--erase)          c= ; break ;;
        (-[a-zA-Z][a-zA-Z]##)   # combined short flags, e.g. -xa 'values'
          for (( j = 2; j <= $#w; j++ )); do
            ch=$w[j]
            case $ch in
              (r) r=1 ;; (x) x=1 ;; (f) f=1 ;; (F) F=1 ;;
              ([csldaon])
                val=$w[j+1,-1]
                [[ -n $val ]] || val=$words[++i]
                case $ch in
                  (c) c=$val ;; (s|o) names+=( -$val ) ;; (l) names+=( --$val ) ;;
                  (d) desc=$val ;; (a) v=$val ;; (n) cond=$val ;;
                esac
                break ;;
            esac
          done ;;
      esac
    done
    [[ $c == $name ]] || continue
    # Values computed by fish code are unknown here
    [[ $v == *[\(\$]* ]] && v=
    vals=( ${${(z)v}%%$'\t'*} )
    vals=( ${(Q)vals} )
    # Which subcommand the line is for
    subsof=()
    if [[ $cond == (#b)(*)__fish_seen_subcommand_from[[:space:]]##([^\;\&\|\)]##)* \
          && $match[1] != *not[[:space:]]# ]]; then
      subsof=( ${=match[2]} )
    elif [[ $cond == (#b)*__fish_[[:alnum:]_]#using_(sub|)command[[:space:]]##([^\;\&\|\)[:space:]]##)* ]]; then
      subsof=( $match[2] )
    fi
    if [[ -n $sub ]]; then
      (( $#subsof == 0 && $#names )) && [[ $cond != *__fish_use_subcommand* ]] || (( ${subsof[(Ie)$sub]} )) || continue
    else
      (( $#subsof == 0 )) || continue
    fi
    desc=${desc//$'\n'/ }
    if (( ! $#names )); then
      # Values without an option: subcommand names
      (( $#vals )) || continue
      for w in $vals; do
        [[ $w == [[:alnum:]][[:alnum:]_.:-]# && $w != $sub ]] && cmds+=( "  $w${desc:+   $desc}" )
      done
      continue
    fi
    longs=( ${(M)names:#--*} ); long=$longs[1]
    if (( $#vals )); then
      arg="{${(j:|:)vals}}"
    elif (( r || x )); then
      (( F || ( ! f && ! x ) )) && arg=FILE || arg=VALUE
    else
      arg=
    fi
    w=
    if [[ -n $long ]]; then
      w="$long${arg:+=$arg}"
      for c in ${names:#$long}; do w+=", $c${arg:+ $arg}"; done
    else
      for c in $names; do w+="${w:+, }$c${arg:+ $arg}"; done
    fi
    opts+=( "  $w${desc:+   $desc}" )
  done
  text=${(F)opts}
  (( $#cmds )) && text+=$'\n\nCommands:\n'${(F)${(u)cmds}}
  _zhc_fish_cache[$key]=$text
  REPLY=$text
  [[ -n $REPLY ]]
}

# REPLY = what can be read without running the program: its man page, else
# its fish completion file. _zhc_static_src says which.
typeset -g _zhc_static_src
_zhc_static() {
  local ctx=":zhc:cmd:${1:t}"
  _zhc_tid= _zhc_tfile= _zhc_tkey=
  _zhc_man_mode $ctx
  if [[ $REPLY != no ]] && _zhc_man "$@"; then
    _zhc_static_src="man page ${1:t}${argv[2]:+-${(j:-:)argv[2,-1]}}"
    return 0
  fi
  if zstyle -T $ctx fish && _zhc_fish "$@"; then
    _zhc_fish_file ${1:t}; _zhc_static_src="fish completion $REPLY"
    _zhc_fish "$@"
    return 0
  fi
  if zstyle -T $ctx tldr && _zhc_tldr "$@"; then
    _zhc_static_src="tldr page $_zhc_tldr_page"
    return 0
  fi
  REPLY=; return 1
}

# reply = the directories searched for tldr pages (context $1): the caches
# of the common clients (tealdeer, tlrc, the Python and Node ones), each
# with its common/ and platform directories. zstyle tldr-dirs replaces it.
_zhc_tldr_dirs() {
  local b c os=linux
  [[ $OSTYPE == darwin* ]] && os=osx
  [[ $OSTYPE == (*bsd*|dragonfly*) ]] && os=${${OSTYPE%%[0-9.]#}:l}
  zstyle -a $1 tldr-dirs reply && return
  reply=()
  local cache=${XDG_CACHE_HOME:-$HOME/.cache}
  for b in $cache/tealdeer/tldr-pages/pages.en $cache/tealdeer/tldr-master/pages \
           $cache/tlrc/pages.en $cache/tldr/pages $HOME/.tldr/cache/pages \
           $HOME/Library/Caches/tealdeer/tldr-pages/pages.en \
           ${XDG_DATA_HOME:-$HOME/.local/share}/tldr/pages; do
    for c in common $os; do reply+=( $b/$c ); done
  done
}

# REPLY = the options a tldr page shows in its examples, written like help
# output ("  --extract, -x   Extract an archive"), for the command and
# subcommand $@ (page "tool-sub", or the examples "tool sub ..." in the
# tool's page). Only what the page shows: a few options of each tool, but
# also for tools without a man page. Reading it runs nothing.
# _zhc_tldr_page = the page file.
typeset -g _zhc_tldr_page
typeset -gA _zhc_tldr_cache
_zhc_tldr() {
  setopt localoptions extendedglob
  local name=${1:t} d f key line desc w n v text
  local -a dirs words names opts cmds
  local -A seen
  local -i i
  [[ $1 != */* ]] || return 1
  _zhc_tldr_dirs ":zhc:cmd:$name"; dirs=( ${~reply} )
  f=
  if (( $# > 1 )); then
    for d in $dirs; do [[ -r $d/$name-${(j:-:)argv[2,-1]}.md ]] && { f=$d/$name-${(j:-:)argv[2,-1]}.md; break }; done
  fi
  local -a prefix=( $name )
  if [[ -z $f ]]; then
    for d in $dirs; do [[ -r $d/$name.md ]] && { f=$d/$name.md; break }; done
    prefix=( $name ${argv[2,-1]} )
  fi
  [[ -n $f ]] || return 1
  _zhc_tldr_page=$f
  _zhc_stamp $f
  key="$f|$REPLY|$prefix"
  _zhc_tid=tldr\|$key _zhc_tfile= _zhc_tkey=
  if (( ! ${+_zhc_tldr_cache[$key]} )); then
    for line in "${(@f)$(<$f)}"; do
      if [[ $line == '- '* ]]; then
        # "- [c]reate an archive:" -> "create an archive"
        desc=${${${line#- }%:}//[\[\]]/}
        desc=${desc//:/-}
        continue
      fi
      [[ $line == '`'*'`' ]] || continue
      line=${${line#\`}%\`}
      # "{{[-c|--create]}}": an option and its other name
      line=${line//(#b)\{\{\[(-[^]|]#)\|(-[^]]#)\]\}\}/$match[2],$match[1]}
      words=( ${(z)line} )
      (( $#words > $#prefix )) && [[ ${(j: :)words[1,$#prefix]} == "${(j: :)prefix}" ]] || continue
      # with no subcommand asked for, examples of a subcommand don't count;
      # one with a page of its own ("tool-sub.md") is listed as a command
      if (( $# == 1 )) && [[ $words[2] == [[:alnum:]][[:alnum:]_.:-]# ]]; then
        w=$words[2]
        if (( ! ${+seen[cmd:$w]} )); then
          seen[cmd:$w]=1
          for d in $dirs; do [[ -r $d/$name-$w.md ]] && { cmds+=( "  $w   $desc" ); break }; done
        fi
        continue
      fi
      for (( i = $#prefix + 1; i <= $#words; i++ )); do
        w=$words[i]
        [[ $w == -* ]] || continue
        names=( ${(s:,:)w} )
        v=
        # a value: "--file={{path}}", or the next word "{{path/to/file}}"
        if [[ $names[1] == *=* ]]; then v=VALUE names[1]=${names[1]%%=*}
        elif [[ $words[i+1] == '{{'* && $names[1] == --* ]]; then v=VALUE
        fi
        names=( ${(M)names:#(-[[:alnum:]]|--[[:alnum:]][[:alnum:]_-]#)} )
        (( $#names )) || continue
        (( ${+seen[$names[1]]} )) && continue
        for n in $names; do seen[$n]=1; done
        n=${names[(r)--*]:-$names[1]}
        names=( ${names:#$n} )
        opts+=( "  $n${v:+=$v}${names:+, ${(j:, :)names}}   $desc" )
      done
    done
    text=${(F)opts}
    (( $#cmds )) && text+=$'\n\nCommands:\n'${(F)cmds}
    _zhc_tldr_cache[$key]=$text
  fi
  REPLY=${_zhc_tldr_cache[$key]}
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

# Creates a private directory. Succeeds if it exists afterwards: on Windows
# (MSYS2/Cygwin) mkdir -m can fail to set the mode after creating it.
_zhc_mkdir() {
  command mkdir -p -m 700 $1 2>/dev/null
  [[ -d $1 ]]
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
# The plugin file's stamp: what was read with another version of it isn't used
_zhc_stamp ${_zhc_sources[-1]}; typeset -g _zhc_plugin_stamp=$REPLY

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
  _zhc_mkdir ${df:h}
  print -rl -- $keep >| $df.$$ && command mv -f $df.$$ $df
}

# REPLY = the answer given for a file with stamp $2: allowed, once (this
# shell), never, not-now (this shell), changed (allowed, but the file has
# changed since) or none
_zhc_answer() {
  local file=$1 stamp=$2 line
  local -a f
  REPLY=none
  [[ ${_zhc_session_ok[$file]} == $stamp ]] && { REPLY=once; return }
  (( ${+_zhc_session_no[$file]} )) && { REPLY=not-now; return }
  _zhc_decisions_file
  [[ -r $REPLY ]] || { REPLY=none; return }
  local df=$REPLY
  REPLY=none
  for line in "${(@f)$(<$df)}"; do
    f=( "${(@ps:\t:)line}" )
    [[ $f[3] == $file ]] || continue
    [[ $f[1] == deny ]] && { REPLY=never; return }
    [[ $f[1] == allow && $f[2] == $stamp ]] && { REPLY=allowed; return }
    REPLY=changed
  done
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
  _zhc_answer $file $stamp
  case $REPLY in
    (allowed|once) return 0 ;;
    (never|not-now) return 1 ;;
    (changed) changed=1 ;;
  esac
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

# zhc explain <command> [subcommand...]: where its options would come from
# and why. Runs nothing (man pages are read, which runs no program).
_zhc_explain() {
  setopt localoptions extendedglob
  local cmd=$1 ctx=":zhc:cmd:${1:t}" v file mm sb dir cf trust=full
  local -a subs=( ${argv[2,-1]} ) deny opts
  local -i bypath=0
  [[ $cmd == */* ]] && bypath=1
  print -r -- "command:     $cmd${subs:+ $subs}"
  _zhc_resolve ${~cmd}; file=$REPLY
  print -r -- "file:        ${file:-not found}"
  if [[ -n ${_comps[${cmd:t}]} && ${_comps[${cmd:t}]} != _zhc_default ]]; then
    print -r -- "completion:  ${_comps[${cmd:t}]} (its own; this plugin steps in only when it finds nothing)"
  fi
  zstyle -s $ctx enabled v || v=yes
  [[ $v == (yes|true|on|1) ]] || { print "result:      nothing (enabled no)"; return }
  [[ -n $file ]] || { print "result:      nothing (command not found)"; return }
  zstyle -a $ctx denylist deny || deny=( $_zhc_default_denylist )
  if (( ${deny[(Ie)${cmd:t}]} || ${deny[(Ie)${cmd:t}${subs:+ $subs}]} )); then
    print "result:      nothing (denylist)"; return
  fi

  _zhc_man_mode $ctx; mm=$REPLY
  if _zhc_static ${~cmd} $subs; then
    local text=$REPLY
    opts=( ${(u)${(M)${=${(M)${(f)text}:#[[:space:]]#-*}}:#-[[:alnum:]-]*}%%[=,\[]*} )
    print -r -- "source:      $_zhc_static_src ($#opts options: ${(j:, :)opts[1,8]}${opts[9]:+, ...})"
    case $_zhc_static_src in
      (man*)  v="man page" ;;
      (fish*) v="fish completion file" ;;
      (*)     v="tldr page (only the options its examples show)" ;;
    esac
    print -r -- "result:      options from the $v; nothing is run"
    _zhc_posaction "$text"
    [[ -n $REPLY ]] && print -r -- "arguments:   $REPLY (from the SYNOPSIS or Usage line)"
    # value kinds read from descriptions, and options left out
    local -a sargs vargs kn
    local kv
    _zhc_vk_notes=()
    _zhc_value_specs "$text"
    for kv in $_zhc_vk_notes; do
      case ${kv#*:} in
        ('_files -/') v=directories ;; (_files) v=files ;; (_hosts) v=hosts ;;
        (_urls) v=URLs ;; (_users) v=users ;; (_ports) v=ports ;; (*) v=${kv#*:} ;;
      esac
      kn+=( "${kv%%:*} ($v)" )
    done
    (( $#kn )) && print -r -- "values:      from the description: ${(j:, :)kn[1,8]}${kn[9]:+, ...}"
    _zhc_deprecated "$text"
    (( $#reply )) && print -r -- "left out:    ${(j:, :)reply[1,8]}${reply[9]:+, ...} (deprecated or obsolete; zstyle deprecated show)"
    _zhc_envvars "$text"
    (( $#reply )) && print -r -- "environment: ${#reply} variables: ${(j:, :)${(@)reply[1,8]%%:*}}${reply[9]:+, ...} (completed before the command: NAME<Tab> ${cmd:t})"
    _zhc_commands "$text"
    (( ! $#subs && ${_zhc_names[(I)completions#]} )) \
      && print -r -- "tip:         it can print its own zsh completion: zhc install-completion ${cmd:t}"
    return
  fi
  if [[ $mm == no ]]; then
    print -r -- "man page:    not read (man no)"
  else
    print -r -- "man page:    none for ${cmd:t}${subs:+-${(j:-:)subs}}"
  fi
  zstyle -T $ctx fish && print -r -- "fish:        no usable completion file for ${cmd:t}"
  zstyle -T $ctx tldr && print -r -- "tldr:        no page for ${cmd:t}"
  if [[ $mm == only ]]; then
    print -r -- "result:      nothing; man only (the default) never runs a program."
    print -r -- "             To read its --help: zstyle '$ctx' man yes"
    return
  fi

  # The help output would be run
  local show="$cmd${subs:+ $subs} --help" subhelp
  (( $#subs )) && zstyle -s $ctx subcommand-help subhelp && show="$cmd $subhelp $subs"
  if (( bypath )); then
    zstyle -s $ctx allow-paths v || v=yes
    [[ $v == (yes|true|on|1) ]] || { print "result:      nothing (allow-paths no)"; return }
  fi
  if zstyle -T $ctx script-check; then
    _zhc_trust $file $bypath; trust=$REPLY
    case $trust in
      (full) print "script:      passed" ;;
      (top)  print "script:      only \"$cmd --help\" may run (subcommands are never run)" ;;
      (none) print "script:      failed (no sign of handling --help)" ;;
    esac
    [[ $trust == none ]] && { print "result:      nothing (script check)"; return }
    (( $#subs )) && [[ $trust != full ]] && show="$cmd --help"
  fi
  zstyle -s $ctx sandbox sb || sb=yes
  if [[ $sb == (yes|true|on|1) ]]; then
    if _zhc_sandbox; then
      print -r -- "sandbox:     on ($reply[1])"
    else
      print -r -- "sandbox:     on, but no working bwrap or sandbox-exec"
      print -r -- "result:      nothing (install bubblewrap, or zstyle '$ctx' sandbox no)"
      return
    fi
  else
    print -r -- "sandbox:     off"
  fi
  if zstyle -T $ctx cache; then
    zstyle -s $ctx cache-dir dir || dir=${XDG_CACHE_HOME:-$HOME/.cache}/zsh-help-complete
    cf=${~dir}/${file//\//%}
    [[ $show == "$cmd --help" ]] || cf+="%%${${(j:%%:)subs}//\//%}"
    _zhc_stamp $file
    if [[ -r $cf && $(<$cf) == v2\|$file\|$REPLY\|* ]]; then
      print -r -- "cache:       $cf (up to date: not run again)"
    else
      print -r -- "cache:       none yet"
    fi
  fi
  if zstyle -T $ctx ask; then
    _zhc_stamp $file
    _zhc_answer $file $REPLY
    case $REPLY in
      (allowed) print "answer:      allowed" ;;
      (once)    print "answer:      allowed for this shell" ;;
      (never)   print "answer:      never";  print "result:      nothing (zhc forget $cmd to be asked again)"; return ;;
      (not-now) print "answer:      not now (this shell)"; print "result:      nothing in this shell"; return ;;
      (changed) print "answer:      allowed, but the program CHANGED since: you'll be asked again" ;;
      (none)    print "answer:      none yet: you'll be asked on the first Tab" ;;
    esac
  else
    print "answer:      not asked (ask no)"
  fi
  print -r -- "result:      options from \"$show\""
}

# Completions installed with "zhc install-completion" live here; they are
# loaded with the plugin (it is sourced after compinit, so they are added
# with compdef from their "#compdef" line)
_zhc_completions_dir() {
  REPLY=${XDG_DATA_HOME:-$HOME/.local/share}/zsh-help-complete/completions
}

_zhc_load_completions() {
  local f line
  _zhc_completions_dir
  [[ -d $REPLY ]] || return 0
  (( ${fpath[(Ie)$REPLY]} )) || fpath=( $REPLY $fpath )
  for f in $REPLY/_*(N); do
    line=
    { read -r line } < $f 2>/dev/null
    [[ $line == '#compdef '* ]] || continue
    autoload -Uz ${f:t}
    compdef ${f:t} ${=line#\#compdef }
  done
}

# zhc install-completion <command>: runs "command completion zsh" (or
# "completions zsh"), like the help call: sandboxed unless sandbox is off,
# with a timeout, never for denylisted commands. Keeps the script only if it
# is a zsh completion (starts with #compdef).
_zhc_install_completion() {
  setopt localoptions extendedglob
  local cmd=$1 name=${1:t} ctx=":zhc:cmd:${1:t}" file out to t sub dir
  local -a pre deny
  _zhc_resolve ${~cmd}; file=$REPLY
  [[ -n $file ]] || { print -u2 "zhc: $cmd: not found"; return 1 }
  zstyle -a $ctx denylist deny || deny=( $_zhc_default_denylist )
  (( ${deny[(Ie)$name]} )) && { print -u2 "zhc: $name is denylisted"; return 1 }
  if zstyle -T $ctx sandbox; then
    _zhc_sandbox || { print -u2 "zhc: no working sandbox (install bubblewrap, or zstyle '$ctx' sandbox no)"; return 1 }
    pre=( $reply )
  fi
  zstyle -s $ctx timeout t || t=5
  if (( $+commands[timeout] )); then to=timeout
  elif (( $+commands[gtimeout] )); then to=gtimeout
  fi
  for sub in 'completion zsh' 'completions zsh'; do
    out=$(${to:+$to} ${to:+-k} ${to:+1} ${to:+$t} $pre $file ${=sub} </dev/null 2>/dev/null)
    [[ $out == '#compdef '* ]] && break
    out=
  done
  [[ -n $out ]] || { print -u2 "zhc: $name didn't print a zsh completion (tried \"completion zsh\", \"completions zsh\")"; return 1 }
  _zhc_completions_dir; dir=$REPLY
  _zhc_mkdir $dir || { print -u2 "zhc: can't create $dir"; return 1 }
  print -r -- "$out" >| $dir/_$name || return 1
  (( ${fpath[(Ie)$dir]} )) || fpath=( $dir $fpath )
  unfunction _$name 2>/dev/null
  autoload -Uz _$name
  compdef _$name ${=${out%%$'\n'*}#\#compdef }
  print -r -- "installed $dir/_$name (from \"$name $sub\"); remove the file to undo"
}

# reply = _arguments specs for the options and arguments in the help text
# $1 (for zhc generate): "(-v --verbose)-v[desc]", "--env=[desc]:env:(a b)",
# then "1:arg:..." etc. for the arguments, unless $2 (a tool with
# subcommands: their names come first)
_zhc_gen_specs() {
  setopt localoptions extendedglob
  local text=$1 l cur optpart d o arg an act rep ex n posact
  local -a ents names vals specs toks pos
  # One entry per option, as in _zhc_options
  for l in "${(@f)text}"; do
    if [[ $l == [[:space:]]#-* ]]; then
      [[ -n $cur ]] && ents+=( "$cur" ); cur=$l
    elif [[ -n $cur && $l == [[:space:]]##[^[:space:]]* ]]; then
      cur+="  ${l##[[:space:]]#}"
    else
      [[ -n $cur ]] && ents+=( "$cur" ); cur=
    fi
  done
  [[ -n $cur ]] && ents+=( "$cur" )
  local -A seen zhc_prose_memo
  local -a zhc_ps_lines zhc_ps_sents   # (see _zhc_prose_search)
  for l in $ents; do
    optpart=${${l##[[:space:]]#}%%[[:space:]][[:space:]]*}
    d=${${l##[[:space:]]#}#$optpart}
    d=${${d##[[:space:]]#}//\\/}
    d=${${${${d//\[/(}//\]/)}//:/-}[1,200]}
    # Not an option list but prose that starts with one ("--sort is
    # specified."): a sentence, or three words in a row that aren't options
    toks=( ${(s: :)${optpart//,/ }} ) ex=0
    for n in $toks; do
      if [[ $n == -* ]]; then ex=0
      elif [[ $n == *. ]] || (( ++ex > 2 )); then ex=9; break
      fi
    done
    (( ex == 9 )) && continue
    # names; "--[no-]color" is --color and --no-color
    toks=( ${(M)toks:#-*} )
    names=()
    for n in $toks; do
      if [[ $n == (#b)--\[no-\]([[:alnum:]][[:alnum:]_-]#)* ]]; then
        names+=( --$match[1] --no-$match[1] )
      else
        n=${${n%%\[*}%%=*}
        [[ $n == (-[[:alnum:]]|--[[:alnum:]][[:alnum:]_-]#) ]] && names+=( $n )
      fi
    done
    names=( ${names:#(${(j:|:)${(@k)seen}})} )
    (( $#names )) || continue
    for n in $names; do seen[$n]=1; done
    o= arg=
    if [[ $optpart =~ '(--[[:alnum:]][[:alnum:]_-]*)(\[?=)(\{[^}]*\}|<[^>]+>|[^][:space:],]+)' ]]; then
      [[ $match[2] == '[=' ]] && o=opt || o=req; arg=$match[3]
    elif [[ $optpart =~ '(^|[[:space:],])-[[:alnum:]] (\{[^}]*\}|<[^>]+>|[A-Z][A-Z0-9_-]*)([[:space:],]|$)' ]]; then
      o=req arg=$match[2]
    fi
    act= vals=()
    if [[ -n $o ]]; then
      if [[ $arg =~ '^\{([^}]*)\}$' ]]; then
        vals=( ${(s:|:)${${match[1]//,/|}//[[:space:]]/}} )
      elif [[ $l =~ '\[possible values: ([^]]*)\]' ]]; then
        vals=( ${(s:,:)${match[1]//[[:space:]]/}} )
      elif [[ $l =~ '\(choices: ([^)]*)\)' ]]; then
        vals=( ${(Q)${(z)${${match[1]%%default:*}//,/ }}} )
      else
        _zhc_prose_values "$l" "${${arg#<}%>}" text; vals=( $reply )
      fi
      if (( $#vals )); then act="(${(j: :)${(@q)vals}})"
      else _zhc_value_kind "$arg" "$d"; act=${REPLY:- }
      fi
      [[ $arg == \{* ]] && arg=value
      an=${(L)${${${arg#<}%>}//:/-}}
    fi
    rep= ex=
    [[ $d == (#i)*((can|may) be (repeated|given more than once|used more than once|specified more than once|used multiple times|given multiple times|specified multiple times)|repeatable)* ]] && rep='*'
    [[ -z $rep ]] && (( $#names > 1 )) && ex="(${(j: :)names})"
    for n in $names; do
      if [[ -z $o ]]; then specs+=( "$ex$rep${n}[$d]" )
      elif [[ $n == --* && $o == opt ]]; then specs+=( "$ex$rep$n=-[$d]::$an:$act" )
      elif [[ $n == --* ]]; then specs+=( "$ex$rep$n=[$d]:$an:$act" )
      else specs+=( "$ex$rep$n+[$d]:$an:$act" )
      fi
    done
  done
  if [[ -z $2 ]]; then
    _zhc_posaction "$text"; posact=${REPLY:-_default}; pos=( "${reply[@]}" )
    if (( $#pos )); then
      for (( n = 1; n < $#pos; n++ )); do specs+=( "${n}:arg:$pos[n]" ); done
      specs+=( "*:arg:$pos[-1]" )
    else
      specs+=( "*:arg:$posact" )
    fi
  fi
  reply=( "${specs[@]}" )
}

# zhc generate [--print] <command>: writes a zsh completion of its own for
# the command, from what this plugin reads (man page, fish completion file,
# or with "man yes" its --help, sandboxed and with the timeout as usual): an
# _arguments call with its options, their values, its subcommand names and
# the options of each subcommand that has a man page or fish completion of
# its own, to keep, edit or share. It goes where install-completion puts
# files and is loaded from then on; --print writes it to the terminal.
_zhc_generate() {
  setopt localoptions extendedglob
  local print=0
  [[ $1 == (-p|--print) ]] && { print=1; shift }
  (( $# == 1 )) || { print -u2 "usage: zhc generate [--print] <command>"; return 2 }
  local cmd=$1 name=${1:t} ctx=":zhc:cmd:${1:t}" file text src n sub dir out
  local -a deny specs cmds subspecs subs
  local -i nsub=0
  _zhc_resolve ${~cmd}; file=$REPLY
  [[ -n $file ]] || { print -u2 "zhc: $cmd: not found"; return 1 }
  zstyle -a $ctx denylist deny || deny=( $_zhc_default_denylist )
  (( ${deny[(Ie)$name]} )) && { print -u2 "zhc: $name is denylisted"; return 1 }
  if [[ $cmd != */* ]] && _zhc_static $cmd; then
    text=$REPLY src=$_zhc_static_src
  else
    _zhc_man_mode $ctx
    if [[ $REPLY == only ]]; then
      print -u2 "zhc: $name has no man page or fish completion (to read its --help: zstyle '$ctx' man yes)"
      return 1
    fi
    if zstyle -T $ctx sandbox && ! _zhc_sandbox; then
      print -u2 "zhc: no working sandbox (install bubblewrap, or zstyle '$ctx' sandbox no)"; return 1
    fi
    _zhc_help $file --help && [[ -n $REPLY ]] || { print -u2 "zhc: no help output from $name"; return 1 }
    text=$REPLY src="$name --help"
  fi
  _zhc_commands "$text"; cmds=( $reply ); subs=( ${(u)_zhc_names} )
  _zhc_gen_specs "$text" ${cmds:+subs}; specs=( "${reply[@]}" )
  (( $#specs + $#cmds )) || { print -u2 "zhc: no options or subcommands found for $name ($src)"; return 1 }
  out="#compdef $name"$'\n'
  out+="# Generated by zsh-help-complete (zhc generate $name); source: $src."$'\n'
  out+="# A completion of its own: edit it as you like; delete it to go back."$'\n'
  if (( ! $#cmds )); then
    out+="_arguments -s -S"
    for n in $specs; do out+=" \\"$'\n'"  ${(qq)n}"; done
    out+=$'\n'
  else
    out+="local curcontext=\$curcontext state line ret=1"$'\n'
    out+="local -a cmds=("$'\n'
    for n in $cmds; do out+="  ${(qq)n}"$'\n'; done
    out+=")"$'\n'
    out+="_arguments -C -s -S"
    for n in $specs; do out+=" \\"$'\n'"  ${(qq)n}"; done
    out+=" \\"$'\n'"  '1:command:{_describe command cmds}' \\"$'\n'"  '*::arg:->args' && ret=0"$'\n'
    out+="case \$state in"$'\n'"  (args)"$'\n'"    case \$words[1] in"$'\n'
    # Each subcommand with a man page or fish completion of its own
    # ("tool-sub" man page): never by running it
    for sub in $subs; do
      [[ $cmd != */* ]] && _zhc_static $cmd $sub || continue
      _zhc_gen_specs "$REPLY"; subspecs=( "${reply[@]}" )
      (( $#subspecs > 1 )) || continue
      (( nsub++ ))
      out+="      (${(q)sub})"$'\n'"        _arguments -s -S"
      for n in $subspecs; do out+=" \\"$'\n'"          ${(qq)n}"; done
      out+=" && ret=0 ;;"$'\n'
    done
    out+="      (*) _default && ret=0 ;;"$'\n'"    esac ;;"$'\n'"esac"$'\n'"return ret"$'\n'
  fi
  if (( print )); then print -rn -- "$out"; return 0; fi
  _zhc_completions_dir; dir=$REPLY
  if [[ -e $dir/_$name ]]; then
    print -u2 "zhc: $dir/_$name exists; remove it first (or: zhc generate --print $name)"; return 1
  fi
  _zhc_mkdir $dir || { print -u2 "zhc: can't create $dir"; return 1 }
  print -rn -- "$out" >| $dir/_$name || return 1
  (( ${fpath[(Ie)$dir]} )) || fpath=( $dir $fpath )
  unfunction _$name 2>/dev/null
  autoload -Uz _$name
  compdef _$name $name
  print -r -- "wrote $dir/_$name (${#specs} specs${cmds:+, ${#cmds} subcommands, options for $nsub of them}; source: $src); remove the file to undo"
}

# zhc doctor: what this plugin can use here, and the settings in effect
_zhc_doctor() {
  setopt localoptions extendedglob
  local v c dir
  local -a dirs
  autoload -Uz is-at-least
  print -r -- "zsh:          $ZSH_VERSION${${(M)${:-$(is-at-least 5.9 || print x)}:#x}:+ (before 5.9: --opt[=ARG] is read as a plain option)}"
  (( $+functions[compdef] )) && print "compinit:     loaded" || print "compinit:     NOT loaded (run compinit before sourcing the plugin)"
  [[ ${_comps[-default-]} == _zhc_default ]] && print "plugin:       handles commands without a completion (-default-)" \
    || print -r -- "plugin:       -default- is ${_comps[-default-]:-unset} (source the plugin after compinit, and after other plugins that set it)"
  print "programs:"
  for c in man timeout gtimeout bwrap sandbox-exec; do
    printf '  %-12s %s\n' "$c" "${commands[$c]:-not found}"
  done
  _zhc_man_mode ':zhc:cmd:-'; print -r -- "man:          $REPLY (only: man pages and fish files, nothing is run)"
  zstyle -s ':zhc:cmd:-' sandbox v || v=yes
  if [[ $v == (yes|true|on|1) ]]; then
    _zhc_sandbox && print -r -- "sandbox:      yes, works (${reply[1]:t})" || print "sandbox:      yes, but none works here (install bubblewrap): --help is never run"
  else
    print "sandbox:      no (--help runs unsandboxed when allowed)"
  fi
  zstyle -T ':zhc:cmd:-' fish && v=yes || v=no
  _zhc_fish_dirs ':zhc:cmd:-'
  for dir in ${~reply}; do [[ -d $dir ]] && dirs+=( $dir ); done
  print -r -- "fish:         $v (${#dirs} of ${#reply} directories exist${dirs:+: ${(j:, :)dirs}})"
  zstyle -T ':zhc:cmd:-' tldr && v=yes || v=no
  _zhc_tldr_dirs ':zhc:cmd:-'; dirs=()
  for dir in ${~reply}; do [[ -d $dir ]] && dirs+=( $dir ); done
  print -r -- "tldr:         $v (${#dirs} of ${#reply} page directories exist${dirs:+: ${(j:, :)dirs}})"
  zstyle -s ':zhc:' cache-dir dir || dir=${XDG_CACHE_HOME:-$HOME/.cache}/zsh-help-complete
  dir=${~dir}
  print -r -- "cache:        $dir (${#${(@f)"$(print -l $dir/*(N.))"}:#} files)"
  _zhc_completions_dir
  print -r -- "completions:  $REPLY (${#${(@f)"$(print -l $REPLY/_*(N.))"}:#} files from install-completion/generate)"
  print -r -- "LANG:         ${LC_ALL:-${LC_MESSAGES:-${LANG:-unset}}}"
  _zhc_conflicts
  local -a lines=( "${(@)reply}" ) fixes=( "${(@)_zhc_cfix}" )
  local -i i
  if (( $#lines )); then
    print -r -- "conflicts:    $(( $#lines / 2 )) (other completion settings that hide or slow down this plugin; to turn them off:)"
    for (( i = 1; i <= $#fixes; i++ )); do
      print -rl -- "${lines[2*i-1]}" "${lines[2*i]}"
      # In a terminal, offer to turn it off for the plugin: done now and in
      # each new shell (after ~/.zshrc), kept in the "fixes" file
      [[ -n ${fixes[i]} && -t 0 && -t 1 ]] || continue
      if read -q "?    turn it off now and in new shells? [y/N] "; then
        print; _zhc_fix_add ${fixes[i]}
        print "    turned off (undo: zhc fixes clear)"
      else
        print
      fi
    done
  else
    print "conflicts:    none"
  fi
  _zhc_fixes_file
  [[ -s $REPLY ]] && print -r -- "fixes:        $(wc -l < $REPLY | tr -d ' ') turned off by zhc doctor ($REPLY; undo: zhc fixes clear)"
  return 0
}

# REPLY = the file of conflicts turned off with zhc doctor (next to the
# decisions file)
_zhc_fixes_file() {
  _zhc_decisions_file
  REPLY=${REPLY:h}/fixes
}

# Records a fix ("gnu <command>...", "completer", "options", "default") and
# applies it now
_zhc_fix_add() {
  local f
  _zhc_fixes_file; f=$REPLY
  mkdir -p -- ${f:h} 2>/dev/null
  print -r -- "$*" >> $f
  _zhc_fix_apply "$*"
}

# Applies one fix line
_zhc_fix_apply() {
  local -a w=( ${=1} ) c
  local cmd
  case $w[1] in
    (gnu)
      for cmd in ${w[2,-1]}; do
        [[ ${_comps[$cmd]} == _gnu_generic ]] && compdef -d $cmd
      done ;;
    (completer)
      zstyle -g c ':completion:*' completer || c=( _complete _ignored )
      (( ${c[(Ie)_zhc_fallback]} )) && return
      if (( ${c[(Ie)_complete]} )); then
        c[${c[(Ie)_complete]}]=( _complete _zhc_fallback )
      else
        c=( _complete _zhc_fallback $c )
      fi
      zstyle ':completion:*' completer $c ;;
    (options)
      zstyle ':completion:*:*:*:options' command '-_zhc_run' ;;
    (default)
      compdef _zhc_default -default- ;;
  esac
}

# Applies the recorded fixes once, before the first prompt: after ~/.zshrc,
# so settings made after the plugin was loaded are turned off too
_zhc_fixes_hook() {
  add-zsh-hook -d precmd _zhc_fixes_hook
  local f line
  _zhc_fixes_file; f=$REPLY
  [[ -r $f ]] || return 0
  while IFS= read -r line; do
    [[ -n $line ]] && _zhc_fix_apply "$line"
  done < $f
  return 0
}
autoload -Uz add-zsh-hook
add-zsh-hook precmd _zhc_fixes_hook

# zstyle warm-on-start N: before the first prompt, zhc warm N in the
# background, silently, at most once a day (the cache's .warm file says
# when it last did). Off by default. Nothing is run but zsh and man.
_zhc_warm_hook() {
  setopt localoptions extendedglob
  add-zsh-hook -d precmd _zhc_warm_hook
  local n dir
  zstyle -s ':zhc:' warm-on-start n && [[ $n == <1-> ]] || return 0
  zstyle -s ':zhc:' cache-dir dir || dir=${XDG_CACHE_HOME:-$HOME/.cache}/zsh-help-complete
  dir=${~dir}
  [[ -n $dir/.warm(#qNmh-24) ]] && return 0
  _zhc_mkdir $dir && : >| $dir/.warm 2>/dev/null
  ( _zhc_warm $n >/dev/null 2>&1 &! )
  return 0
}
add-zsh-hook precmd _zhc_warm_hook

# Once, before the first prompt of the first interactive shell with the
# plugin and no zhc setup file: a line pointing to zhc setup. The
# .setup-hint file next to it says it was shown. zstyle setup-hint no.
_zhc_setup_hint() {
  add-zsh-hook -d precmd _zhc_setup_hint
  [[ -o interactive ]] || return 0
  zstyle -T ':zhc:' setup-hint || return 0
  local d=${XDG_CONFIG_HOME:-$HOME/.config}/zsh-help-complete
  [[ -e $d/config.zsh || -e $d/.setup-hint ]] && return 0
  _zhc_mkdir $d && : >| $d/.setup-hint 2>/dev/null || return 0
  print -r -- "zsh-help-complete: run 'zhc setup' to choose the main settings (shown once)"
  return 0
}
add-zsh-hook precmd _zhc_setup_hint

# Other completion settings that work against this plugin, for zhc doctor:
# reply gets, for each, a line saying what it is and one saying how to turn
# it off; _zhc_cfix, for each, how zhc can turn it off itself (empty: only by
# hand). Nothing is changed here.
typeset -ga _zhc_cfix
_zhc_conflicts() {
  setopt localoptions extendedglob
  reply=() _zhc_cfix=()
  local f v src
  local -a c cmds u=( ${(u)_zhc_sources} )
  # The plugin loaded twice, or two copies of it
  if (( ${#_zhc_sources} > 1 )); then
    if (( $#u > 1 )); then
      reply+=( "  - two copies of the plugin are loaded: ${(j:, :)u}"
               "    keep one: remove the other from ~/.zshrc or your plugin manager" )
      _zhc_cfix+=( '' )
    else
      reply+=( "  - the plugin is loaded ${#_zhc_sources} times (${_zhc_sources[1]})"
               "    source it once: remove the extra line from ~/.zshrc or your plugin manager" )
      _zhc_cfix+=( '' )
    fi
  fi
  # Another completer for commands without a completion (-default-)
  f=${_comps[-default-]}
  if [[ -n $f && $f != _zhc_default ]]; then
    src=${${(M)$(whence -v $f 2>/dev/null):#* from *}##* from }
    (( $+functions_source )) && src=${functions_source[$f]:-$src}
    [[ $src == /* ]] || src=
    reply+=( "  - -default- (commands without a completion) is $f${src:+ ($src)}, not this plugin"
             "    load the plugin after what sets it (or remove that)" )
    _zhc_cfix+=( default )
  fi
  # Commands sent to _gnu_generic: it only reads --help, while the plugin
  # reads man pages and fish files first (nothing run) and knows values
  for f v in ${(kv)_comps}; do
    [[ $v == _gnu_generic && $f != -* ]] && cmds+=( $f )
  done
  if (( $#cmds )); then
    cmds=( ${(o)cmds} )
    reply+=( "  - ${#cmds} command(s) set to _gnu_generic (it only reads --help): ${(j: :)cmds[1,10]}${${cmds[11]:+ ...}}"
             "    let the plugin read them (man page, fish file, values): remove that compdef line from ~/.zshrc, or compdef -d ${(j: :)cmds}" )
    _zhc_cfix+=( "gnu ${(j: :)cmds}" )
  fi
  # The options command style, through which _arguments runs --help: set
  # over by something else, it is run without asking and unsandboxed
  zstyle -s ':completion::complete:zhc-check:-:options' command v
  if [[ $v != -_zhc_run ]]; then
    reply+=( "  - the completion style ':completion:*:*:*:options' command is '${v:-unset}', not '-_zhc_run': --help is run without asking, and unsandboxed"
             "    remove the zstyle that sets it, or load the plugin after it" )
    _zhc_cfix+=( options )
  fi
  # The completer list: _zhc_fallback dropped by a completer style set later
  zstyle -s ':zhc:cmd:-' fallback v || v=yes
  if [[ $v == (yes|true|on|1) ]]; then
    zstyle -g c ':completion:*' completer || c=( _complete _ignored )
    if (( ! ${c[(Ie)_zhc_fallback]} )); then
      reply+=(
        "  - the completer list ($c) has no _zhc_fallback: when a command's own completion finds no options, nothing steps in"
        "    add it after _complete: zstyle ':completion:*' completer ${${c/_complete/_complete _zhc_fallback}:-_complete _zhc_fallback _ignored}" )
      _zhc_cfix+=( completer )
    fi
  fi
}

# zhc allow|deny|forget <command>...  zhc list  zhc cache [list|prune|clear]
# zhc explain <command> [subcommand...]  zhc install-completion <command>
# zhc generate [--print] <command>  zhc doctor
# The shell histories (zsh: $HISTFILE or ~/.zsh_history; bash:
# $HISTFILE_BASH or ~/.bash_history; fish: fish_history; the last 10000
# lines of each): how often each command was used (_zhc_hist_cmds) and,
# for each command and "command subcommand", its options and their values,
# most used first (_zhc_hist_opts, _zhc_hist_vals, NUL-separated). Read
# again when the files changed (size, time), which is looked at once a
# minute at most. A line's command is its first word after "sudo", "env",
# "time" and the like and VAR=value assignments; "--opt=value" counts as
# --opt. zstyle history-files replaces the list of files. Only read, here.
typeset -gA _zhc_hist_cmds _zhc_hist_opts _zhc_hist_vals
typeset -g _zhc_hist_stamp
typeset -gi _zhc_hist_checked=-1000
_zhc_history_load() {
  setopt localoptions extendedglob
  (( SECONDS - _zhc_hist_checked < 60 )) && return
  _zhc_hist_checked=$SECONDS
  local f line w k o v stamp=
  local -i i
  local -a files words lines
  local -A oc vc
  if ! zstyle -a ':zhc:' history-files files; then
    files=( ${HISTFILE:-$HOME/.zsh_history} ${HISTFILE_BASH:-$HOME/.bash_history}
            ${XDG_DATA_HOME:-$HOME/.local/share}/fish/fish_history )
  fi
  for f in ${(u)~files}; do _zhc_stamp $f; stamp+="$f|$REPLY;"; done
  [[ $stamp == "$_zhc_hist_stamp" ]] && return
  _zhc_hist_stamp=$stamp
  _zhc_hist_cmds=() _zhc_hist_opts=() _zhc_hist_vals=()
  for f in ${(u)~files}; do
    [[ -r $f && -f $f ]] || continue
    # (zsh writes "metafied" bytes; a line that isn't text is skipped)
    lines=( "${(@f)$(<$f)}" )
    for line in "${(@)lines[$(( $#lines > 10000 ? $#lines - 9999 : 1 )),-1]}"; do
      case $line in
        (\#[0-9]*) continue ;;                 # bash timestamps
        (": "<->:<->\;*) line=${line#*\;} ;;   # zsh extended history
        ("- cmd: "*) line=${line#- cmd: } ;;   # fish
        ("  "*|"- "*) continue ;;              # fish's other fields
      esac
      words=( ${=line} )
      while (( $#words )) && [[ $words[1] == ([A-Za-z_][A-Za-z0-9_]#=*|sudo|doas|env|time|nohup|nice|command|exec|builtin|noglob|-*) ]]; do
        shift words
      done
      w=${words[1]}
      [[ $w == [[:alnum:]][[:alnum:]_.+-]# ]] || continue
      (( _zhc_hist_cmds[$w]++ ))
      # its options, for the command and for "command subcommand"
      k=$w
      [[ $words[2] == [[:alnum:]][[:alnum:]_.:-]# ]] && k+=" $words[2]"
      for (( i = 2; i <= $#words; i++ )); do
        o=$words[i]
        [[ $o == -- ]] && break
        [[ $o == -* ]] || continue
        # its value: "--opt=value", or the next word (whether the option
        # takes one is checked when it is offered)
        if [[ $o == *=* ]]; then v=${o#*=}
        elif [[ $words[i+1] != (-*|) ]]; then v=$words[i+1]
        else v=
        fi
        o=${o%%=*}
        [[ $o == -(-|)[[:alnum:]][[:alnum:]_-]# ]] || continue
        (( oc[$w|$o]++ ))
        [[ $k != $w ]] && (( oc[$k|$o]++ ))
        if [[ -n $v && $#v -le 60 && $v != *[\$\`\"\'\\\|\;\&\<\>\(\)]* ]]; then
          (( vc[$w|$o|$v]++ ))
          [[ $k != $w ]] && (( vc[$k|$o|$v]++ ))
        fi
      done
    done
  done
  # per command, its options most used first
  local -A per
  for k in ${(k)oc}; do
    per[${k%|*}]+="${(l:8::0:)oc[$k]} ${k##*|}"$'\0'
  done
  for k in ${(k)per}; do
    _zhc_hist_opts[$k]=${(pj:\0:)${${(On)${(ps:\0:)per[$k]}}#* }}
  done
  # per command and option, the values given to it, most used first
  per=()
  for k in ${(k)vc}; do
    per[${k%|*}]+="${(l:8::0:)vc[$k]} ${k##*|}"$'\0'
  done
  for k in ${(k)per}; do
    _zhc_hist_vals[$k]=${(pj:\0:)${${(On)${(ps:\0:)per[$k]}}#* }}
  done
}

# The values given before (in the shell histories) to the option whose value
# is being completed ("--env <Tab>", "--env=<Tab>"), offered first as a
# group of their own ("used before"): at most 5, only if the help or man
# page ($1) shows the option takes a value. zstyle history-values no.
_zhc_history_values() {
  setopt localoptions extendedglob
  local text=$1 key=$2 ctx=$3 o v
  local -a vals
  zstyle -T $ctx history-values || return 1
  [[ $PREFIX == -* && $PREFIX != --*=* ]] && return 1
  if [[ $PREFIX == (#b)(--[[:alnum:]][[:alnum:]_-]#)=* ]]; then o=$match[1]
  elif (( CURRENT > 2 )) && [[ $words[CURRENT-1] == -(-|)[[:alnum:]][[:alnum:]_-]# ]]; then o=$words[CURRENT-1]
  else return 1
  fi
  _zhc_history_load
  local hk="$key|$o"
  [[ -n ${_zhc_hist_vals[$hk]} ]] || return 1
  # the option takes a value: "--opt=X", "--opt[=X]", "--opt X", "--opt <x>", "-o FILE"
  local tp="*[[:space:],]${(b)o}(=|\\[=|[ ]<|[ ]\\{|[ ][A-Z][A-Z0-9_-]#(|[[:space:],]*))*"
  [[ $text == ${~tp} ]] || return 1
  [[ $PREFIX == --*=* ]] && compset -P '*='
  for v in ${(ps:\0:)_zhc_hist_vals[$hk]}; do
    (( $#vals >= 5 )) && break
    [[ $v == ${PREFIX}* ]] && vals+=( $v )
  done
  (( $#vals )) || return 1
  local expl
  _wanted -V history-values expl 'used before' compadd -- $vals
}

# reply = the commands in the shell histories, most used first
_zhc_history_cmds() {
  setopt localoptions extendedglob
  _zhc_history_load
  reply=( ${(k)_zhc_hist_cmds} )
  # most used first, then by name
  reply=( ${${(On)${(@)reply/(#m)*/${(l:8::0:)_zhc_hist_cmds[$MATCH]} $MATCH}}#* } )
}

# The options of the command being completed (with its subcommands, $@)
# used most in the shell histories, offered first as a group of their own
# ("used most") when the word is "-" or "--": at most 5 (zstyle
# history-options: a number, or no), and only options its help or man page
# ($1) has.
_zhc_history_offer() {
  setopt localoptions extendedglob
  local text=$1 key=$2 ctx=$3 n o
  local -a opts
  zstyle -s $ctx history-options n || n=5
  [[ $n == <1-> ]] || return 1
  [[ $PREFIX == (-|--) && -z $SUFFIX ]] || return 1
  _zhc_history_load
  [[ -n $_zhc_hist_opts[$key] ]] || return 1
  # (an option must be one the text names: no typos, no other tool's)
  local -A known
  for o in ${(M)${=${text//[,=\[\]\(\)<>|\/]/ }}:#-*}; do known[$o]=1; done
  for o in ${(ps:\0:)_zhc_hist_opts[$key]}; do
    (( $#opts >= n )) && break
    [[ $o == ${PREFIX}* ]] && (( ${+known[$o]} )) || continue
    opts+=( $o )
  done
  (( $#opts )) || return 1
  local expl
  _wanted -V history-options expl 'used most' compadd -Q -- $opts
}

# zhc warm [N]: read now what the first Tab would read, for the N (50)
# commands of the shell histories used most that have no completion of their
# own: their man page, fish file or tldr page, kept in the cache with what is
# parsed from it (.specs). Nothing is run, whatever the man style.
_zhc_warm() {
  setopt localoptions extendedglob
  local -i max=${1:-50} done=0 found=0
  local c text tid tfile tkey v
  local -a sargs vargs
  [[ $max == <1-> ]] || { print -u2 "usage: zhc warm [N]"; return 2 }
  _zhc_history_cmds
  for c in $reply; do
    (( done >= max )) && break
    (( $+commands[$c] )) || continue
    [[ -z ${_comps[$c]} || ${_comps[$c]} == _zhc_default ]] || continue
    zstyle -s ":zhc:cmd:$c" enabled v || v=yes
    [[ $v == (yes|true|on|1) ]] || continue
    (( done++ ))
    _zhc_static $c || continue
    text=$REPLY tid=$_zhc_tid tfile=$_zhc_tfile tkey=$_zhc_tkey
    (( found++ ))
    _zhc_specs_load "$tid" "$tfile" "$tkey" && continue
    if [[ -n $tid ]] && (( ! ${+_zhc_vs_sargs[$tid]} )); then
      sargs=() vargs=()
      _zhc_value_specs "$text"
      _zhc_memo_full _zhc_vs_sargs _zhc_vs_vargs
      _zhc_vs_sargs[$tid]=${(pj:\0:)sargs} _zhc_vs_vargs[$tid]=${(pj:\0:)vargs}
    fi
    _zhc_specs_save "$text" "$tid" "$tfile" "$tkey"
  done
  print -r -- "warm: $found of the $done most used commands without a completion of their own have a man page, fish file or tldr page; read and kept"
}

# zhc setup [command]: a few questions about the main settings, answered
# with a number, or a list of words (Enter keeps the current answer, marked
# *); the answers are written as zstyle lines to
# ~/.config/zsh-help-complete/config.zsh, which the plugin reads when it is
# loaded, and apply at once. With a command, the questions that can be set
# per command, for it alone (context :zhc:cmd:<command>); the lines of the
# other contexts in the file are kept. zhc setup reset removes the file.
# Questions: [style, scope (all: also per command; global: only for all),
# question, value:label... or "words"]; the value "-" is the default (no
# line written).
_zhc_setup() {
  setopt localoptions extendedglob
  local f=${XDG_CONFIG_HOME:-$HOME/.config}/zsh-help-complete/config.zsh
  if [[ $1 == reset ]]; then
    command rm -f -- $f && print -r -- "removed $f (new shells use the defaults and your ~/.zshrc)"
    return
  fi
  (( $# <= 1 )) && [[ $1 != -* ]] || { print -u2 "usage: zhc setup [command] | zhc setup reset"; return 2 }
  local cmd=$1 ctx gctx look qctx
  local -a lines q keep cur edited defs
  local mode ans style v mark line
  local -i i k sel
  if [[ -n $cmd ]]; then
    ctx=":zhc:cmd:$cmd" look=":zhc:cmd:$cmd" edited=( $ctx )
    print -r -- "zsh-help-complete setup for $cmd alone (the default: as for all commands). Enter keeps the current answer (*)."
  else
    ctx=':zhc:*' gctx=':zhc:' look=':zhc:cmd:-' edited=( ':zhc:*' ':zhc:' )
    print -r -- "zsh-help-complete setup: Enter keeps the current answer (*). For one command: zhc setup <command>."
  fi
  zstyle -s $look man mode || mode=only
  local -a qs=(
    "man|all|Commands without a man page, fish file or tldr page:|-:complete nothing for them; never run a program (default)|yes:run their --help to read their options (sandboxed, asking first)|no:always run --help, even with a man page"
    "ask|all|Before running a program's --help for the first time:|-:ask (default)|no:don't ask"
    "sandbox|all|Run --help in a sandbox (read-only, no network)?|-:yes (default; nothing is run without one)|no:no, run it as it is"
    "timeout|all|Seconds a --help may take:|-:5 (default)|2:2|10:10"
    "denylist|global|Commands never to run with --help, besides the built-in list (words; - for none):|words"
    "history-options|all|Options you use most (from your shell histories) first:|-:the 5 used most (default)|3:the 3 used most|no:no"
    "history-values|all|Values you gave an option before (shell histories) first:|-:yes (default)|no:no"
    "warm-on-start|global|Read the man pages of the commands you use most when a shell starts:|-:no (default)|20:the 20 used most, in the background, once a day|50:the 50 used most, in the background, once a day"
    "deprecated|all|Deprecated and obsolete options:|-:leave them out (default)|show:offer them too"
    "max-desc|all|Long descriptions:|-:show them whole (default)|80:cut to the first sentence and 80 characters|120:cut to the first sentence and 120 characters"
    "option-groups|all|The heading an option is under (Network options), before its description:|-:no (default)|yes:yes"
    "environment|all|Environment variables before a command (RSYNC_<Tab> rsync):|-:complete them (default)|no:don't"
    "fish|all|fish completion files:|-:read them (default)|no:don't"
    "tldr|all|tldr pages (from a tldr client's cache):|-:read them (default)|no:don't"
    "cache|all|Keep what is read in files (~/.cache/zsh-help-complete), so new shells are fast:|-:yes (default)|no:no"
  )
  for v in $qs; do
    q=( "${(@s:|:)v}" ); style=$q[1]
    [[ -n $cmd && $q[2] == global ]] && continue
    # (warm-on-start is read in the context :zhc:)
    [[ $style == warm-on-start ]] && qctx=$gctx || qctx=$ctx
    # (asking, the sandbox, timeouts and the denylist matter only when
    # programs may be run)
    [[ $style == (ask|sandbox|timeout|denylist) && $mode == only ]] && continue
    print -rl -- "" "$q[3]"
    if [[ $q[4] == words ]]; then
      zstyle -a $look $style cur || cur=()
      print -rn -- "words [${cur:-none}]: "
      read -r ans || ans=
      if [[ -z $ans ]]; then (( $#cur )) && lines+=( "zstyle ${(q)qctx} $style ${(j: :)${(@q)cur}}" )
      elif [[ $ans != - ]]; then lines+=( "zstyle ${(q)qctx} $style ${(j: :)${(@q)${=ans}}}" )
      fi
      continue
    fi
    # the current answer: what this context has ("-" when nothing of its own)
    v=-
    if [[ -n $cmd ]]; then
      defs=( ${(f)"$(zstyle -L $qctx $style)"} )
      (( $#defs )) && zstyle -s $qctx $style v
    else
      zstyle -s ${${qctx:#:zhc:}:+$look}${${(M)qctx:#:zhc:}:+:zhc:} $style v || v=-
    fi
    sel=0
    for (( i = 4; i <= $#q; i++ )); do
      k=$(( i - 3 ))
      mark=
      [[ ${q[i]%%:*} == $v ]] && sel=$k mark='  *'
      print -r -- "  $k) ${q[i]#*:}$mark"
    done
    (( sel )) || sel=1
    while true; do
      print -rn -- "choice [$sel]: "
      read -r ans || ans=
      [[ -z $ans ]] && ans=$sel
      [[ $ans == <1-> ]] && (( ans <= $#q - 3 )) && break
      print -r -- "  a number from 1 to $(( $#q - 3 ))"
    done
    v=${q[ans + 3]%%:*}
    if [[ $style == man ]]; then
      if [[ $v != - ]]; then mode=$v
      elif [[ -z $cmd ]]; then mode=only
      else zstyle -s ':zhc:cmd:-' man mode || mode=only
      fi
    fi
    [[ $v == - ]] || lines+=( "zstyle ${(q)qctx} $style ${(q)v}" )
  done
  # the file: its lines for other contexts, and these
  if [[ -r $f ]]; then
    for line in "${(@f)$(<$f)}"; do
      [[ $line == zstyle\ * ]] || continue
      (( ${edited[(Ie)${(Q)${(z)line}[2]}]} )) || keep+=( "$line" )
    done
  fi
  _zhc_mkdir ${f:h} || { print -u2 "zhc: can't write $f"; return 1 }
  { print -r -- "# Written by zhc setup ($(date +%F)); zhc setup changes it, zhc setup reset removes it"
    print -rl -- $keep $lines } >| $f
  # now, in this shell too: the styles asked about as the file says
  for v in $qs; do
    q=( "${(@s:|:)v}" )
    for line in $edited; do zstyle -d $line $q[1]; done
  done
  source $f
  print -rl -- "" "Written to $f (read when the plugin is loaded):"
  (( $#lines )) && print -rl -- "  "$^lines || print -r -- "  (all defaults${cmd:+ for $cmd})"
  print -r -- "zstyle lines in your ~/.zshrc after the plugin is loaded still win."
}

# zhc stats: what is in the cache (man pages, help output, parsed .specs,
# their size), the answers given, and what this shell has read from where.
_zhc_stats() {
  setopt localoptions extendedglob
  local dir f line
  local -i nman=0 nhelp=0 nspecs=0 bytes=0 nallow=0 ndeny=0
  local -a st
  zstyle -s ':zhc:' cache-dir dir || dir=${XDG_CACHE_HOME:-$HOME/.cache}/zsh-help-complete
  dir=${~dir}
  zmodload -F zsh/stat b:zstat 2>/dev/null
  for f in $dir/*(N.); do
    case ${f:t} in
      (*.specs) (( nspecs++ )) ;;
      (man%*)   (( nman++ )) ;;
      (*)       (( nhelp++ )) ;;
    esac
    zstat -A st +size -- $f 2>/dev/null && (( bytes += st[1] ))
  done
  print -r -- "cache:        $dir"
  print -r -- "  man pages:    $nman"
  print -r -- "  help output:  $nhelp"
  print -r -- "  parsed:       $nspecs (.specs: the first Tab in a new shell reads these)"
  print -r -- "  size:         $(( (bytes + 1023) / 1024 )) KB"
  _zhc_decisions_file
  if [[ -r $REPLY ]]; then
    for line in "${(@f)$(<$REPLY)}"; do
      case $line in (allow$'\t'*) (( nallow++ )) ;; (deny$'\t'*) (( ndeny++ )) ;; esac
    done
  fi
  print -r -- "answers:      $nallow allowed, $ndeny denied ($REPLY)"
  print -r -- "this shell:   ${#_zhc_man_cache} man pages, ${#_zhc_fish_cache} fish files, ${#_zhc_tldr_cache} tldr pages read; ${#_zhc_vs_sargs} texts parsed"
}

zhc() {
  setopt localoptions extendedglob
  local action=$1 c dir; (( $# )) && shift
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
    explain)
      (( $# )) || { print -u2 "usage: zhc explain <command> [subcommand...]"; return 2 }
      _zhc_explain "$@" ;;
    install-completion)
      (( $# == 1 )) || { print -u2 "usage: zhc install-completion <command>"; return 2 }
      _zhc_install_completion "$1" ;;
    generate)
      _zhc_generate "$@" ;;
    doctor)
      _zhc_doctor ;;
    stats)
      _zhc_stats ;;
    warm)
      _zhc_warm "$@" ;;
    setup)
      _zhc_setup "$@" ;;
    cache)
      zstyle -s ':zhc:' cache-dir dir || dir=${XDG_CACHE_HOME:-$HOME/.cache}/zsh-help-complete
      dir=${~dir}
      case $1 in
        (list|'')
          local f
          for f in $dir/^*.specs(N.); do
            print -r -- "${${${f:t}//\%\%/ }//\%//}"
          done ;;
        (prune)
          # Entries whose command or man page file is gone, and entries in
          # an older format (they would be read again anyway); what was read
          # from an entry (.specs) goes with it, or when the plugin changed
          local f k p
          local -i n=0 total=0
          for f in $dir/^*.specs(N.) $dir/*.specs(N.); do
            (( total++ ))
            k=; { read -r k } < $f 2>/dev/null
            if [[ $f == *.specs ]]; then
              [[ $k == "s1|$_zhc_plugin_stamp|"* && -e ${f%.specs} ]] && continue
            else
              p=${${k#*|}%%|*}
              [[ $k == (v2|m3)\|* && -n $p && -e $p ]] && continue
            fi
            command rm -f -- $f && (( n++ ))
          done
          print -r -- "removed $n of $total cache entries" ;;
        (clear)
          command rm -rf -- $dir && print -r -- "removed $dir" ;;
        (*) print -u2 "usage: zhc cache [list|prune|clear]"; return 2 ;;
      esac ;;
    clear-cache)
      zhc cache clear ;;
    fixes)
      # conflicts turned off with zhc doctor
      local ff; _zhc_fixes_file; ff=$REPLY
      case $1 in
        (list|'') [[ -s $ff ]] && print -r -- "$(<$ff)" || print "no fixes (zhc doctor offers them)" ;;
        (clear)
          command rm -f -- $ff
          print "fixes cleared: new shells keep your settings as they are" ;;
        (*) print -u2 "usage: zhc fixes [list|clear]"; return 2 ;;
      esac ;;
    *)
      print -u2 "usage: zhc allow|deny|forget <command>...  |  zhc list  |  zhc explain <command> [subcommand...]"
      print -u2 "       zhc install-completion <command>  |  zhc generate [--print] <command>"
      print -u2 "       zhc cache [list|prune|clear]  |  zhc doctor  |  zhc stats  |  zhc warm [N]  |  zhc setup [reset]  |  zhc fixes [list|clear]"
      return 2 ;;
  esac
}

# reply = "name:description" for each subcommand a help text lists, in
# sections like "Commands:", "Available Commands:" or argparse's
# "positional arguments:" with a "{a,b}" line. _zhc_names = names and
# aliases ("run, r", "update|upgrade"). Only lines with the indentation of
# the first entry count, so wrapped descriptions are not taken as names.
typeset -ga _zhc_names
# Man page section names, also as translated man pages have them (German,
# French, Spanish, Portuguese, Italian, Dutch, Polish, Turkish, Russian,
# Ukrainian, Japanese, Chinese, Korean)
typeset -g _zhc_h_synopsis='(SYNOPSIS|ÜBERSICHT|SINOPSIS|SINOPSE|SINOSSI|SAMENVATTING|SKŁADNIA|SÖZDİZİMİ|SÖZDİZİM|ÖZET|KULLANIM|ОБЗОР|СИНТАКСИС|СИНОПСИС|ВИКОРИСТАННЯ|書式|概要|用法|사용법|개요)'
typeset -g _zhc_h_commands='(COMMANDS|BEFEHLE|KOMMANDOS|COMMANDES|ÓRDENES|ORDENES|COMANDOS|COMANDI|OPDRACHTEN|POLECENIA|KOMUTLAR|КОМАНДЫ|КОМАНДИ|コマンド|命令|명령)'
typeset -g _zhc_h_env='(ENVIRONMENT|ENVIRONMENT VARIABLES|UMGEBUNG|UMGEBUNGSVARIABLEN|ENVIRONNEMENT|VARIABLES D.ENVIRONNEMENT|ENTORNO|VARIABLES DE ENTORNO|AMBIENTE|VARIÁVEIS DE AMBIENTE|VARIABILI D.AMBIENTE|OMGEVING|OMGEVINGSVARIABELEN|ŚRODOWISKO|ZMIENNE ŚRODOWISKOWE|ORTAM|ORTAM DEĞİŞKENLERİ|ОКРУЖЕНИЕ|ПЕРЕМЕННЫЕ ОКРУЖЕНИЯ|СЕРЕДОВИЩЕ|ЗМІННІ СЕРЕДОВИЩА|環境変数|环境|环境变量|환경|환경 변수)'

# reply = "NAME:description" for each environment variable a help text
# describes: in a man page's ENVIRONMENT section, or a help output's
# "Environment variables:" one. A name starts an entry at the indentation of
# the first one: alone, before its description, or a list ("A, B"). It is
# written in capitals or has an underscore ("http_proxy"), so the prose at
# the start of the section ("The environment variables can ...") isn't
# taken for one. $2 names the text, to keep the result for the session.
typeset -gA _zhc_ev_reply
_zhc_envvars() {
  setopt localoptions extendedglob
  if [[ -n $2 ]] && (( ${+_zhc_ev_reply[$2]} )); then
    reply=( ${(ps:\0:)_zhc_ev_reply[$2]} ); return
  fi
  local line ind n desc
  local -a names
  local -i in=0
  local -A seen
  reply=()
  for line in "${(@f)1}"; do
    if [[ $line == [^[:space:]]* ]]; then   # a header starts or ends the section
      [[ $line == ${~_zhc_h_env}[[:space:]]# || $line == (#i)(environment|environment variables|env vars):[[:space:]]# ]] \
        && in=1 || in=0
      ind=
      continue
    fi
    (( in )) || continue
    # the description of the entry before, on the next line
    if [[ -n $ind && $line == ${ind}[[:space:]]##[^[:space:]]* ]]; then
      [[ ${reply[-1]} == *: ]] && reply[-1]+=${line##[[:space:]]#}
      continue
    fi
    [[ $line == (#b)([[:space:]]##)([A-Za-z_][A-Za-z0-9_]#((,[[:space:]]#|[[:space:]]##or[[:space:]]##)[A-Za-z_][A-Za-z0-9_]#)#)(|[[:space:]]*) ]] || continue
    [[ -z $ind || $match[1] == $ind ]] || continue
    # a sentence about a variable ("http_proxy is an exception ...")
    [[ $match[5] == ' '[a-z]* ]] && continue
    names=( ${(s:,:)${${match[2]//[[:space:]]##or[[:space:]]##/,}//[[:space:]]/}} )
    desc=${${match[5]##[[:space:]]#}//:/-}
    # names only: in capitals or with an underscore, and not a word of prose
    # ("EDITOR The name" is a name and its description; "Using an ..." isn't)
    names=( ${(M)names:#([A-Z_][A-Z0-9_]##|*_*)} )
    (( $#names )) || continue
    [[ -z $ind ]] && ind=$match[1]
    # (a description is a sentence; a value pattern after the name is not)
    [[ $desc == ([\[\<\{]*|) ]] && desc=
    for n in $names; do
      (( ${+seen[$n]} )) && continue
      seen[$n]=1
      reply+=( "$n:$desc" )
    done
  done
  if [[ -n $2 ]]; then
    _zhc_memo_full _zhc_ev_reply
    _zhc_ev_reply[$2]=${(pj:\0:)reply}
  fi
}
#
# Each Tab asks again about the same text (once per subcommand level): with
# the text's name ($2, from _zhc_tid) the result is kept for the session.
typeset -gA _zhc_cm_reply _zhc_cm_names
_zhc_commands() {
  if [[ -n $2 ]] && (( ${+_zhc_cm_reply[$2]} )); then
    reply=( ${(ps:\0:)_zhc_cm_reply[$2]} ) _zhc_names=( ${(ps:\0:)_zhc_cm_names[$2]} )
    return
  fi
  _zhc_commands_parse "$1"
  [[ -n $2 ]] || return 0
  _zhc_memo_full _zhc_cm_reply _zhc_cm_names
  _zhc_cm_reply[$2]=${(pj:\0:)reply} _zhc_cm_names[$2]=${(pj:\0:)_zhc_names}
}

# What is read from a text (its subcommands, argument kinds and option
# specs) is also kept in a file next to the text's cache file ($3.specs),
# so a new shell needn't read the text again (for a long man page that
# takes most of the first Tab). Its first line says what it was read from:
# the plugin file and the cache file as they were (their stamps) and the
# cache file's key; then one line per memo table entry, then "end".
# _zhc_specs_load: puts what is kept for the text named $1 (file $2, key
# $3) in the memo tables. Returns 1 if they don't have it afterwards.
_zhc_specs_load() {
  local tid=$1 f=$2.specs REPLY   # (the caller's REPLY, the text, is kept)
  local -a l
  [[ -n $tid ]] || return 1
  (( ${+_zhc_vs_sargs[$tid]} && ${+_zhc_pa_REPLY[$tid]} && ${+_zhc_cm_reply[$tid]} )) && return 0
  [[ -n $2 && -r $f ]] || return 1
  l=( "${(@f)$(<$f)}" )
  _zhc_stamp $2
  [[ $#l == 8 && $l[8] == end && $l[1] == "s1|$_zhc_plugin_stamp|$REPLY|$3" ]] || return 1
  _zhc_memo_full _zhc_cm_reply _zhc_cm_names _zhc_pa_REPLY _zhc_pa_reply _zhc_vs_sargs _zhc_vs_vargs
  _zhc_cm_reply[$tid]=$l[2] _zhc_cm_names[$tid]=$l[3]
  _zhc_pa_REPLY[$tid]=$l[4] _zhc_pa_reply[$tid]=$l[5]
  _zhc_vs_sargs[$tid]=$l[6] _zhc_vs_vargs[$tid]=$l[7]
}
# _zhc_specs_save: keeps what was read from the text $1 (named $2, file $3,
# key $4) in $3.specs
_zhc_specs_save() {
  local tid=$2 f=$3.specs REPLY
  [[ -n $tid && -n $3 && -f $3 ]] || return 0
  (( ${+_zhc_cm_reply[$tid]} )) || _zhc_commands "$1" $tid
  (( ${+_zhc_pa_REPLY[$tid]} )) || _zhc_posaction "$1" $tid
  (( ${+_zhc_vs_sargs[$tid]} )) || return 0
  _zhc_stamp $3
  print -rl -- "s1|$_zhc_plugin_stamp|$REPLY|$4" \
    "$_zhc_cm_reply[$tid]" "$_zhc_cm_names[$tid]" \
    "$_zhc_pa_REPLY[$tid]" "$_zhc_pa_reply[$tid]" \
    "$_zhc_vs_sargs[$tid]" "$_zhc_vs_vargs[$tid]" end >| $f.$$ 2>/dev/null \
    && command mv -f $f.$$ $f 2>/dev/null
  return 0
}

# Empties the memo tables named $@ when the first holds many texts
_zhc_memo_full() {
  (( ${(P)#1} < 64 )) && return
  local t
  for t; do set -A $t; done
}

_zhc_commands_parse() {
  setopt localoptions extendedglob
  local line ind
  local -i in=0 dcol=0
  reply=() _zhc_names=()
  for line in "${(@f)1}"; do
    if [[ $line == [^[:space:]]* ]]; then   # a header ends the section
      if [[ ${line//I/i} == (#i)(*command*|positional arguments):[[:space:]]# \
         || $line == [[:upper:][:space:]]#${~_zhc_h_commands}[[:upper:][:space:]]# ]]; then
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
    # A man page's ".TP" entry with a long name: the description is on the
    # next, further indented line
    if [[ -n $ind && $line == ${ind}[[:space:]]##[^[:space:]]* && ${reply[-1]} == *[^\\]: ]]; then
      reply[-1]+=${line##[[:space:]]#}
      continue
    fi
    if [[ ! $line =~ '^([[:space:]]+)([[:alnum:]][[:alnum:]_.:-]*)(((, ?|\|)[[:alnum:]][[:alnum:]_.:-]*)*)( [<[][^ ]*)*([[:space:]]{2,}(.*))?$' ]]; then
      # "status show ...": a name as long as the tag column, then one space
      # (the description starts in the column of the others)
      if [[ -n $ind && $line =~ '^([[:space:]]+)([[:alnum:]][[:alnum:]_.-]*) ([^[:space:]].*)$' \
            && $match[1] == $ind ]] && (( dcol && ${#ind} + ${#match[2]} + 1 == dcol )); then
        reply+=( "$match[2]:$match[3]" ); _zhc_names+=( $match[2] )
      fi
      continue
    fi
    [[ -z $ind ]] && ind=$match[1]
    [[ $match[1] == $ind ]] || continue
    (( ! dcol && ${#match[8]} )) && dcol=$(( ${#line} - ${#match[8]} ))
    reply+=( "${match[2]//:/\\:}:${match[8]}" )
    _zhc_names+=( $match[2] ${(s:,:)${${match[3]//[[:space:]]/}//|/,}} )
  done
}

# Action for non-option words: right after the command (or subcommand) its
# subcommands, then what the usage line names (zhc_posact), or files etc.
# zhc_cmds and zhc_posact come from _zhc_options.
_zhc_args() {
  local ret=1
  if (( CURRENT == 2 && $#zhc_cmds )); then
    _describe -t commands command zhc_cmds && ret=0
  fi
  if [[ -n $zhc_posact ]]; then
    ${=zhc_posact} && ret=0
  else
    _default && ret=0
  fi
  return ret
}

# reply = the words in quotes in $1: 'a', "a", `a`, ‘a’ or “a”
_zhc_quoted() {
  local s=${${1//(‘|’)/\'}//(“|”)/\"}
  reply=()
  while [[ $s =~ "[\"'\`]([[:alnum:]_.+-]+)[\"'\`]" ]]; do
    reply+=( $match[1] ); s=${s[MEND+1,-1]}
  done
  reply=( ${(u)reply} )
}

# reply = the values an option takes, from its description ($1, e.g.
# "one of: json, yaml" or "possible values are 'a', 'b'") or from a sentence
# anywhere in the help text about its value name $2 ("WHEN is 'always',
# 'never', or 'auto'"; "The WHEN argument defaults to 'always' and can also
# be 'auto' or 'never'"). At least two are needed. $3 is the name of the
# variable that holds the help text (copying a long text takes a moment, and
# it is needed only once per value name).
_zhc_prose_values() {
  setopt localoptions extendedglob
  local seg s w
  local -a list
  reply=()
  local -a lines
  local -i i
  if [[ $1 =~ '(one of|possible values|valid values|allowed values|valid options|accepted values|can be|may be|must be|either)[: ]*([^.;)]*)' ]]; then
    seg=$match[2]
    _zhc_quoted "$seg"; (( $#reply >= 2 )) && return 0
    # unquoted: "one of: json, yaml, text" / "a|b|c"
    list=( ${(s:,:)${${seg//[[:space:]]or[[:space:]]/,}//|/,}} )
    list=( ${list//[[:space:]]/} )
    if (( $#list >= 2 )) && [[ -z ${list:#[a-z0-9][a-z0-9_.+-]#} ]]; then
      reply=( $list ); return 0
    fi
    reply=()
  fi
  # "...: none (-U), size (-S), time (-t)" (a list of at least three words
  # after a colon in the description; parentheses are dropped)
  if [[ $1 == *:\ * ]]; then
    list=( ${(s:,:)${${1#*: }//\([^\)]#\)/}} )
    list=( ${list##[[:space:]]#} ); list=( ${list%%[[:space:]]#} )
    seg=
    for w in $list; do
      [[ $w == [a-z][a-z0-9_.+-]# ]] || { [[ $w == (#b)([a-z][a-z0-9_.+-]#)[[:space:]]* ]] && reply+=( $match[1] ); break }
      reply+=( $w )
    done
    (( $#reply >= 3 )) && return 0
    reply=()
  fi
  [[ $2 == [A-Z][A-Z0-9_-][A-Z0-9_-]## ]] || return 1
  # Names that don't stand for a list of words aren't searched for
  [[ $2 == (*FILE*|*DIR*|*PATH*|NUM*|NUMBER|COUNT|SIZE|BYTES|SECONDS|SECS|MS|INT|INTEGER|PATTERN*|REGEX*|STRING|TEXT|NAME|HOST*|PORT|URL|USER*|KEY*|VALUE|ARG*|EXPR*) ]] && return 1
  # The text is searched once per name (zhc_prose_memo, from _zhc_options)
  if (( ${+zhc_prose_memo} && ${+zhc_prose_memo[$2]} )); then
    reply=( ${=zhc_prose_memo[$2]} )
    (( $#reply ))
    return
  fi
  _zhc_prose_search "$2" "${(P)3}"
  (( ${+zhc_prose_memo} )) && zhc_prose_memo[$2]="$reply"
  (( $#reply ))
}

# reply = values for the value name $1 from sentences in the text $2
# The text split into lines and sentences is kept for the next name in the
# caller's arrays zhc_ps_lines and zhc_ps_sents, if it has them (empty at
# first; one text per caller): an option list asks about many names of one
# text, and each split of a long man page takes milliseconds.
_zhc_prose_search() {
  setopt localoptions extendedglob
  local s seg
  local -i i n
  reply=()
  [[ $2 == *[^A-Za-z0-9_]$1[^A-Za-z0-9_]* ]] || return 1
  (( ${+zhc_ps_lines} )) || local -a zhc_ps_lines zhc_ps_sents
  if (( ! $#zhc_ps_lines )); then
    zhc_ps_lines=( "${(@f)2}" )
    zhc_ps_sents=( "${(@s:.:)${2//;/.}}" )
  fi
  # "FORMAT is one of the following:" and a table of values below it
  # (the next such line found by a subscript, not a loop over all lines; the
  # pattern is in a variable: quotes in a subscript would be part of it)
  local hp="[[:space:]]#${(b)1} (is|can be|must be) one of*:"
  n=$#zhc_ps_lines
  for (( i = ${zhc_ps_lines[(ib:1:)$~hp]}; i <= n; i = ${zhc_ps_lines[(ib:i+1:)$~hp]} )); do
    for (( i++; i <= n; i++ )); do
      [[ $zhc_ps_lines[i] == (#b)[[:space:]]##([a-z0-9][a-z0-9_.+-]#)([[:space:]][[:space:]]*|) ]] || break
      reply+=( $match[1] )
    done
    (( $#reply >= 2 )) && return 0
    reply=()
  done
  # "WHEN is 'always', 'never', or 'auto'" anywhere in the text
  # (sentence by sentence with zsh patterns: a regex with "[^.;]{0,200}"
  # takes seconds on a long text with glibc; only the sentences that
  # contain the name are looked at)
  for s in "${(@M)zhc_ps_sents:#*$1*}"; do
    [[ " $s" == (#b)(*[^A-Za-z0-9_])$1([^A-Za-z0-9_]*|) ]] || continue
    seg=${match[2][1,200]}
    _zhc_quoted "$seg"; (( $#reply >= 2 )) && return 0
  done
  reply=()
  return 1
}

# REPLY = completion function for a value or argument named $1 ("DIR",
# "<file>", "HOST"); empty when the name says nothing. $2 = loose: also
# names that only contain dir/file/path ("OUTDIR", "config-file"), as option
# values are named.
_zhc_kind() {
  setopt localoptions extendedglob
  # (lower case without (#i): in a Turkish locale "I" is not "i")
  local w=${(L)${${${1#\<}%\>}//I/i}}
  REPLY=
  case $w in
    (dir|dirs|directory|directories|folder) REPLY='_files -/' ;;
    (*file|*files|filename|*path|*paths|source|sources|dest|target|src|dst) REPLY=_files ;;
    (host|hosts|hostname|host-name|server) REPLY=_hosts ;;
    (url|urls|uri) REPLY=_urls ;;
    (user|users|username|user-name|login) REPLY=_users ;;
    (port) REPLY=_ports ;;
    (group|groupname) REPLY=_groups ;;
  esac
  [[ -z $REPLY && -n $2 ]] || return 0
  case $w in
    (*dir*) REPLY='_files -/' ;;
    (*(file|path)*) REPLY=_files ;;
  esac
}

# REPLY = completion function for the non-option arguments, from the
# placeholders in a man page's SYNOPSIS or a help text's "Usage:" line:
# DIR -> directories, FILE/PATH/SOURCE/DEST -> files, HOST -> hosts,
# URL -> URLs, USER -> users, PORT -> ports. Empty (files etc. as usual)
# when it names none of these, or kinds that don't go together.
# reply = one function per argument position, when there is a single usage
# line whose arguments are of different kinds ("tool FILE DIR"); the last
# one is for all further arguments if it is followed by "...".
typeset -gA _zhc_pa_REPLY _zhc_pa_reply
# ($2: the text's name, to keep the result, as in _zhc_commands)
_zhc_posaction() {
  if [[ -n $2 ]] && (( ${+_zhc_pa_REPLY[$2]} )); then
    REPLY=${_zhc_pa_REPLY[$2]} reply=( ${(ps:\0:)_zhc_pa_reply[$2]} )
    return
  fi
  _zhc_posaction_parse "$1"
  [[ -n $2 ]] || return 0
  _zhc_memo_full _zhc_pa_REPLY _zhc_pa_reply
  _zhc_pa_REPLY[$2]=$REPLY _zhc_pa_reply[$2]=${(pj:\0:)reply}
}
_zhc_posaction_parse() {
  setopt localoptions extendedglob
  local l w prev
  local -a usage kinds seq reps
  local -i in=0 last_rep=0 dots=0
  REPLY= reply=()
  for l in "${(@f)1}"; do
    if [[ $l == ${~_zhc_h_synopsis}[[:space:]]# ]]; then in=1; continue; fi
    if (( in )); then
      [[ $l == [^[:space:]]* ]] && break          # the next man section
      [[ $l == [[:space:]]# ]] && continue
      usage+=( "$l" )
    elif [[ $l == (#i)[[:space:]]#usage:* ]]; then
      usage+=( "${l#*:}" )
    fi
  done
  for l in $usage; do
    prev= seq=() reps=() last_rep=0
    for w in ${=l}; do
      [[ $w == *...* ]] && dots=1 || dots=0
      w=${${w//[][.|]/}%,}
      [[ -n $w ]] || continue
      # a placeholder right after "-o" is that option's value
      if [[ ( $prev != -* || $prev == *=* ) && $w != *=* ]]; then
        if [[ $w == \<*\> || $w == [A-Z][A-Z0-9_-]# ]]; then
          if [[ ${(L)w} != (option|options|opts|flags|args|arguments) ]]; then
            _zhc_kind $w
            case $REPLY in
              ('_files -/') kinds+=( dir ) ;;
              (_files)      kinds+=( file ) ;;
              (_hosts)      kinds+=( host ) ;;
              (_urls)       kinds+=( url ) ;;
              (_users)      kinds+=( user ) ;;
              (_ports)      kinds+=( port ) ;;
            esac
            seq+=( "${REPLY:-_default}" ) reps+=( $dots ); last_rep=$dots
          fi
        fi
      fi
      prev=$w
    done
  done
  # One usage line with arguments of different kinds: by position (not
  # when one that repeats comes before others: "SOURCE... DIRECTORY")
  if (( $#usage == 1 && $#seq > 1 && ${#${(u)seq}} > 1 )) \
     && [[ ${(j::)reps[1,-2]} != *1* ]]; then
    reply=( "${seq[@]}" )
    (( last_rep )) || reply+=( _default )
  fi
  kinds=( ${(u)kinds} )
  case ${(j: :)${(o)kinds}} in
    (dir)                REPLY='_files -/' ;;
    (file|dir\ file)     REPLY=_files ;;
    (host)               REPLY=_hosts ;;
    (url)                REPLY=_urls ;;
    (user)               REPLY=_users ;;
    (port)               REPLY=_ports ;;
    (*)                  REPLY= ;;
  esac
}

# REPLY = the help text for the command and subcommands $@: its man page if
# it has one, otherwise its help output. Only the latter runs the program,
# so only then the script check, the sandbox and the question apply (at most
# once per Tab). Uses _zhc_options' locals: cmd path_cmd ctx trust noask zhc_ok
_zhc_text() {
  _zhc_man_mode $ctx; local mm=$REPLY
  _zhc_static $path_cmd "$@" && return 0
  if [[ $mm == only ]]; then
    # Say why nothing is suggested, once per Tab and only for option words
    if (( ! noask && ! zhc_hint )); then
      zhc_hint=1
      _message -r "zsh-help-complete: no man page or fish completion for $cmd${@:+ $*} (to read its --help: zstyle ':zhc:cmd:${cmd:t}' man yes; see zhc explain)"
    fi
    return 1
  fi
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

# reply = the option names an option list ($1, "-v, --verbose") gives:
# "--[no-]color" is --color and --no-color. Empty when it is prose that
# starts with an option ("--sort is specified."): a sentence, or three
# words in a row that aren't options.
_zhc_opt_names() {
  setopt localoptions extendedglob
  local n
  local -i ex=0
  local -a toks=( ${(s: :)${1//,/ }} )
  reply=()
  for n in $toks; do
    if [[ $n == -* ]]; then ex=0
    elif [[ $n == *. ]] || (( ++ex > 2 )); then return 1
    fi
  done
  for n in ${(M)toks:#-*}; do
    if [[ $n == (#b)--\[no-\]([[:alnum:]][[:alnum:]_-]#)* ]]; then
      reply+=( --$match[1] --no-$match[1] )
    else
      n=${${n%%\[*}%%=*}
      [[ $n == (-[[:alnum:]]|--[[:alnum:]][[:alnum:]_-]#) ]] && reply+=( $n )
    fi
  done
}

# ex (the caller's association) = for each option name, the names of the
# options it excludes, from the entries in ents (the caller's): --X and
# --no-X; and sentences of a description ("mutually exclusive with -a",
# "cannot be used with --foo", "conflicts with", "incompatible with"),
# both ways. Only names that the text lists as options count.
_zhc_exclusions() {
  setopt localoptions extendedglob
  local l op d s n t
  local -a all entnames nm tg
  local -i i=0
  for l in $ents; do
    op=${${l##[[:space:]]#}%%[[:space:]][[:space:]]*}
    _zhc_opt_names "$op"
    entnames+=( "$reply" ); all+=( $reply )
  done
  for n in ${(M)all:#--no-?*}; do
    t=--${n#--no-}
    (( ${all[(Ie)$t]} )) || continue
    ex[$n]+=" $t" ex[$t]+=" $n"
  done
  for l in $ents; do
    (( i++ ))
    [[ $l == (#i)*(exclusive|be used with|be used together with|be combined with|conflicts with|compatible with)* ]] || continue
    nm=( ${=entnames[i]} )
    (( $#nm )) || continue
    op=${${l##[[:space:]]#}%%[[:space:]][[:space:]]*}
    d=${${l##[[:space:]]#}#$op}
    for s in "${(@s:. :)${d//;/. }}"; do
      tg=()
      if [[ $s == (#i)*mutually[[:space:]]##exclusive* ]]; then
        # "--a and --b are mutually exclusive", "mutually exclusive with -c"
        tg=( ${(M)${=${s//[,()\[\]]/ }}:#(-|--)[[:alnum:]]*} )
      elif [[ $s == (#ib)*(cannot|can\'t|can not|must not|may not)[[:space:]]##be[[:space:]]##(used|combined|given|specified)[[:space:]]##(together[[:space:]]##|)with[[:space:]]##(*) \
           || $s == (#ib)*(conflicts|incompatible|not compatible)[[:space:]]##with[[:space:]]##(*) ]]; then
        # the options right after it: "with -a, -b or --c", "with the --x option"
        for t in ${=${match[-1]//[,()\[\]]/ }}; do
          if [[ $t == (-|--)[[:alnum:]]* ]]; then tg+=( $t )
          elif [[ $t != (#i)(and|or|nor|the|either|any|of|option|options|flag|flags) ]]; then break
          fi
        done
      fi
      for t in ${${${tg%%[.:]}%%=*}%%\[*}; do
        (( ${all[(Ie)$t]} && ! ${nm[(Ie)$t]} )) || continue
        for n in $nm; do ex[$n]+=" $t" ex[$t]+=" $n"; done
      done
    done
  done
}

# sargs and vargs (arrays of the caller, _zhc_options) = _arguments specs
# for the options in the help text $1 that take a value, for options that
# may be repeated, and for options that exclude others: "-v, --verbose"
# (after one, the other isn't offered), --X and --no-X, and those that a
# description says can't be used together (see _zhc_exclusions)
typeset -gA _zhc_vs_sargs _zhc_vs_vargs
_zhc_value_specs() {
  setopt localoptions extendedglob
  local text=$1 l o v cur optpart arg sh d act rep n an pre
  local -a ents vals names excl
  local -A ex done_names
  local -A zhc_prose_memo
  local -a zhc_ps_lines zhc_ps_sents   # (see _zhc_prose_search)
  # One entry per option: its line plus the indented lines after it (the
  # description, where the choices may be)
  for l in "${(@f)text}"; do
    if [[ $l == [[:space:]]#-* ]]; then
      [[ -n $cur ]] && ents+=( "$cur" ); cur=$l
    elif [[ -n $cur && $l == [[:space:]]##[^[:space:]]* ]]; then
      cur+="  ${l##[[:space:]]#}"
    else
      [[ -n $cur ]] && ents+=( "$cur" ); cur=
    fi
  done
  [[ -n $cur ]] && ents+=( "$cur" )
  _zhc_exclusions
  # For each option that takes a value: its values, from the help format
  # (argparse {a,b}, clap, commander) or the description ("WHEN is
  # 'always', 'never', or 'auto'"). Long options get a pattern after "--"
  # (vargs); short ones ("-e ENV") a spec of their own (sargs), as
  # _arguments' "--" reads only whether long options take values.
  for l in $ents; do
    optpart=${${l##[[:space:]]#}%%[[:space:]][[:space:]]*}
    o= arg= sh= vals=() rep=
    d=${${l##[[:space:]]#}#$optpart}
    d=${${d##[[:space:]]#}//\\/}
    d=${${${d//\[/(}//\]/)}//:/-}
    # Options that may be given more than once stay offered after use
    if [[ $d == (#i)*((can|may) be (repeated|given more than once|used more than once|specified more than once|used multiple times|given multiple times|specified multiple times)|repeatable)* \
          && $optpart != *\[no-\]* ]]; then
      rep='*'
    fi
    # Its names, and what it excludes: its other names (unless it may be
    # repeated) and those of ex. Such an option gets specs of its own
    # (once per name: an option listed twice keeps the first).
    _zhc_opt_names "$optpart"; names=( ${reply:#(${(j:|:)${(@b)${(@k)done_names}}})} )
    excl=( ${=${(j: :)${(@)names/(#m)*/$ex[$MATCH]}}} )
    [[ -z $rep ]] && (( $#names > 1 || $#excl )) && excl+=( $names )
    excl=( ${(u)excl} )
    pre=${excl:+(${(j: :)excl})}$rep
    if [[ $optpart =~ '(--[[:alnum:]][[:alnum:]_-]*)\[?=(\{[^}]*\}|<[^>]+>|[^][:space:],]+)' ]]; then
      o=$match[1] arg=$match[2]
    fi
    if [[ $optpart =~ '(^|[[:space:],])-([[:alnum:]]) (\{[^}]*\}|<[^>]+>|[A-Z][A-Z0-9_-]*)([[:space:],]|$)' ]]; then
      sh=$match[2]; [[ -n $arg ]] || arg=$match[3]
    elif [[ -n $o && $optpart != *--*\[=* \
          && $optpart =~ '(^|[[:space:],])-([[:alnum:]]),[[:space:]]*--' ]]; then
      # "-b, --bind ADDRESS": the short option takes the same value (GNU,
      # new argparse, cobra, clap), unless it is optional ("--color[=WHEN]")
      sh=$match[2]
    fi
    if [[ -z $o && -z $sh ]]; then
      if [[ -n $pre ]]; then
        for n in $names; do sargs+=( "$pre${n}[$d]" ); done_names[$n]=1; done
      fi
      continue
    fi
    if [[ $arg =~ '^\{([^}]*)\}$' ]]; then                   # argparse {a,b}
      vals=( ${(s:|:)${${match[1]//,/|}//[[:space:]]/}} )
    elif [[ $l =~ '\[possible values: ([^]]*)\]' ]]; then    # clap
      vals=( ${(s:,:)${match[1]//[[:space:]]/}} )
    elif [[ $l =~ '\(choices: ([^)]*)\)' ]]; then            # commander
      v=${match[1]%%default:*}
      vals=( ${(Q)${(z)${v//,/ }}} )
    else
      _zhc_prose_values "$l" "${${arg#<}%>}" text; vals=( $reply )
    fi
    if (( $#vals )); then
      act="(${(j: :)${(@q)vals}})"
    else
      # DIR, FILE, HOST, USER, URL, PORT ...
      _zhc_value_kind "$arg" "$d"; act=${REPLY:- }
      # (for zhc explain: the kinds that come from a description)
      [[ -n $REPLY && $_zhc_vk_src == description ]] \
        && _zhc_vk_notes+=( "${o:-${names[1]:-$optpart}}:$REPLY" )
    fi
    [[ -n $o && $act != ' ' ]] && vargs+=( "$o(|\\[)=*:${o#--}:$act" )
    [[ $arg == \{* || -z $arg ]] && arg=value
    an=${(L)${${arg#<}%>}}
    if [[ -n $pre ]]; then
      for n in $names; do
        if [[ $n == --* && $optpart == *$n\[=* ]]; then sargs+=( "$pre$n=-[$d]::$an:$act" )
        elif [[ $n == --* && $n == $o ]]; then sargs+=( "$pre$n=[$d]:$an:$act" )
        elif [[ $n == -$sh ]]; then sargs+=( "$pre${n}[$d]:$an:$act" )
        else sargs+=( "$pre${n}[$d]" )
        fi
        done_names[$n]=1
      done
      continue
    fi
    if [[ -n $sh ]] && (( ! ${+done_names[-$sh]} )); then
      sargs+=( "-${sh}[$d]:$an:$act" ); done_names[-$sh]=1
    fi
  done
}

# reply = the names of the options text $1 says are deprecated or obsolete:
# "(deprecated)", "is deprecated", "Obsolete.", "deprecated alias", "...
# in favor of"; on the option's line or the more indented lines after it
# (man pages). Not "replaces the deprecated --foo". Kept for the session
# under the text's name $2.
typeset -gA _zhc_dep_reply
_zhc_deprecated() {
  setopt localoptions extendedglob
  if [[ -n $2 ]] && (( ${+_zhc_dep_reply[$2]} )); then
    reply=( ${(ps:\0:)_zhc_dep_reply[$2]} ); return
  fi
  local line ind optpart
  local -a cur all
  local dep='(#i)(*(\(|[[:space:]]|(#s))(deprecated|obsolete)(\)|[.:;,!]|(#e)| alias| option| synonym| in favou#r| and will| since| for)*|*(is|are|now|been|considered) (deprecated|obsolete)*)'
  for line in "${(@f)1}"; do
    if [[ $line == (#b)([[:space:]]#)(-[[:alnum:]-][^[:space:]]#)* ]]; then
      ind=${#match[1]}
      optpart=${${line##[[:space:]]#}%%  *}
      _zhc_opt_names "$optpart"; cur=( $reply )
      [[ -n $cur && ${line#*$optpart} == ${~dep} ]] && { all+=( $cur ); cur=() }
    elif (( $#cur )) && [[ $line == (#b)([[:space:]]#)[^[:space:]]* ]] && (( ${#match[1]} > ind )); then
      [[ $line == ${~dep} ]] && { all+=( $cur ); cur=() }
    else
      cur=()
    fi
  done
  reply=( ${(u)all} )
  if [[ -n $2 ]]; then
    _zhc_memo_full _zhc_dep_reply
    _zhc_dep_reply[$2]=${(pj:\0:)reply}
  fi
}

# zstyle option-groups yes: REPLY = text $1 with each option's description
# starting with the heading it is under ("Network options:" or a man page's
# "   Network options": "--proxy  (Network) use this proxy"), and the
# caller's assoc ogroup (if declared) = option name -> heading. Headings:
# short lines, less indented than options, starting with a capital, not
# ending in a period; "Options", "Description" and the like start no group.
# Unchanged unless there are at least two groups.
_zhc_option_groups() {
  setopt localoptions extendedglob
  local line grp ind rest op desc n
  local -a out
  local -A seen
  local -i groups=0
  for line in "${(@f)1}"; do
    if [[ $line == (#b)([[:space:]](#c0,4))([A-Z][A-Za-z0-9 /,\&+-](#c1,40))(:|)[[:space:]]# && $match[2] != *.(#e) ]]; then
      grp=${match[2]%%[[:space:]]#}
      [[ $grp == (#i)((general |common |global |)(options|flags|arguments)|usage|description|synopsis|commands|subcommands|examples|environment|see also|name) ]] && grp=
      grp=${grp% [Oo]ptions}
      [[ -n $grp ]] && (( ! ${+seen[$grp]} )) && { seen[$grp]=1; (( groups++ )) }
    elif [[ -n $grp && $line == [[:space:]]##-* ]]; then
      ind=${(M)line##[[:space:]]#} rest=${line#$ind}
      op=${rest%%  *} desc=${rest#$op}
      if [[ -n ${desc//[[:space:]]/} ]]; then
        line="$ind$op${(M)desc##[[:space:]]#}($grp) ${desc##[[:space:]]#}"
      fi
      if (( ${+parameters[ogroup]} )); then
        _zhc_opt_names "${op%%[[:space:]]*}" && for n in $reply; do ogroup[$n]=$grp; done
      fi
    fi
    out+=( "$line" )
  done
  (( groups >= 2 )) && REPLY=${(F)out} || { REPLY=$1; (( ${+parameters[ogroup]} )) && ogroup=() }
}

# zstyle max-desc N: the descriptions in the caller's sargs are cut to their
# first sentence and to N characters ("…" marks a cut), for man pages whose
# descriptions fill the screen.
_zhc_cut_descs() {
  setopt localoptions extendedglob
  local -i n=$1 k
  local d
  for (( k = 1; k <= $#sargs; k++ )); do
    # "(excl)*--opt=[description]:value:action": the first [...] after the
    # exclusion list (a description has no brackets: they became parens)
    [[ $sargs[k] == (#b)((\([^\)]#\)|)[^\[]#)\[([^\]]#)\](*) ]] || continue
    d=$match[3]
    [[ $d == *.\ * ]] && d=${d%%.\ *}.
    (( $#d > n )) && d=${d[1,n-1]}…
    sargs[k]="$match[1][$d]$match[4]"
  done
}

# Completes the options of words[1] from its help output. Returns non-zero
# when the plugin does not apply (disabled, denylisted, not an option word...)
# or nothing was suggested.
_zhc_options() {
  setopt localoptions extendedglob
  local cmd=${words[1]} enabled allow_paths subcommands path_cmd w trust=full
  local ctx=":zhc:cmd:${cmd:t}"
  local -a deny ignore subs owords zhc_cmds vargs
  local -i i ocur ret noask zhc_ok zhc_hint
  local zhc_posact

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
      _zhc_specs_load "$_zhc_tid" "$_zhc_tfile" "$_zhc_tkey"
      _zhc_commands "$REPLY" "$_zhc_tid"
      (( ${_zhc_names[(Ie)$w]} )) || break
      # Without full trust, or with "man only", it needs its own man page
      _zhc_man_mode $ctx
      [[ $trust == full && $REPLY != only ]] \
        || _zhc_static $path_cmd $subs $w || break
      subs+=( $w )
      # A denylist entry may name a subcommand: 'mytool deploy'
      (( ${deny[(Ie)${cmd:t} ${(j: :)subs}]} == 0 )) || return 1
    done
  fi

  local -a iargs
  local p l o v
  # (_arguments -i takes an array's name or "(pattern ...)", not a pattern)
  (( $#ignore )) && iargs+=( -i "(${(j: :)ignore})" )

  # The help of the command (or subcommand) being completed: its subcommand
  # names, and the values its options take
  _zhc_text $subs || return 1
  local text=$REPLY tid=$_zhc_tid tfile=$_zhc_tfile tkey=$_zhc_tkey
  local -i tosave=0
  _zhc_specs_load "$tid" "$tfile" "$tkey" || tosave=1
  if [[ $subcommands == (yes|true|on|1) ]]; then
    _zhc_commands "$text" "$tid"; zhc_cmds=( $reply )
    # A tool that prints its own zsh completion ("tool completion zsh")
    if (( ! $#subs && ! noask && ${_zhc_names[(I)completions#]} )) \
       && [[ -z ${_comps[${cmd:t}]} || ${_comps[${cmd:t}]} == _zhc_default ]] \
       && zstyle -T $ctx suggest-completion; then
      _message -r "zsh-help-complete: ${cmd:t} can print its own zsh completion: zhc install-completion ${cmd:t}"
    fi
  fi
  _zhc_posaction "$text" "$tid"; zhc_posact=$REPLY
  # Arguments of different kinds by position ("tool FILE DIR"), unless the
  # first word may be a subcommand name
  local -a posargs
  if (( $#reply && ! $#zhc_cmds )); then
    for (( i = 1; i < $#reply; i++ )); do posargs+=( "${i}:arg:$reply[i]" ); done
    posargs+=( "*:arg:$reply[-1]" )
  else
    posargs=( '*:arg:_zhc_args' )
  fi
  # For each option that takes a value: its values (_zhc_value_specs),
  # kept under the text's name for the session
  local -a sargs
  if [[ -n $tid ]] && (( ${+_zhc_vs_sargs[$tid]} )); then
    sargs=( ${(ps:\0:)_zhc_vs_sargs[$tid]} ) vargs=( ${(ps:\0:)_zhc_vs_vargs[$tid]} )
  else
    _zhc_value_specs "$text"
    if [[ -n $tid ]]; then
      _zhc_memo_full _zhc_vs_sargs _zhc_vs_vargs
      _zhc_vs_sargs[$tid]=${(pj:\0:)sargs} _zhc_vs_vargs[$tid]=${(pj:\0:)vargs}
    fi
  fi
  (( tosave )) && _zhc_specs_save "$text" "$tid" "$tfile" "$tkey"
  # (after the specs are kept: changing the style needs no new parsing)
  local maxd
  zstyle -s $ctx max-desc maxd && [[ $maxd == <1-> ]] && _zhc_cut_descs $maxd
  # zstyle option-groups yes: the heading an option is under, before its
  # description (the help text gets it in _zhc_run)
  if zstyle -t $ctx option-groups; then
    local -A ogroup
    local -i si
    _zhc_option_groups "$text"
    for (( si = 1; si <= $#sargs; si++ )); do
      [[ $sargs[si] == (#b)((\([^\)]#\)|)(\*|))(-[^\[=+]#)((=|=-|+|)\[)(*) ]] || continue
      [[ -n ${ogroup[$match[4]]} ]] || continue
      sargs[si]="$match[1]$match[4]$match[5]($ogroup[$match[4]]) $match[7]"
    done
  fi
  # Deprecated and obsolete options are left out (zstyle deprecated show)
  local depv
  zstyle -s $ctx deprecated depv || depv=hide
  if [[ $depv != (show|yes|true|on|1) ]]; then
    _zhc_deprecated "$text" "$tid"
    if (( $#reply )); then

      local dpat="(${(j:|:)${(@b)reply}})"
      sargs=( ${sargs:#(\([^\)]#\)|)(\*|)${~dpat}(|=|=-|+|-)\[*} )
      # (_arguments -i takes an array's name or "(pattern ...)")
      iargs+=( -i "(${(j: :)${(@b)reply}})" )
    fi
  fi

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
  # The options used most first (from the shell histories)
  local -i hret=1
  _zhc_history_offer "$text" "${cmd:t}${subs:+ $subs[1]}" "$ctx" && hret=0
  _zhc_history_values "$text" "${cmd:t}${subs:+ $subs[1]}" "$ctx" && hret=0
  _arguments -s "${posargs[@]}" "${sargs[@]}" -- "${iargs[@]}" "${vargs[@]}" \
    '*=*(DIR|dir)*:directory:_files -/' '*=*(FILE|file|PATH|path)*:file:_files'
  ret=$?
  (( hret )) || ret=0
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
  # A name typed before a command on the line ("RSYNC_<Tab> rsync ..."),
  # where no command name matched: that command's environment variables
  (( CURRENT == 1 && $#words > 1 )) && [[ $PREFIX == [A-Za-z_][A-Za-z0-9_]# ]] \
    && { _zhc_env_names; return }
  zstyle -s ":zhc:cmd:${words[1]:t}" fallback fallback || fallback=yes
  [[ $fallback == (yes|true|on|1) && $PREFIX == -* ]] || return 1
  (( compstate[nmatches] == 0 )) || return 1
  # -default- commands were already tried by _zhc_default
  [[ -n ${_comps[${words[1]}]} && ${_comps[${words[1]}]} != _zhc_default ]] || return 1
  local curcontext=${curcontext/:[^:]#:/:zhc-fallback:}
  _zhc_options
}

# Completes the environment variables (NAME=) that the man page or fish
# file of the command after the current word (words[2]) describes. Runs
# nothing. zstyle ':zhc:cmd:<command>' environment no turns it off.
_zhc_env_names() {
  local cmd=${(Q)words[2]}
  _zhc_env_list $cmd "${(@Q)words[3,-1]}" || return 1
  _describe -t environment-variables "environment variable of $cmd" reply -S= -q
}

# reply = NAME:description of the environment variables of command $1, with
# the words after it in $2...: those of its man page, and of the pages of
# the subcommands the next words name ("git commit": git-commit). Read
# only, nothing is run.
_zhc_env_list() {
  setopt localoptions extendedglob
  local cmd=$1 ctx v w
  local -a all subs
  local -A seen
  local -i lvl
  reply=()
  [[ -n $cmd && $cmd != */* ]] && (( $+commands[$cmd] )) || return 1
  ctx=":zhc:cmd:$cmd"
  zstyle -s $ctx enabled v || v=yes
  [[ $v == (yes|true|on|1) ]] && zstyle -T $ctx environment || return 1
  for w in "${(@)argv[2,3]}"; do
    [[ $w == [[:alnum:]][[:alnum:]_.-]# ]] || break
    subs+=( $w )
  done
  for (( lvl = 0; lvl <= $#subs; lvl++ )); do
    _zhc_static $cmd ${subs[1,lvl]} || continue
    # (a subcommand counts only with a man page of its own)
    (( lvl )) && [[ $_zhc_static_src != "man page $cmd-${(j:-:)subs[1,lvl]}" ]] && continue
    _zhc_envvars "$REPLY" "$_zhc_tid"
    for w in $reply; do
      (( ${+seen[${w%%:*}]} )) && continue
      seen[${w%%:*}]=1; all+=( $w )
    done
  done
  reply=( $all )
  (( $#reply ))
}

# REPLY = completion function for the value of environment variable $1,
# described as $2: from its name's last part (FOO_DIR, FOO_HOME, FOO_RSH,
# FOO_HOST) or its description ("directory", "command", "host", "URL",
# "file"); empty when neither says.
_zhc_env_kind() {
  setopt localoptions extendedglob
  local w=${(L)${1##*_}} d=" ${(L)2} "
  REPLY=
  case $w in
    (home|*dir|*dirs|tmp|tmpdir|cache|root) REPLY='_files -/' ;;
    (rsh|ssh|shell|editor|visual|pager|cmd|command|program|prog|browser) REPLY='_command_names -e' ;;
    (proxy) REPLY=_urls ;;
  esac
  [[ -z $REPLY ]] && { _zhc_kind $w; [[ $REPLY == _ports ]] && REPLY= }
  [[ -n $REPLY ]] && return
  case $d in
    (*[^a-z](directory|folder)[^a-z]*) REPLY='_files -/' ;;
    (*[^a-z](command|program|shell|editor|pager)[^a-z]*) REPLY='_command_names -e' ;;
    (*) _zhc_desc_kind "$2" ;;
  esac
}

# REPLY = completion function for the value $1 of an option described as $2:
# from the value's name (DIR, FILE, HOST, ...), else from the first sentence
# of the description, unless the name says it's a number, a size, a mode
# or the like ("--max-filesize SIZE  Maximum file size" isn't a file).
typeset -g _zhc_vk_src
typeset -ga _zhc_vk_notes
_zhc_value_kind() {
  setopt localoptions extendedglob
  _zhc_vk_src=name
  _zhc_kind "$1" loose
  [[ -n $REPLY ]] && return
  _zhc_vk_src=description
  local w=${(L)${${1#<}%>}}
  [[ $w == ([^a-z]#(num|number|n|count|size|bytes|seconds|secs|sec|time|timeout|duration|rate|level|mode|format|fmt|lines|depth|limit|max|min|width|height|retries|percent|int|integer|float|speed|len|length|days|hours|minutes|ms|kb|mb|when|type|kind|style|color|policy|algo|algorithm|method|lang|locale)[^a-z]#|<->) ]] && return
  # Only what the description starts with says what the value is
  # ("Hostname to connect to", "Use DIR as the cache directory": yes;
  # "... on which the user's account expires": no): its first three words
  # after articles and the usual verbs
  local -a ws=( ${=${(L)${2%%. *}}//[^a-z0-9 ]/ } )
  while (( $#ws )) && [[ $ws[1] == (the|a|an|use|uses|using|set|sets|specify|specifies|select|give|given|take|takes|connect|send|listen|bind|write|read|save|load|store|output|input|to|on|from|in|into|as|of|for|with|at|name|path|which|this|that|alternate|alternative|custom|default|optional|local|remote|target|destination|source) ]]; do
    shift ws
  done
  _zhc_desc_kind "${(j: :)ws[1,3]}"
}

# REPLY = completion function for a value whose description ($1) says what
# it is: a directory, a URL (or proxy), a host, a user, a port number, a
# file; empty when it says none of these. Directories first ("a directory
# of files"); "user agent", "host header" and the like aren't users or
# hosts.
_zhc_desc_kind() {
  setopt localoptions extendedglob
  local d=" ${(L)1} "
  d=${d//((user|host)[- ](agent|header|key|defined|specified|supplied|provided|consent|interaction|space)|port[- ]forward*)/ }
  REPLY=
  case $d in
    (*[^a-z](directory|directories|folder|dir)[^a-z]*) REPLY='_files -/' ;;
    (*[^a-z](url|urls|uri|proxy)[^a-z]*) REPLY=_urls ;;
    (*[^a-z](host|hosts|hostname|hostnames)[^a-z]*) REPLY=_hosts ;;
    (*[^a-z](user|users|username|login name)[^a-z]*) REPLY=_users ;;
    (*[^a-z]port( number|)[^a-z]*) REPLY=_ports ;;
    (*[^a-z](file|files|filename|path)[^a-z]*) REPLY=_files ;;
  esac
}

# The value of an environment variable typed before a command
# ("RSYNC_RSH=<Tab> rsync"): what its description in the command's man page
# says it is; otherwise zsh's own _value.
_zhc_value() {
  setopt localoptions extendedglob
  local -a ws
  local name=$compstate[parameter] desc
  local -i i
  if [[ $compstate[context] == value && $name == [A-Za-z_][A-Za-z0-9_]# ]]; then
    # the command: the first word after the assignments on the line
    ws=( ${(z)BUFFER} )
    for (( i = 1; i <= $#ws; i++ )); do [[ $ws[i] == [A-Za-z_][A-Za-z0-9_]#=* ]] || break; done
    if (( i <= $#ws )) && _zhc_env_list "${(@Q)ws[i,-1]}"; then
      desc=${(M)reply:#$name:*}
      if [[ -n $desc ]]; then
        _zhc_env_kind $name "${desc#*:}"
        [[ -n $REPLY ]] && { ${=REPLY}; return }
      fi
    fi
  fi
  _value "$@"
}
compdef _zhc_value -value-,-default-,-default-

# _arguments runs --help through _call_program with the "options" tag; a
# command style starting with '-' is prepended to the original command.
zstyle ':completion:*:*:*:options' command '-_zhc_run'

compdef _zhc_default -default-
_zhc_load_completions

# Completion for the zhc command itself
_zhc_zhc() {
  local -a actions=(
    'explain:show where a command'"'"'s options come from (runs nothing)'
    'allow:allow running a command'"'"'s --help without asking'
    'deny:never run a command'"'"'s --help'
    'forget:ask again before running a command'"'"'s --help'
    'list:show the answers given'
    'generate:write a zsh completion from what is read'
    'install-completion:install the zsh completion a tool prints itself'
    'cache:list, prune or clear the cache'
    'doctor:show what the plugin can use here, and conflicts to turn off'
    'stats:show what is cached, the answers given and what this shell read'
    'warm:read now the man pages of the commands used most (from the shell histories)'
    'setup:answer a few questions to set the main settings'
    'fixes:list or clear the conflicts turned off with zhc doctor'
  )
  if (( CURRENT == 2 )); then
    _describe -t actions action actions
    return
  fi
  case $words[2] in
    (allow|deny|forget)
      _command_names -e ;;
    (explain)
      if (( CURRENT == 3 )); then _command_names -e
      else
        # the command's subcommand names, as when completing it
        words=( "${(@)words[3,-1]}" ); (( CURRENT -= 2 ))
        _zhc_default
      fi ;;
    (install-completion)
      (( CURRENT == 3 )) && _command_names -e ;;
    (generate)
      if [[ $PREFIX == -* ]]; then compadd -- --print
      elif [[ $words[CURRENT-1] == (generate|--print|-p) ]]; then _command_names -e
      fi ;;
    (fixes)
      (( CURRENT == 3 )) && compadd list clear ;;
    (stats|warm) ;;
    (setup)
      (( CURRENT == 3 )) && compadd reset ;;
    (cache)
      local -a cacts=(
        'list:list the cached commands'
        'prune:remove entries of commands and man pages that are gone'
        'clear:remove the cache'
      )
      (( CURRENT == 3 )) && _describe -t actions action cacts ;;
  esac
}
compdef _zhc_zhc zhc

# Reading a man page takes a moment the first time. As soon as a command
# without a completion of its own has been typed (and a space after it),
# its man page is read in the background and kept in the cache, so the
# first Tab finds it there. Only the man page is read; nothing is run.
typeset -gA _zhc_prefetched
_zhc_prefetch() {
  setopt localoptions extendedglob
  [[ $BUFFER == (#b)[[:space:]]#([^[:space:]]##)[[:space:]]* ]] || return 0
  local cmd=$match[1] ctx=":zhc:cmd:${match[1]:t}" v
  (( ${+_zhc_prefetched[$cmd]} )) && return 0
  _zhc_prefetched[$cmd]=1
  [[ $cmd != */* ]] && (( $+commands[$cmd] )) || return 0
  [[ -z ${_comps[$cmd]} || ${_comps[$cmd]} == _zhc_default ]] || return 0
  zstyle -s $ctx enabled v || v=yes
  [[ $v == (yes|true|on|1) ]] && zstyle -T $ctx prefetch && zstyle -T $ctx cache || return 0
  _zhc_man_mode $ctx; [[ $REPLY != no ]] || return 0
  # Twice forked: this shell waits for the outer subshell at once, and the
  # job itself is no child of it. So no SIGCHLD arrives later, in the
  # middle of a completion (zsh crashed on that: "malloc(): recursive call"
  # on OpenBSD, "corrupted double-linked list" with glibc).
  ( _zhc_man $cmd </dev/null >/dev/null 2>&1 &! )
}
if [[ -o interactive ]]; then
  autoload -Uz add-zle-hook-widget
  add-zle-hook-widget line-pre-redraw _zhc_prefetch 2>/dev/null
fi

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
