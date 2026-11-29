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
# _arguments calls this once per command and caches the result for the session.
_zhc_run() {
  setopt localoptions extendedglob
  local t h out best st to ctx=":zhc:cmd:${1:t}"
  local -i n max=-1
  local -a helps lines
  zstyle -s $ctx timeout t || t=5
  zstyle -a $ctx help-options helps || helps=( $_zhc_default_help_options )
  [[ $argv[-1] == --help ]] || helps=( $argv[-1] )
  argv[-1]=()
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
    (( st == 124 || st == 137 )) && break   # timed out: don't try the others
  done
  print -r -- "$best"
}

_zhc_default() {
  local cmd=${words[1]} enabled allow_paths path_cmd
  local ctx=":zhc:cmd:${cmd:t}"
  local -a deny ignore

  zstyle -s $ctx enabled enabled || enabled=yes
  zstyle -a $ctx denylist deny || deny=( $_zhc_default_denylist )
  zstyle -a $ctx ignore ignore || ignore=()
  zstyle -s $ctx allow-paths allow_paths || allow_paths=yes
  path_cmd=${~cmd} 2>/dev/null

  if [[ $enabled == (yes|true|on|1) && $PREFIX == -* && -n $cmd ]] \
     && (( ${deny[(Ie)${cmd:t}]} == 0 )) \
     && { (( $+commands[$cmd] )) || [[ $allow_paths == (yes|true|on|1) && $path_cmd == */* && -f $path_cmd && -x $path_cmd ]] }; then
    local -a iargs
    local p
    for p in $ignore; do iargs+=( -i "$p" ); done
    _arguments -s -- "${iargs[@]}" '*:arg: _default' && return 0
  fi
  _default "$@"
}

# _arguments runs --help through _call_program with the "options" tag; a
# command style starting with '-' is prepended to the original command.
zstyle ':completion:*:*:*:options' command '-_zhc_run'

compdef _zhc_default -default-
