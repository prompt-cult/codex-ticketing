# codex-ticketing

Ticketing for Codex agents: a plugin that wraps an MCP server (Streamable
HTTP + legacy SSE, built on the [Lunet](https://github.com/lua-lunet/lunet)
runtime) exposing ticket tools. Tickets are **immutable records with an
append-only comment stream; status and ownership change only through restricted operations.**

Mirrors [opencode-ticketing](https://github.com/prompt-cult/opencode-ticketing)
v2.2.5-46f95db semantics for Codex's MCP-based plugin model.

## What it does

| Tool | Purpose |
|---|---|
| `ticket_add` | Create a ticket (body written once, never rewritten); explicit `session_id` owner, optional `type` |
| `ticket_get` | Read a ticket + its comments |
| `ticket_list` | Filter by `session_id`, `status`, `type`/`types`, or `all=true` |
| `ticket_comment` | Append a short go/no-go note (≤1000 chars) |
| `ticket_status` | Set status; owner-gated (`pending\|in_progress\|completed\|cancelled\|superseded`) |
| `ticket_adopt` | Atomically transfer ownership when `from_session_id` matches the current owner |
| `ticket_rules` | Delegatee banner |
| `ticket_help` | Full contract |
| `ticket_session_id` | Echo your session id |

Types: `unknown|task|bug|feature|chore|milestone` (default `unknown`).
Errors are `{code, message, corrected_call?}` — re-emit `corrected_call` to
recover in one call.

## Architecture

- `app/main.lua` — MCP server (transport adapted from `lua-lunet/lunet-mcp`
  tag v0.21.0-issue026; MCP 2025-03-26 Streamable HTTP + 2024-11-05 SSE).
- `app/store.lua` — SQLite ticket store (`lunet.sqlite3`, WAL, separate DB).
- `app/ui.lua` — compact session-scoped todo UI at `GET /ui/<session_id>/`
  (or all sessions at `/ui`). Its vanilla modules live in `app/web/`; ticket
  rows and drill-down comments are validated against RFC 8927 JTD schemas
  before display, with generated validators in `app/web/generated/`.
- `.lunet/$(LUNET_VERSION)/` — pinned Lunet runtime (fetched, never committed).
- `plugin.json` / `mcp.json` / `skills/` / `.agents/plugins/marketplace.json`
  — Codex plugin packaging.

## Requirements

- macOS arm64, Linux amd64/arm64, or Windows amd64 (the matching Lunet
  runtime archive is fetched automatically).
- `lua` or `luajit` available for the fetcher.
- Node.js 22 and npm for the browser-boundary tooling.
- Python 3 for the existing SQLite fixture and JSON test helpers.
- Codex CLI 0.169.0+ for the plugin flow.
- `git-veil` only for the local Homebrew tap deploy.

## Build & run

```sh
just build          # fetch pinned Lunet runtime + types
./run.sh            # MCP server on :8099 (PORT/HOST/TICKETS_DB env)
```

The default port is 8099, matching the plugin's `mcp.json`; override with
`PORT` (or `HOST`).

## Development tooling

Non-trivial build, release, test, and deployment tooling is typed Teal under
`tooling/`; see [`AGENTS.md`](AGENTS.md). Bootstrap and verify it with:

```sh
just init
just check
just gen-docs
```

## Personal global installation (macOS)

Install the current checkout as a versioned user-global release, independent
of any development checkout, and manage it with the two installed commands:

```sh
./scripts/install_global.sh                 # build + install to ~/.local/share/codex-ticketing/<version>
                                            # symlinks ~/.local/bin/codex-ticketing-serve
                                            #           ~/.local/bin/codex-ticketing-launchagent
codex-ticketing-serve status                # PID-wrapper lifecycle (start/restart/stop)
codex-ticketing-launchagent install         # run the service as a per-user LaunchAgent at login
codex-ticketing-launchagent status          # launchd state + HTTP health + address-in-use check
codex-ticketing-launchagent uninstall       # bootout + remove the plist (DB and log kept)
```

The LaunchAgent and the PID wrapper must never run at the same time:
`launchagent install` refuses while a `serve.sh`-managed server holds the
pid file, and `serve.sh` refuses to start when the port is already answered.

Homebrew users can install the packaged release instead:

```sh
brew install prompt-cult/tap/codex-ticketing
codex-ticketing-serve status
```

On Windows, use the native lifecycle scripts described in
[`windows/README.md`](windows/README.md). They manage the bundled Lunet
runtime, loopback server, PID file, log, and shared SQLite database without a
Unix shell. The default database is `%USERPROFILE%\.codex\ticketing\tickets.db`;
the PID file and log live beside it.

### macOS managed service shim

Run the POSIX shim from this repository. It owns one PID file and one log
file beside the selected SQLite database, and it refuses to start a second
copy when the PID is still alive.

```sh
PORT=8099 ./skills/codex-ticketing/serve.sh start --repo-local
PORT=8099 ./skills/codex-ticketing/serve.sh status --repo-local
PORT=8099 ./skills/codex-ticketing/serve.sh restart --repo-local
PORT=8099 ./skills/codex-ticketing/serve.sh stop --repo-local
```

With `--repo-local`, the database is `.ticketing/tickets.db`, the PID is
`.ticketing/server.pid`, and the log is `.ticketing/server.log`. Set
`TICKETS_DB=/absolute/path/tickets.db` instead when the database must live
elsewhere; the PID and log are then beside that database. The shim is a
process manager, not a launchd registration: run it from a login shell or
add the same command to a user-owned launchd plist if automatic login-start
is required. See the [service operations page](docs/src/index.md).

### Ticket DB location

Resolution order (highest priority first):

| Mode | Location |
|---|---|
| `TICKETS_DB` env | Exact path as given (parent dir created at startup) |
| `--repo-local` flag | `<git repo root>/.ticketing/tickets.db` (created at startup) |
| Default | `~/.codex/ticketing/tickets.db` — one shared ticket DB across all sessions and repos; the directory is created at startup |

By default the DB is shared: every Codex agent on the machine sees the same
tickets in one SQLite file. Pass `--repo-local` to opt a run into per-repo
isolation (`.ticketing/` in the nearest git repo root, falling back to the
cwd outside a repo). There is no migration: existing `.lunet/tickets.db`
files stay where they are — point `TICKETS_DB` at an old file to read it.

## Test

```sh
just init           # Teal, lua-cjson and LuaSocket for the LuaJIT 5.1 ABI
just ui-init        # pinned validator generator + JS checker dependencies
just test           # full isolated suite: UI, migration and MCP flow
just ui-check       # generated-file drift, browser-boundary tests and JSDoc typecheck
just test-mcp       # MCP flow only, against an isolated ephemeral-port server
```

To run the server as a managed background daemon, use the skill's wrapper
(`status`/`start`/`stop`/`restart`, pid file next to the ticket DB):

```sh
./skills/codex-ticketing/serve.sh status
./skills/codex-ticketing/serve.sh start [--repo-local]
```

For the installed plugin, use `PORT=8099` and the shared database, matching
`mcp.json`. Open `http://127.0.0.1:8099/ui/<session_id>/` to see one agent
session as a compact todo list. `http://127.0.0.1:8099/ui/` shows all sessions.
Use the up/down arrows to change a session's saved display order. Moves apply
to the tickets currently visible under the status/type filters. New session
views default to pending and in-progress tickets; choose `All statuses` to see
completed/cancelled tickets.
Order is UI metadata in its own SQLite table and does not change a ticket's
immutable body, status, or creation id.

## Single-file embedded executable (L5 stretch)

`just embed` builds `codex-ticketing-macos-arm64.run` (in
`.tmp/dist/codex-ticketing-macos-arm64/`): the app's Lua tree is compiled
INTO the binary via the official Lunet release SDK
(`lunet-macos-sdk.tar.gz`, v0.21.6) — `generate_embed_scripts.lua` →
blob header → `cc` + `liblunet-static.a`. The static core does not include
the optional extension loaders (`lunet.http`, `sqlite3`, `jsonic`, …), so
the runtime's `lunet/` loader tree is staged beside the binary (documented
SDK caveat). The app self-locates loaders (`.lunet/<ver>/` or `./lunet/`).

## Release and local tap deploy

CI runs the full local suite on code changes; docs-only pushes are skipped.
On a `v*` tag, `release.yml` validates the tagged commit, checks generated-file
drift, builds all four platform bundles, verifies checksums and embedded
versions, smoke-tests the host archive, and publishes only after every gate
passes.

The Homebrew token stays in the repository's `git-veil` vault. After the GitHub
release is published, deploy the formula locally:

```sh
just deploy-tap <version>
brew install prompt-cult/tap/codex-ticketing
```

`deploy-tap` reads `.env` with `git-veil cat .env`; no tap token is stored in
GitHub Actions. See [`docs/src/release.md`](docs/src/release.md) for the full
release and solo-deploy runbook.

## Install as a Codex plugin (local marketplace)

```sh
codex plugin marketplace add /path/to/codex-ticketing
codex plugin add codex-ticketing@codex-ticketing
```

The plugin's `mcp.json` points at `http://127.0.0.1:8099/mcp`
(Streamable HTTP). Start the server first; in an interactive Codex session
approve the MCP tool when prompted.

## Ownership model

MCP provides no harness session context. Every tool that needs an owner
takes an explicit `session_id` parameter. Know your own session id
(`ticket_session_id`) and pass it explicitly; never invent one. Only the
owner may change status; any session may append comments.

## Upstream

The Lunet runtime is pinned (currently `v0.21.6`) and fetched via the
official release fetcher (`scripts/lunet_fetch_release_v<version>.lua`,
SHA-256 verified before extraction). `lua-lunet/lunet-mcp` is the transport
*reference only* (its Streamable HTTP skeleton inspired `app/main.lua`);
the binary we run is the upstream Lunet runtime itself, including the
sqlite3 driver (`lunet.sqlite3`).
