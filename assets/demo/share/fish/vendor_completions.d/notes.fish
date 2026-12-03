# fish completion for the demo tool "notes" (as many tools install one)
complete -c notes -n __fish_use_subcommand -f -a add -d 'Add a note'
complete -c notes -n __fish_use_subcommand -f -a list -d 'List notes'
complete -c notes -n __fish_use_subcommand -f -a sync -d 'Sync with the server'
complete -c notes -n '__fish_seen_subcommand_from list' -l format -x -a 'table json markdown' -d 'Output format'
complete -c notes -n '__fish_seen_subcommand_from list' -l tag -x -d 'Only notes with this tag'
complete -c notes -n '__fish_seen_subcommand_from list' -s a -l all -d 'Include archived notes'
complete -c notes -s q -l quiet -d 'Say less'
