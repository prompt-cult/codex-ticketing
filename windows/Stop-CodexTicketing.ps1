[CmdletBinding()]
param(
    [string]$Database = (Join-Path $env:USERPROFILE '.codex\ticketing\tickets.db'),
    [string]$StateRoot
)

$ErrorActionPreference = 'Stop'
if (-not $StateRoot) { $StateRoot = Split-Path -Parent $Database }
$PidFile = Join-Path $StateRoot 'server.pid'
if (-not (Test-Path -LiteralPath $PidFile)) {
    Write-Output 'codex-ticketing is not running'
    exit 0
}
$targetPid = [int](Get-Content -LiteralPath $PidFile -Raw).Trim()
$process = Get-Process -Id $targetPid -ErrorAction SilentlyContinue
if ($process) {
    Stop-Process -Id $targetPid -Force
    Write-Output "stopped codex-ticketing (pid=$targetPid)"
} else {
    Write-Output "removed stale codex-ticketing pid file (pid=$targetPid)"
}
Remove-Item -LiteralPath $PidFile -Force
