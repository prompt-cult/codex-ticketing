# Install

Codex Ticketing is a personal tool shared by all projects and agents on one
host. Install the plugin globally for the user; the default database is
`~/.codex/ticketing/tickets.db`, with the PID file and log beside it.

## Build from a checkout

```sh
just init           # typed tooling for the LuaJIT 5.1 ABI
just build          # fetch pinned Lunet runtime + types
./run.sh            # MCP server on :8099 (PORT/HOST/TICKETS_DB env)
just test           # full isolated local suite
```

## Personal global installation (macOS)

Install the current checkout as a versioned user-global release:

```sh
./scripts/install_global.sh                 # build + install to ~/.local/share/codex-ticketing/<version>
codex-ticketing-serve status                # PID-wrapper lifecycle
codex-ticketing-launchagent install         # run the service as a per-user LaunchAgent
```

## Homebrew

```sh
brew install prompt-cult/tap/codex-ticketing
codex-ticketing-serve status
codex-ticketing-launchagent install   # optional macOS login service
```

The formula installs the arm64 macOS archive or the matching Linux archive and
exposes the same lifecycle commands as a checkout install.

## Database resolution

- `TICKETS_DB` env — exact path (wins over everything)
- `--repo-local` — `<git repo root>/.ticketing/tickets.db`
- default — `~/.codex/ticketing/tickets.db` (shared, dir created at startup)

## Windows

The Windows release includes native PowerShell lifecycle scripts and does not
require a Unix shell:

```powershell
powershell -ExecutionPolicy Bypass -File windows/Start-CodexTicketing.ps1 -Wait
powershell -ExecutionPolicy Bypass -File windows/Status-CodexTicketing.ps1
powershell -ExecutionPolicy Bypass -File windows/Stop-CodexTicketing.ps1
```

The default Windows path is `%USERPROFILE%\.codex\ticketing\tickets.db`, with
`server.pid` beside it. Pass `-Database` for an explicitly isolated database.
