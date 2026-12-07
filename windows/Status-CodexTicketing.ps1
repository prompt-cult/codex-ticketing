[CmdletBinding()]
param([string]$StateRoot = (Join-Path $env:LOCALAPPDATA 'codex-ticketing'))

$PidFile = Join-Path $StateRoot 'server.pid'
if (-not (Test-Path -LiteralPath $PidFile)) {
    Write-Output 'codex-ticketing is not running'
    exit 1
}
$targetPid = [int](Get-Content -LiteralPath $PidFile -Raw).Trim()
$process = Get-Process -Id $targetPid -ErrorAction SilentlyContinue
if (-not $process) {
    Write-Output "codex-ticketing has a stale pid file (pid=$targetPid)"
    exit 1
}
Write-Output "codex-ticketing is running (pid=$targetPid)"
