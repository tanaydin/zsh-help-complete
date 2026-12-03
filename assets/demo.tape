# Records assets/demo.gif. Run from the repo root: vhs assets/demo.tape
# (needs vhs and ttyd: https://github.com/charmbracelet/vhs)
Output assets/demo.gif

Set Shell zsh
Set FontSize 20
Set Width 1100
Set Height 560
Set Padding 24
Set Theme "Catppuccin Mocha"
Set TypingSpeed 70ms

Hide
Type "export ZHC_ROOT=$PWD ZDOTDIR=$(mktemp -d); export XDG_CACHE_HOME=$ZDOTDIR/.cache; cp assets/demo/zshrc $ZDOTDIR/.zshrc; mkdir $ZDOTDIR/bin; cp assets/demo/deploy $ZDOTDIR/bin/; cp -R assets/demo/man $ZDOTDIR/; cd $ZDOTDIR; exec zsh" Enter
Sleep 1.5s
Type "clear" Enter
Sleep 300ms
Show

# Default settings: subcommands, options and values come from man pages;
# deploy itself is never run
Type "deploy "
Sleep 500ms
Tab
Sleep 2.5s
Type "ru"
Sleep 300ms
Tab
Sleep 600ms
Type "--"
Sleep 300ms
Tab
Sleep 2s
Type "e"
Sleep 300ms
Tab
Sleep 500ms
Tab
Sleep 2s
Type "p"
Sleep 300ms
Tab
Sleep 700ms
Type "--dr"
Sleep 300ms
Tab
Sleep 1.2s
Ctrl+U
Sleep 300ms

# Where the options come from
Type "zhc explain deploy run"
Sleep 400ms
Enter
Sleep 3.5s

# A command whose own zsh completion finds nothing here (zsh 5.9's _mv)
Type "mv --backup --"
Sleep 600ms
Tab
Sleep 5s
