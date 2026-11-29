# zsh-help-complete
# For every command that has no completion definition of its own, pressing Tab
# on a word starting with `-` reads the command's `--help` output and suggests
# its options. If nothing is suggested, it falls back to zsh's normal
# completion (_default: files, directories...).
#
# Commands may be in PATH or given as a path to an executable (./script.py).
#
# Settings (via zstyle, before or after sourcing). The context is
# ':zhc:cmd:<command name>', so ':zhc:*' applies to all and
# ':zhc:cmd:mytool' to one command:
#   zstyle ':zhc:*' timeout 5                 # seconds allowed per help call (default 5)
#   zstyle ':zhc:*' help-options --help -h -hh -help   # help flags to try (default)
#   zstyle ':zhc:cmd:mytool' help-options -hh # only try -hh for mytool
#   zstyle ':zhc:*' denylist rm dd mkfs shutdown   # never run with --help
#   zstyle ':zhc:*' ignore '--foo*'           # option patterns to drop (default none)
#   zstyle ':zhc:*' allow-paths no            # never run executables given by path (./x)
#   zstyle ':zhc:*' fallback no               # don't step in when a command's own completion finds nothing
#   zstyle ':zhc:*' cache no                  # don't keep parsed help output in files
#   zstyle ':zhc:*' cache-dir ~/.cache/zsh-help-complete   # where they are kept (default)
#   zstyle ':zhc:*' enabled no                # disable entirely

(( $+functions[compdef] )) || { print -u2 "zsh-help-complete: compinit is required"; return 1 }

# Default denylist: commands that may ignore --help and actually do something
typeset -ga _zhc_default_denylist=(
  rm rmdir dd mkfs shred shutdown reboot poweroff halt init telinit
  kill killall pkill wipefs fdisk sfdisk parted mkswap swapoff swapon
)

# Help flags tried in turn; the output listing the most options wins. Some
# tools show only basic options with --help and the full list with -hh etc.
typeset -ga _zhc_default_help_options=( --help -h -hh -help )

# Wraps the help call: stdin closed, with a timeout, and with malformed lines
# removed before _arguments parses them. A line is dropped when an option is
# glued to a bracket that is not an optional "=value" (e.g. "--system-prompt[-file],"),
# because _arguments turns it into an invalid spec, or one that swallows the
# real option of the same name. GNU style "--color[=WHEN]" is kept.
# _arguments calls this once per command per session. The result is also kept
# in a file under cache-dir, so new shells don't run the command again; the
# file is used only while the executable and the settings are unchanged.
_zhc_run() {
  setopt localoptions extendedglob
  local t h out best st to key cf dir ctx=":zhc:cmd:${1:t}"
  local -i n max=-1 timedout=0
  local -a helps lines cached
  zstyle -s $ctx timeout t || t=5
  zstyle -a $ctx help-options helps || helps=( $_zhc_default_help_options )
  [[ $argv[-1] == --help ]] || helps=( $argv[-1] )
  argv[-1]=()

  if zstyle -T $ctx cache; then
    zstyle -s $ctx cache-dir dir || dir=${XDG_CACHE_HOME:-$HOME/.cache}/zsh-help-complete
    _zhc_resolve $1; h=$REPLY
    if [[ -n $h ]]; then
      _zhc_stamp $h; key="v1|$REPLY|$helps|$t"
      cf=$dir/${h//\//%}
      if [[ -r $cf ]]; then
        cached=( "${(@f)$(<$cf)}" )
        [[ $cached[1] == $key ]] && { print -rl -- "${(@)cached[2,-1]}"; return }
      fi
    fi
  fi

  # GNU timeout; on macOS it comes from Homebrew coreutils as gtimeout
  if (( $+commands[timeout] )); then to=timeout
  elif (( $+commands[gtimeout] )); then to=gtimeout
  fi
  for h in $helps; do
    if [[ -n $to ]]; then
      out=$($to -k 1 "$t" "$@" $h </dev/null 2>&1); st=$?
    else
      out=$("$@" $h </dev/null 2>&1); st=$?
    fi
    out=$(print -r -- "$out" | command sed -E '/(^|[[:space:],])--?[[:alnum:]][[:alnum:]_-]*\[[^=]/d')
    lines=( ${(M)${(f)out}:#[[:space:]]#-*} ); n=$#lines
    (( n > max )) && { max=n; best=$out }
    (( st == 124 || st == 137 )) && { timedout=1; break }   # timed out: don't try the others
  done
  print -r -- "$best"
  # A timeout may be transient (cold start), so that result is not kept
  if [[ -n $cf ]] && (( ! timedout )) && command mkdir -p -m 700 $dir 2>/dev/null; then
    { print -r -- $key; print -r -- "$best" } >| $cf.$$ 2>/dev/null \
      && command mv -f $cf.$$ $cf 2>/dev/null
  fi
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

# Completes the options of words[1] from its help output. Returns non-zero
# when the plugin does not apply (disabled, denylisted, not an option word...)
# or nothing was suggested.
_zhc_options() {
  local cmd=${words[1]} enabled allow_paths path_cmd
  local ctx=":zhc:cmd:${cmd:t}"
  local -a deny ignore

  zstyle -s $ctx enabled enabled || enabled=yes
  zstyle -a $ctx denylist deny || deny=( $_zhc_default_denylist )
  zstyle -a $ctx ignore ignore || ignore=()
  zstyle -s $ctx allow-paths allow_paths || allow_paths=yes
  path_cmd=${~cmd} 2>/dev/null

  [[ $enabled == (yes|true|on|1) && $PREFIX == -* && -n $cmd ]] || return 1
  (( ${deny[(Ie)${cmd:t}]} == 0 )) || return 1
  (( $+commands[$cmd] )) \
    || [[ $allow_paths == (yes|true|on|1) && $path_cmd == */* && -f $path_cmd && -x $path_cmd ]] \
    || return 1

  local -a iargs
  local p
  for p in $ignore; do iargs+=( -i "$p" ); done
  _zhc_check_cache "$path_cmd" "$ctx" "$ignore"
  # Non-option words: files etc. This spec must come before "--": after it,
  # "pattern:descr:action" would give every option a mandatory argument.
  _arguments -s '*:arg: _default' -- "${iargs[@]}"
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
  _zhc_resolve $1; _zhc_stamp $REPLY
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
