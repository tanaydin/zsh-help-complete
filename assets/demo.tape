# Records assets/demo.gif. Run from the repo root: vhs assets/demo.tape
# (needs vhs and ttyd: https://github.com/charmbracelet/vhs)
Output assets/demo.gif

Set Shell zsh
Set FontSize 18
Set Width 1100
Set Height 640
Set Padding 24
Set Theme "Catppuccin Mocha"
Set TypingSpeed 70ms

Hide
Type "export ZHC_ROOT=$PWD ZDOTDIR=$(mktemp -d); export XDG_CACHE_HOME=$ZDOTDIR/.cache; cp assets/demo/zshrc $ZDOTDIR/.zshrc; mkdir $ZDOTDIR/bin; cp assets/demo/deploy assets/demo/notes $ZDOTDIR/bin/; cp -R assets/demo/man assets/demo/share $ZDOTDIR/; cd $ZDOTDIR; exec zsh" Enter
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
Ctrl+L
Sleep 300ms

# A tool without a man page but with a fish completion file
Type "notes "
Sleep 400ms
Tab
Sleep 2s
Type "li"
Sleep 300ms
Tab
Sleep 500ms
Type "--"
Sleep 300ms
Tab
Sleep 2s
Type "f"
Sleep 300ms
Tab
Sleep 400ms
Tab
Sleep 1.8s
Ctrl+U
Ctrl+L
Sleep 400ms

# Where the options come from (nothing is run)
Type "zhc explain deploy run"
Sleep 400ms
Enter
Sleep 3.5s
Ctrl+L
Sleep 300ms

# A completion file of its own, written from the man page
Type "zhc generate --print deploy"
Sleep 400ms
Enter
Sleep 4s
Ctrl+L
Sleep 300ms

# A command whose own zsh completion finds nothing here (zsh 5.9's _mv)
Type "mv --backup --"
Sleep 600ms
Tab
Sleep 4s
