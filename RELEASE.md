# codex-ticketing @VERSION@

## Highlights

- Typed Teal tooling with a clean-clone bootstrap, generated man pages and
  shell completions.
- Fail-closed release automation with deterministic archives, checksum and
  embedded-version verification, and draft-before-publish semantics.
- Local Homebrew tap deployment backed by the repository's `git-veil` vault.
- Hardened server lifecycle, MCP validation, SQLite concurrency and browser
  origin handling.
- Windows MSI, NSIS graphical installer, and WinGet distribution alongside the four platform archives.
- Native Windows PowerShell lifecycle scripts are included in the Windows bundle.
- Compact session todo view with saved ordering, lazy comments and RFC 8927
  browser-boundary validation.

A ticketing plugin for Codex agents: immutable tickets, append-only comments,
status-only mutation, session-scoped ownership — a local MCP server built on
the upstream [lua-lunet/lunet](https://github.com/lua-lunet/lunet) runtime
(v0.21.6, fetched and SHA-256 verified), transport adapted from
[lua-lunet/lunet-mcp](https://github.com/lua-lunet/lunet-mcp) as a reference.

## What's in each archive

`codex-ticketing-<os>-<arch>.tar.gz` (`.zip` for Windows), with a `.sha256`
digest beside each asset:

- `app/` — the MCP server (Streamable HTTP + legacy SSE, 8 ticket tools)
- `lunet-run[.exe]` + `lunet/` — the pinned upstream runtime, including the
  SQLite driver used by the ticket store
- `run.sh` (`run.cmd` on Windows) — launcher (default port 8099,
  `PORT`/`HOST` env). Ticket DB: `TICKETS_DB` env > `--repo-local` flag
  (`<git repo root>/.ticketing/tickets.db`) > default
  `~/.codex/ticketing/tickets.db` (shared, dir created at startup).
- `scripts/launchagent.sh` — macOS per-user LaunchAgent manager
  (`install|upgrade|status|uninstall|render`) for `org.prompt-cult.codex-ticketing`.
- `skills/codex-ticketing/serve.sh` — server lifecycle wrapper
  (status/start/stop/restart) with a pid file beside the ticket DB
- `windows/Start-CodexTicketing.ps1`, `Status-CodexTicketing.ps1`, and
  `Stop-CodexTicketing.ps1` — native Windows lifecycle with the shared default
  database at `%USERPROFILE%\.codex\ticketing\tickets.db` and PID beside it
- `plugin.json`, `mcp.json`, `skills/`, `.agents/plugins/marketplace.json` —
  Codex plugin packaging (local marketplace)
- `test_mcp_flow.sh` — the full MCP flow test
- `LICENSE-MIT`, `LICENSE-APACHE`, `THIRD_PARTY.md` — license and notice files

## Quick start

```sh
mkdir -p codex-ticketing-macos
tar -xzf codex-ticketing-macos.tar.gz -C codex-ticketing-macos
cd codex-ticketing-macos
./run.sh                                # or run.cmd on Windows
# UI:        http://127.0.0.1:8099/ui
# MCP:       http://127.0.0.1:8099/mcp  (Streamable HTTP)
# Flow test: ./test_mcp_flow.sh 8099
```

On Windows, run `powershell -ExecutionPolicy Bypass -File
windows/Start-CodexTicketing.ps1 -Wait`; inspect with the matching `Status`
script and stop with `Stop`. The default Windows database is
`%USERPROFILE%\.codex\ticketing\tickets.db`, matching the documented shared
database used by the Codex plugin.

## Install as a Codex plugin (local marketplace)

```sh
codex plugin marketplace add <extracted-dir>
codex plugin add codex-ticketing@codex-ticketing
```

## Tools

`ticket_add`, `ticket_get`, `ticket_list`, `ticket_comment`, `ticket_status`,
`ticket_rules`, `ticket_help`, `ticket_session_id` — full contract via
`ticket_help`. Ticket bodies are immutable; comments are append-only (1000
chars); status is the only mutation and is owner-gated; superseded tickets
soft-delete and stay recoverable with `include_deleted`.

## User-global install (macOS) and LaunchAgent

```sh
mkdir -p ~/.local/share/codex-ticketing/@VERSION@
tar -xzf codex-ticketing-macos.tar.gz -C ~/.local/share/codex-ticketing/@VERSION@
~/.local/share/codex-ticketing/@VERSION@/scripts/launchagent.sh install
```

Or from a checkout: `./scripts/install_global.sh` builds, installs the
versioned release and symlinks `codex-ticketing-serve` and
`codex-ticketing-launchagent` into `~/.local/bin`. The LaunchAgent keeps the
shared server (`~/.codex/ticketing/tickets.db`, port 8099) alive across
sessions and logins; `launchagent.sh status` reports launchd state, HTTP
health and any address-in-use recorded in `~/.codex/ticketing/launchd.log`.
See `docs/src/index.md` for the operator runbook.

## 中文

各平台压缩包（`codex-ticketing-<os>-<arch>.tar.gz`，Windows 为 `.zip`）内含：
`app/` MCP 服务器、上游 lua-lunet/lunet v0.21.6 运行时（含 SQLite 驱动）、
`run.sh`（Windows 为 `run.cmd`）启动脚本、Codex 插件打包文件（plugin.json、
mcp.json、skills/、marketplace.json）以及完整 MCP 流程测试脚本。每个资产旁
均附 `.sha256` 校验文件，并包含 `LICENSE-MIT`、`LICENSE-APACHE` 与
`THIRD_PARTY.md`。安装方式见上方命令；工具契约通过 `ticket_help` 获取。
