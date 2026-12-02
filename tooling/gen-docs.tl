-- Tooling record: gen-docs.tl — emit the committed man page and shell
-- completions for the lifecycle commands. They carry the current version,
-- so run after any version bump and commit the output (git-veil pattern).
local record M
   generate: function(): {string}
end

local man_page = [[.TH CODEX-TICKETING-SERVE 1 "codex-ticketing {VERSION}"
.SH NAME
codex-ticketing-serve \- lifecycle wrapper for the codex-ticketing MCP server
.SH SYNOPSIS
.B codex-ticketing-serve
[\fBstatus\fR|\fBstart\fR|\fBstop\fR|\fBrestart\fR] [\-\-repo\-local]
.SH DESCRIPTION
Manages the shared ticketing server through a pid file written next to
wherever the ticket DB resolves to. Default DB is
.I ~/.codex/ticketing/tickets.db
(shared by all projects and agents on the host); \fBTICKETS_DB\fR overrides
it, \fB\-\-repo\-local\fR scopes it to the current git repository's
.I .ticketing/
directory (development only).
.SH COMMANDS
.TP
.B status
Show running state, pid, port and DB path. Exits non-zero when down.
.TP
.B start
Idempotent: clean a stale pid file, start the server detached, wait for it
to answer. Refuses to start a duplicate when the port is already answered
by an instance with no live pid file (e.g. the launchd agent).
.TP
.B stop
Stop the server and remove the pid file.
.TP
.B restart
Stop, then start.
.SH ENVIRONMENT
.TP
.B PORT
Server port (default 8099, matching the plugin's mcp.json).
.TP
.B TICKETS_DB
Explicit database path; wins over everything.
.SH SEE ALSO
.BR codex-ticketing-launchagent (1)
]]

local bash_completion = [==[# bash completion for codex-ticketing-serve
_codex_ticketing_serve() {
	local cmds="status start stop restart"
	COMPREPLY=()
	if [[ $COMP_CWORD -eq 1 ]]; then
		COMPREPLY=( $(compgen -W "$cmds --repo-local" -- "${COMP_WORDS[COMP_CWORD]}") )
	fi
}
complete -F _codex_ticketing_serve codex-ticketing-serve
]==]

local zsh_completion = [[#compdef codex-ticketing-serve
_codex_ticketing_serve() {
	local -a cmds
	cmds=(status start stop restart '--repo-local:scope DB to this repo')
	_describe 'command' cmds
}
compdef _codex_ticketing_serve codex-ticketing-serve
]]

local fish_completion = [[# fish completion for codex-ticketing-serve
complete -c codex-ticketing-serve -f
complete -c codex-ticketing-serve -n "__fish_use_subcommand" -a "status" -d "show running state"
complete -c codex-ticketing-serve -n "__fish_use_subcommand" -a "start" -d "start the server (idempotent)"
complete -c codex-ticketing-serve -n "__fish_use_subcommand" -a "stop" -d "stop the server"
complete -c codex-ticketing-serve -n "__fish_use_subcommand" -a "restart" -d "stop, then start"
complete -c codex-ticketing-serve -l repo-local -d "scope DB to this repo"
]]

local record Spec
   path: string
   body: string
end

function M.generate(): {string}
   local version = require("version").current()
   local written: {string} = {}
   local files: {Spec} = {
      { path = "docs/man/codex-ticketing-serve.1", body = man_page:gsub("{VERSION}", version) },
      { path = "docs/completions/codex-ticketing-serve.bash", body = bash_completion },
      { path = "docs/completions/codex-ticketing-serve.zsh", body = zsh_completion },
      { path = "docs/completions/codex-ticketing-serve.fish", body = fish_completion },
   }
   for _, spec in ipairs(files) do
      os.execute("mkdir -p \"$(dirname \"" .. spec.path .. "\")\"")
      local fh = assert(io.open(spec.path, "w"))
      fh:write(spec.body)
      fh:close()
      written[#written + 1] = spec.path
   end
   return written
end

return M
