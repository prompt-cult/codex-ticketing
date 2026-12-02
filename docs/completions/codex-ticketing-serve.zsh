#compdef codex-ticketing-serve
_codex_ticketing_serve() {
	local -a cmds
	cmds=(status start stop restart '--repo-local:scope DB to this repo')
	_describe 'command' cmds
}
compdef _codex_ticketing_serve codex-ticketing-serve
