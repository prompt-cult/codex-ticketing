# Lifecycle

```sh
codex-ticketing-serve status    # read-only; exits non-zero when down
codex-ticketing-serve start     # idempotent: stale pid cleaned, detached start, wait for HTTP
codex-ticketing-serve restart   # stop + start
codex-ticketing-serve stop      # stop and remove the pid file
```

From a checkout the same commands live on the shim:
`./skills/codex-ticketing/serve.sh {status|start|restart|stop} [--repo-local]`.

`start` checks the PID before launching, removes only a stale PID file, uses
`setsid` when available, detaches standard input, and waits for the HTTP root
endpoint to answer. `status` is read-only and returns a non-zero exit status
when the service is down.

## LaunchAgent (macOS)

`codex-ticketing-launchagent install|upgrade|status|uninstall` manages the
per-user LaunchAgent `org.prompt-cult.codex-ticketing`. The plist sets `PORT`
(default 8099) and `HOME` explicitly (launchd does not expand `~`), logs to
`~/.codex/ticketing/launchd.log`, and uses `RunAtLoad` + `KeepAlive` so
launchd restarts the service if it exits.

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

## Windows

The Windows release uses native PowerShell scripts. They share the same
default port and database contract as the POSIX lifecycle wrapper:

```powershell
powershell -ExecutionPolicy Bypass -File windows/Start-CodexTicketing.ps1 -Wait
powershell -ExecutionPolicy Bypass -File windows/Status-CodexTicketing.ps1
powershell -ExecutionPolicy Bypass -File windows/Stop-CodexTicketing.ps1
```

The shared database is `%USERPROFILE%\.codex\ticketing\tickets.db`; the PID
file is `%USERPROFILE%\.codex\ticketing\server.pid`. `-Database` selects an
explicit alternate SQLite file, and its PID is kept beside that file.
