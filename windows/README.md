# Windows

The release bundle contains the Lunet runtime and can be run without a Unix
shell. PowerShell 7 or Windows PowerShell 5.1 is sufficient.

Start a fresh local server and database:

```powershell
.\windows\Start-CodexTicketing.ps1 -Wait
```

The default endpoint is `http://127.0.0.1:8099/`. Use `-Port` and `-Database`
to select another loopback port or SQLite file. The script records the PID
under `%LOCALAPPDATA%\codex-ticketing`.

Check or stop the managed process:

```powershell
.\windows\Status-CodexTicketing.ps1
.\windows\Stop-CodexTicketing.ps1
```

The portable release includes `run.cmd` and `codex-ticketing.cmd` as well.
Those launchers are useful for one-shot commands; the PowerShell scripts are
the supported way to keep the GUI/MCP server running and stop it cleanly.
