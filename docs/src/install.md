# Install

Codex Ticketing is a personal tool shared by all projects and agents on one
host. Install the plugin globally for the user; the default database is
`~/.codex/ticketing/tickets.db`, with the PID file and log beside it.

## Build from a checkout

```sh
make build          # fetch pinned Lunet runtime + types
./run.sh            # MCP server on :8099 (PORT/HOST/TICKETS_DB env)
```

## Personal global installation (macOS)

Install the current checkout as a versioned user-global release:

```sh
./scripts/install_global.sh                 # build + install to ~/.local/share/codex-ticketing/<version>
codex-ticketing-serve status                # PID-wrapper lifecycle
codex-ticketing-launchagent install         # run the service as a per-user LaunchAgent
```

## Database resolution

- `TICKETS_DB` env — exact path (wins over everything)
- `--repo-local` — `<git repo root>/.ticketing/tickets.db`
- default — `~/.codex/ticketing/tickets.db` (shared, dir created at startup)
