# Windows

The release bundle contains the Lunet runtime and can be run without a Unix
shell. PowerShell 7 or Windows PowerShell 5.1 is sufficient.

Start a fresh local server and database:

```powershell
.\windows\Start-CodexTicketing.ps1 -Wait
```

The default endpoint is `http://127.0.0.1:8099/`. Use `-Port` and `-Database`
to select another loopback port or SQLite file. The default shared database is
`%USERPROFILE%\.codex\ticketing\tickets.db`; the PID file is beside it at
`%USERPROFILE%\.codex\ticketing\server.pid`.

When using `-Database` for an isolated run, pass the same path to `Status` and
`Stop` so they find the PID beside that database.

Check or stop the managed process:

```powershell
.\windows\Status-CodexTicketing.ps1
.\windows\Stop-CodexTicketing.ps1
```

The portable release includes `run.cmd` and `codex-ticketing.cmd` as well.
Those launchers are useful for one-shot commands; the PowerShell scripts are
the supported way to keep the GUI/MCP server running and stop it cleanly.

## Codex plugin installation

From an extracted release or checkout, register the directory as a local
Codex marketplace and install the plugin:

```powershell
codex plugin marketplace add C:\path\to\codex-ticketing
codex plugin add codex-ticketing@codex-ticketing
```

The plugin's `mcp.json` uses `http://127.0.0.1:8099/mcp`. Start the server
before using the ticket tools and keep the server, MCP client, and browser UI
on the same port and database.
