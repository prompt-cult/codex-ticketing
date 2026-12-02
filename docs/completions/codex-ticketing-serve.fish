# fish completion for codex-ticketing-serve
complete -c codex-ticketing-serve -f
complete -c codex-ticketing-serve -n "__fish_use_subcommand" -a "status" -d "show running state"
complete -c codex-ticketing-serve -n "__fish_use_subcommand" -a "start" -d "start the server (idempotent)"
complete -c codex-ticketing-serve -n "__fish_use_subcommand" -a "stop" -d "stop the server"
complete -c codex-ticketing-serve -n "__fish_use_subcommand" -a "restart" -d "stop, then start"
complete -c codex-ticketing-serve -l repo-local -d "scope DB to this repo"
