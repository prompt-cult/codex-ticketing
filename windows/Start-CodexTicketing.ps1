[CmdletBinding()]
param(
    [int]$Port = 8099,
    [string]$Database = (Join-Path $env:LOCALAPPDATA 'codex-ticketing\tickets.db'),
    [string]$RuntimeExecutable,
    [switch]$Wait
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$StateRoot = Join-Path $env:LOCALAPPDATA 'codex-ticketing'
$PidFile = Join-Path $StateRoot 'server.pid'
$HealthUrl = "http://127.0.0.1:$Port/"

New-Item -ItemType Directory -Force -Path $StateRoot, (Split-Path -Parent $Database) | Out-Null

if (-not $RuntimeExecutable) {
    $candidates = @(
        (Join-Path $Root 'lunet-run.exe'),
        (Join-Path $Root '.lunet\v0.21.6\lunet-run.exe')
    )
    $RuntimeExecutable = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
}
if (-not $RuntimeExecutable -or -not (Test-Path -LiteralPath $RuntimeExecutable)) {
    throw "Lunet runtime not found. Pass -RuntimeExecutable or install the bundled runtime."
}

if (Test-Path -LiteralPath $PidFile) {
    $existingPid = [int](Get-Content -LiteralPath $PidFile -Raw).Trim()
    $existing = Get-Process -Id $existingPid -ErrorAction SilentlyContinue
    if ($existing) {
        try {
            $response = Invoke-WebRequest -UseBasicParsing -Uri $HealthUrl -TimeoutSec 2
            if ($response.StatusCode -eq 200) {
                Write-Output "codex-ticketing already running (pid=$existingPid, port=$Port)"
                exit 0
            }
        } catch { }
        throw "PID file $PidFile names live process $existingPid, but $HealthUrl is not healthy. Stop that process or remove the stale PID record before starting port $Port."
    }
    Remove-Item -LiteralPath $PidFile -Force
}

try {
    $response = Invoke-WebRequest -UseBasicParsing -Uri $HealthUrl -TimeoutSec 2
    if ($response.StatusCode -eq 200) {
        throw "Port $Port is already serving codex-ticketing without a matching PID file. Refusing to start a duplicate."
    }
} catch {
    if ($_.Exception.Message -like "Port $Port is already serving*") { throw }
}

$psi = [Diagnostics.ProcessStartInfo]::new()
$psi.FileName = (Resolve-Path -LiteralPath $RuntimeExecutable).Path
$psi.WorkingDirectory = $Root
$psi.UseShellExecute = $false
$psi.EnvironmentVariables['PORT'] = [string]$Port
$psi.EnvironmentVariables['HOST'] = '127.0.0.1'
$psi.EnvironmentVariables['TICKETS_DB'] = (Resolve-Path -LiteralPath (Split-Path -Parent $Database)).Path + '\' + (Split-Path -Leaf $Database)
$psi.EnvironmentVariables['LUNET_VERSION'] = 'v0.21.6'
$psi.ArgumentList.Add('app/main.lua')

$process = [Diagnostics.Process]::new()
$process.StartInfo = $psi
$process.Start() | Out-Null
[IO.File]::WriteAllText($PidFile, [string]$process.Id)

if ($Wait) {
    for ($i = 0; $i -lt 30; $i++) {
        try {
            $response = Invoke-WebRequest -UseBasicParsing -Uri $HealthUrl -TimeoutSec 2
            if ($response.StatusCode -eq 200) { break }
        } catch { }
        if ($process.HasExited) { throw "codex-ticketing exited early before $HealthUrl became healthy." }
        Start-Sleep -Milliseconds 250
    }
}

Write-Output "started codex-ticketing (pid=$($process.Id), port=$Port, db=$Database)"
