---
layout: default
title: codex-ticketing service operations
---

# codex-ticketing service operations

This repository provides a small POSIX `sh` process-management shim for the
macOS ticketing daemon:

```sh
PORT=8099 ./skills/codex-ticketing/serve.sh start --repo-local
```

## Files and paths

With `--repo-local`, the service uses:

| Item | Path |
| --- | --- |
| SQLite database | `.ticketing/tickets.db` |
| PID file | `.ticketing/server.pid` |
| Server log | `.ticketing/server.log` |
| MCP endpoint | `http://127.0.0.1:8099/mcp` |
| Session todo UI | `http://127.0.0.1:8099/ui/<session_id>/` |
| All-session UI | `http://127.0.0.1:8099/ui/` |

If `TICKETS_DB` is set to an absolute path, the database, PID file, and log
are kept together beside that database. This makes it safe to run the shim
from the repository containing the database or from another checkout.

## Lifecycle

```sh
PORT=8099 ./skills/codex-ticketing/serve.sh status --repo-local
PORT=8099 ./skills/codex-ticketing/serve.sh start --repo-local
PORT=8099 ./skills/codex-ticketing/serve.sh restart --repo-local
PORT=8099 ./skills/codex-ticketing/serve.sh stop --repo-local
```

`start` checks the PID before launching, removes only a stale PID file, uses
`setsid` when available, detaches standard input, and waits for the HTTP root
endpoint to answer. `restart` stops the PID recorded by the selected database
path before starting the replacement. `status` is read-only and returns a
non-zero exit status when the service is down.

## Windows lifecycle

Windows releases use the native PowerShell scripts and the same shared default
database as the installed plugin:

```powershell
powershell -ExecutionPolicy Bypass -File windows/Start-CodexTicketing.ps1 -Wait
powershell -ExecutionPolicy Bypass -File windows/Status-CodexTicketing.ps1
powershell -ExecutionPolicy Bypass -File windows/Stop-CodexTicketing.ps1
```

The default database is `%USERPROFILE%\.codex\ticketing\tickets.db` and the
PID file is beside it. Use `-Database` when intentionally isolating a run.

## Personal global installation

For the personal-service setup (one shared database for every project and
agent on this host), install a versioned release away from any development
checkout:

```sh
./scripts/install_global.sh     # -> ~/.local/share/codex-ticketing/<version>/
                                # + ~/.local/bin/codex-ticketing-serve
                                # + ~/.local/bin/codex-ticketing-launchagent
```

The installed release keeps the defaults: database
`~/.codex/ticketing/tickets.db` with PID and log beside it, MCP endpoint
`http://127.0.0.1:8099/mcp`. Do not select a repository database simply
because the current working directory is a repository: `TICKETS_DB` is only
for an explicitly wanted separate database, and `--repo-local` is reserved
for development and isolated testing.

## LaunchAgent (macOS)

`codex-ticketing-launchagent` (or `scripts/launchagent.sh` from a checkout)
manages the per-user LaunchAgent `org.prompt-cult.codex-ticketing`, which
keeps the service available across sessions and logins:

```sh
codex-ticketing-launchagent install     # write the plist + launchctl bootstrap
codex-ticketing-launchagent status      # launchd state, HTTP health, address-in-use check
codex-ticketing-launchagent upgrade     # re-point at the newest installed release
codex-ticketing-launchagent uninstall   # bootout + remove the plist (DB/log kept)
codex-ticketing-launchagent render      # print the plist XML without touching launchd
```

The plist sets `PORT` (default 8099) and `HOME` explicitly (launchd does not
expand `~`), logs to `~/.codex/ticketing/launchd.log`, and uses
`RunAtLoad` + `KeepAlive` so launchd restarts the service if it exits.

**Coordination rules.** The agent and the PID wrapper must never run the same
database at once:

- `install`/`upgrade` refuse while a live `server.pid` exists — run
  `codex-ticketing-serve stop` first.
- `install`/`upgrade` refuse when the port answers for a process this tooling
  does not own; identify it with
  `lsof -nP -iTCP:8099 -sTCP:LISTEN` (override with `--force`).
- Conversely, `serve.sh start` refuses to spawn when the port is already
  answered but no live pid file exists (typical launchd ownership).

`status` surfaces `address in use` errors recorded in `launchd.log` together
with the recovery commands; after installing a new release, run `upgrade` so
launchd's `ProgramArguments` point at the new `run.sh`.


## Browser todo list

The UI uses the same database as the MCP server. Open the session URL above to
see one agent's tickets in a compact list; `/ui/` shows all sessions. Up/down
controls change a separate per-session display order without changing ticket
content, status, or creation id. New session views default to pending and
in-progress tickets. When filtered, moves reorder adjacent tickets within the
visible filtered list; the server checks the expected neighbor and current
order so a stale page cannot silently overwrite a newer move. The all-session
view is read-only for ordering. Expanding a row's Details fetches and displays
the ticket's chronological comments, including author session and timestamp.

## Recovery

If the PID file is stale:

```sh
PORT=8099 ./skills/codex-ticketing/serve.sh status --repo-local
PORT=8099 ./skills/codex-ticketing/serve.sh start --repo-local
tail -n 100 .ticketing/server.log
```

Before starting, check that the configured port is not owned by another
process. The shim does not kill an unrelated process merely because it uses
the same port.

## Verification

Run the complete isolated suite from a checkout:

```sh
just test
```

The suite checks generated validator drift, browser-boundary behavior, legacy
display-order migration and the MCP request/response flow. Test servers use
ephemeral loopback ports and are stopped automatically.
