#!/usr/bin/env zsh
# Times what the first Tab does with a help text: cleaning it and reading
# its subcommands, arguments and options (tests/corpus: real help output),
# and what a later Tab does (the session memo). Prints a table; with
# BENCH_MAX_MS (total of the first column) exceeded it warns, and with
# BENCH_FAIL=1 it fails. Usage: zsh -f tests/bench.zsh
emulate -L zsh
setopt extendedglob
zmodload zsh/datetime
root=${0:A:h:h}
tmp=$(mktemp -d); trap 'rm -rf $tmp' EXIT
export HOME=$tmp XDG_CACHE_HOME=$tmp/.cache
autoload -U compinit; compinit -u -d $tmp/zcd
source $root/zsh-help-complete.plugin.zsh
integer reps=${BENCH_REPS:-5}
typeset -F first total=0 later t
typeset -a sargs vargs
print -r -- "tool                 bytes   first Tab (ms)   later Tab (ms)"
for f in $root/tests/corpus/*.txt; do
  raw=$(<$f)
  # first Tab: everything read anew (no session memo), best of $reps
  first=1e9
  repeat $reps; do
    _zhc_cm_reply=() _zhc_cm_names=() _zhc_pa_REPLY=() _zhc_pa_reply=() _zhc_vs_sargs=() _zhc_vs_vargs=()
    t=$EPOCHREALTIME
    _zhc_clean "$raw"; text=$REPLY
    _zhc_commands "$text" bench
    _zhc_posaction "$text" bench
    sargs=() vargs=(); _zhc_value_specs "$text"
    _zhc_vs_sargs[bench]=${(pj:\0:)sargs} _zhc_vs_vargs[bench]=${(pj:\0:)vargs}
    t=$(( (EPOCHREALTIME - t) * 1000 ))
    (( t < first )) && first=t
  done
  # later Tab: from the session memo
  t=$EPOCHREALTIME
  repeat $reps; do
    _zhc_commands "$text" bench
    _zhc_posaction "$text" bench
    sargs=( ${(ps:\0:)_zhc_vs_sargs[bench]} ) vargs=( ${(ps:\0:)_zhc_vs_vargs[bench]} )
  done
  later=$(( (EPOCHREALTIME - t) * 1000 / reps ))
  total+=first
  printf '%-18s %7d   %14.1f   %14.2f\n' ${f:t:r} ${#raw} $first $later
done
printf '%-18s %7s   %14.1f\n' total '' $total
if [[ -n $BENCH_MAX_MS ]] && (( total > BENCH_MAX_MS )); then
  msg="parsing the corpus took $(printf %.0f $total) ms, more than $BENCH_MAX_MS ms"
  [[ -n $GITHUB_ACTIONS ]] && print -r -- "::warning title=benchmark::$msg" || print -r -- "warning: $msg"
  (( ${BENCH_FAIL:-0} )) && exit 1
fi
exit 0
