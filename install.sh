#!/usr/bin/env bash
# Installs as an oh-my-zsh custom plugin (symlink). Without oh-my-zsh, appends a source line to .zshrc.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
zshrc=${ZDOTDIR:-$HOME}/.zshrc
omz_custom=${ZSH_CUSTOM:-${ZSH:-$HOME/.oh-my-zsh}/custom}

if [[ -d $omz_custom ]]; then
  mkdir -p "$omz_custom/plugins"
  ln -sfn "$here" "$omz_custom/plugins/zsh-help-complete"
  echo "Linked: $omz_custom/plugins/zsh-help-complete -> $here"
  if [[ -f $zshrc ]] && grep -q 'zsh-help-complete' "$zshrc"; then
    echo ".zshrc already mentions zsh-help-complete."
  else
    echo "Now add 'zsh-help-complete' to the plugins=( ... ) list in .zshrc."
  fi
else
  line="source '$here/zsh-help-complete.plugin.zsh'"
  grep -qF "$line" "$zshrc" || printf '\n# must come after compinit\n%s\n' "$line" >> "$zshrc"
  echo "Added a source line to $zshrc (make sure it comes after compinit)."
fi
echo "To reload: exec zsh"
