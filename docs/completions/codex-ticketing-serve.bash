# bash completion for codex-ticketing-serve
_codex_ticketing_serve() {
	local cmds="status start stop restart"
	COMPREPLY=()
	if [[ $COMP_CWORD -eq 1 ]]; then
		COMPREPLY=( $(compgen -W "$cmds --repo-local" -- "${COMP_WORDS[COMP_CWORD]}") )
	fi
}
complete -F _codex_ticketing_serve codex-ticketing-serve
