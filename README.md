# codex-ticketing

Ticketing for Codex agents: a plugin that wraps an MCP server (Streamable
HTTP + legacy SSE, built on the [Lunet](https://github.com/lua-lunet/lunet)
runtime) exposing ticket tools. Tickets are **immutable records with an
append-only comment stream; status is the only field that ever changes.**

Mirrors [opencode-ticketing](https://github.com/prompt-cult/opencode-ticketing)
v2.2.5-46f95db semantics for Codex's MCP-based plugin model.

## What it does

| Tool | Purpose |
|---|---|
| `ticket_add` | Create a ticket (body written once, never rewritten); explicit `session_id` owner, optional `type` |
| `ticket_get` | Read a ticket + its comments |
| `ticket_list` | Filter by `session_id`, `status`, `type`/`types`, or `all=true` |
| `ticket_comment` | Append a short go/no-go note (≤1000 chars) |
| `ticket_status` | The only mutation; owner-gated (`pending\|in_progress\|completed\|cancelled\|superseded`) |
| `ticket_rules` | Delegatee banner |
| `ticket_help` | Full contract |
| `ticket_session_id` | Echo your session id |

Types: `unknown|task|bug|feature|chore|milestone` (default `unknown`).
Errors are `{code, message, corrected_call?}` — re-emit `corrected_call` to
recover in one call.

## Architecture

- `app/main.lua` — MCP server (transport adapted from `lua-lunet/lunet-mcp`
  tag v0.20.0-issue024; MCP 2025-03-26 Streamable HTTP + 2024-11-05 SSE).
- `app/store.lua` — SQLite ticket store (`lunet.sqlite3`, WAL, separate DB).
- `app/ui.lua` — compact session-scoped todo UI at `GET /ui/<session_id>/`
  (or all sessions at `/ui`). Its vanilla modules live in `app/web/`; ticket
  rows and drill-down comments are validated against RFC 8927 JTD schemas
  before display, with generated validators in `app/web/generated/`.
- `.lunet/$(LUNET_VERSION)/` — pinned Lunet runtime (fetched, never committed).
- `plugin.json` / `mcp.json` / `skills/` / `.agents/plugins/marketplace.json`
  — Codex plugin packaging.

## Requirements

- macOS arm64 (or the matching Lunet runtime archive for your platform).
- `lua` or `luajit` available for the fetcher.
- Codex CLI 0.169.0+ for the plugin flow.

## Build & run

```sh
make build          # fetch pinned Lunet runtime + types
./run.sh            # MCP server on :8099 (PORT/HOST/TICKETS_DB env)
```

The default port is 8099, matching the plugin's `mcp.json`; override with
`PORT` (or `HOST`).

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

### macOS managed service shim

Run the POSIX shim from this repository. It owns one PID file and one log
file beside the selected SQLite database, and it refuses to start a second
copy when the PID is still alive.

```sh
cd /Users/Shared/prompt-cult/codex-ticketing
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
is required. See the [service operations page](docs/index.md).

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
./run.sh            # server running
./test/test_mcp_flow.sh   # full MCP flow (initialize, tools, add/get/list/comment/status, error envelopes)
curl http://127.0.0.1:8099/ui      # all sessions
# In a browser: http://127.0.0.1:8099/ui/SESSION_ID/ for one session
make ui-init              # one-time pinned validator/checker setup
make ui-check             # generated validators, boundary tests, JSDoc typecheck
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

`make embed` builds `codex-ticketing-macos-arm64.run` (in
`.tmp/dist/codex-ticketing-macos-arm64/`): the app's Lua tree is compiled
INTO the binary via the official Lunet release SDK
(`lunet-macos-sdk.tar.gz`, v0.19.0) — `generate_embed_scripts.lua` →
blob header → `cc` + `liblunet-static.a`. The static core does not include
the optional extension loaders (`lunet.http`, `sqlite3`, `jsonic`, …), so
the runtime's `lunet/` loader tree is staged beside the binary (documented
SDK caveat). The app self-locates loaders (`.lunet/<ver>/` or `./lunet/`).

## Release (CI)

CI runs the full MCP flow test on every push/PR (`.github/workflows/ci.yml`).
On a `v*` tag, `release.yml` builds all four platform bundles
(`scripts/build_release.sh <macos|linux-amd64|linux-arm64|windows-amd64>` —
each fetches the pinned upstream lunet runtime and verifies its SHA-256
against the digest GitHub publishes per release asset, fail-closed), then
publishes the archives + per-asset `.sha256` digests + release notes
(`RELEASE.md`) to the GitHub release. Bundling is pure packaging (upstream
ships prebuilt `lunet-run` binaries), so one Linux runner builds every
platform.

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

The Lunet runtime is pinned (currently `v0.19.0`) and fetched via the
official release fetcher (`scripts/lunet_fetch_release_v<version>.lua`,
SHA-256 verified before extraction). `lua-lunet/lunet-mcp` is the transport
*reference only* (its Streamable HTTP skeleton inspired `app/main.lua`);
the binary we run is the upstream Lunet runtime itself, including the
sqlite3 driver (`lunet.sqlite3`).
