---
name: codex-ticketing
description: Create, read, comment on, and update tickets from Codex. Use when asked to track work, open a ticket, triage a queue, or delegate a subagent with a ticket owner.
---

# Codex Ticketing

Tickets are the center of attention: an agent creates a ticket, numbers its
todo item with the ticket number, stores the plan (spec) in the ticket as an
**immutable body**, then delegates work. Anyone can fetch the ticket to see
what was decided and why.

## Laws

- **Immutability** — the body (`md_content`) is written once at creation and
  never rewritten. The only write after creation is `ticket_comment`
  (append-only, 1000 chars max) and `ticket_status`.
- **One ticket per subagent** — when you delegate a subagent, the subagent
  does work against exactly one ticket, and its launch prompt names that
  ticket's number and the owner's session_id.
- **Session ids are explicit** — MCP provides no harness session context.
  Every tool that needs an owner takes a `session_id` parameter. Know your
  own session id (call `ticket_session_id`) and pass it explicitly. Never
  invent or guess one.
- **Statuses**: `pending | in_progress | completed | cancelled | superseded`.
  Only the owner (the session that created the ticket) may change status.
- **Types**: `unknown | task | bug | feature | chore | milestone` (default
  `unknown`).
- **Errors**: tools return `{code, message, corrected_call?}`. Re-emit
  `corrected_call` to recover in one call.

## Delegatee implementation standard

The delegatee MUST honestly implement the ticket to a professional standard,
including writing tests and updating documentation. Use markdown-driven
development and red-green TDD where appropriate, and follow the repository's
conventions.

The delegatee may inspect and edit the checkout, run tests, and use `git add`
to stage a good implementation. It must not commit, push, create a PR, or
watch/poll CI; the delegator reviews the staged diff, runs the final checks, and
owns the commit and PR.

After staging, the delegatee must append a short ticket comment reporting
success or failure, the number of tests added, and any suggested follow-on work
noticed outside its lane. Keep the comment within the 1000-character limit.

## Personal global installation

Codex Ticketing is a personal tool shared by all projects and agents on this
machine. Install the plugin globally for the user
(`scripts/install_global.sh` → `~/.local/share/codex-ticketing/<version>/`
with `codex-ticketing-serve` / `codex-ticketing-launchagent` in
`~/.local/bin`). The default database is `~/.codex/ticketing/tickets.db`;
keep its PID and log beside it. Do not select a repository database simply
because the current working directory is a repository: use `TICKETS_DB` only
when the user explicitly wants a separate database, and `--repo-local` for
development or isolated testing. Check the configured endpoint and port
ownership before starting; ensure the server and client use the same port
and database. The browser UI uses the same service and database.

On macOS the service can run as a per-user LaunchAgent
(`codex-ticketing-launchagent install|upgrade|status|uninstall`, label
`org.prompt-cult.codex-ticketing`): it survives sessions and logins via
`RunAtLoad` + `KeepAlive`, and refuses to install while a serve.sh-managed
server holds the pid file — the two lifecycles must never compete. See
[`docs/src/index.md`](../../docs/src/index.md) for the operator runbook.

## Server lifecycle

The MCP server must be running for the tools to answer: `http://127.0.0.1:8099/mcp`
(override with `PORT`). Use `serve.sh` (POSIX `sh`, executable, and living in
this skill's directory) instead of spawning servers yourself. It is the
supported macOS PID-management shim; do not launch `run.sh` in the background
by hand:

1. **Find**: check the pid file next to the ticket DB —
   `~/.codex/ticketing/server.pid` (default), beside a `TICKETS_DB` path, or
   `<git repo root>/.ticketing/server.pid` (`--repo-local`). A live pid there
   means the shared server is up; **do not spawn another**.
2. **Start** (stale pid file or none at all): `serve.sh start` — idempotent:
   it cleans up a stale pid file, starts the server detached from the invoking
   shell, and waits until it answers. Use `--repo-local` for a database and
   PID/log files under the current repository's `.ticketing/` directory.
3. **Restart** after config/env changes: `serve.sh restart` (stop + start).
4. **Stop**: `serve.sh stop`. **Inspect**: `serve.sh status` (exit non-zero
   when down) reports pid, port, and effective DB path.

The PID file and log live beside the selected database: `.ticketing/server.pid`
and `.ticketing/server.log` for `--repo-local`, or beside `TICKETS_DB` when it
is set. The shim uses `setsid` when available on macOS and always detaches
stdin, so the daemon survives the shell that started it. See the repository's
[`docs/src/index.md`](../../docs/src/index.md) for the operator-facing runbook.

## Windows lifecycle

Windows uses the native PowerShell lifecycle scripts in the release's
`windows/` directory. PowerShell 5.1 or PowerShell 7 is sufficient; no Unix
shell is required.

```powershell
.\windows\Start-CodexTicketing.ps1 -Wait
.\windows\Status-CodexTicketing.ps1
.\windows\Stop-CodexTicketing.ps1
```

The default endpoint is `http://127.0.0.1:8099/`, matching `mcp.json`. Use
`-Port` and `-Database` when an isolated endpoint or SQLite file is required.
Pass the same `-Database` value to `Status` and `Stop` for that isolated run.
The default shared database is `%USERPROFILE%\.codex\ticketing\tickets.db`,
with `server.pid` beside it. The Windows wrapper refuses to treat a live PID
as healthy unless that PID's configured endpoint answers. The portable release also contains `run.cmd` and
`codex-ticketing.cmd` for one-shot launches; the PowerShell scripts are the
managed-server entry point.

## Codex plugin installation

Install the checkout or extracted release as a local Codex marketplace, then
install the plugin. The plugin registers the MCP endpoint from `mcp.json`:

```powershell
codex plugin marketplace add C:\path\to\codex-ticketing
codex plugin add codex-ticketing@codex-ticketing
```

Start the server before using the ticket tools, and use the same `PORT` and
database for the server, MCP client, and browser UI.

## Browser todo list

The local browser UI is served by the same process. With the plugin's configured
port, open `http://127.0.0.1:8099/ui/<session_id>/` to see one session, or
`http://127.0.0.1:8099/ui/` to browse all sessions. Use the session id the agent
already knows for its ticket calls; do not invent one. The session page is a
compact todo list with saved up/down display ordering. Reordering is available
within the currently visible status/type-filtered session list. New session
views default to pending and in-progress tickets; choose `All statuses` for
completed/cancelled tickets. The all-session view is for browsing and does not offer reorder controls. The page can create a
ticket from the collapsed `+ Add` control; in a session view, the current
session id is applied automatically. Expanding a ticket's `Details` loads its
append-only comments with their author session ids and timestamps.

## Foreground work

When the user says a ticket or task must be worked **in the foreground**, the
outer (coordinator) agent does the work itself: no background subagent and no
delegation of that work. Foreground work stays live in front of the user because
it is either **HiTL (human-in-the-loop)**, where the human approves or acts at
each step, or **HoTL (human-on-the-loop)**, where the human watches in real time
and can halt the work at any moment.

## Flow

1. `ticket_add` with `todo` (one line), `md_content` (spec), `session_id`
   (yours), optional `type` → returns the permanent ticket number N.
2. Mirror in your todo list as `N: <todo>`.
3. Work the ticket. Comment go/no-go with `ticket_comment`.
4. On completion, `ticket_status id=N session_id=<owner> status=completed`.
