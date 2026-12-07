# build-nsis.ps1 — build and optionally test the graphical NSIS installer.
#
# Usage: build-nsis.ps1 [-PayloadZip <codex-ticketing-windows-amd64.zip>]
#                      [-OutputDirectory dist] [-ReleaseTag vX.Y.Z]
#                      [-InstallationTest]
[CmdletBinding()]
param(
    [string]$PayloadZip,
    [string]$OutputDirectory = "dist",
    [string]$ReleaseTag,
    [switch]$InstallationTest
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

$makensis = Get-Command makensis.exe -ErrorAction SilentlyContinue
if (-not $makensis) {
    throw "NSIS is required. Install it with: choco install nsis -y"
}

$plugin = Get-Content -Raw (Join-Path $root "plugin.json") | ConvertFrom-Json
$version = [string]$plugin.version
if ($version -notmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$') {
    throw "plugin.json has a non-semver version: $version"
}
if (-not $ReleaseTag) { $ReleaseTag = "v$version" }
if ($ReleaseTag -ne "v$version") { throw "ReleaseTag '$ReleaseTag' does not match plugin.json version '$version'." }

if (-not $PayloadZip) { $PayloadZip = Join-Path $root ".tmp/dist/codex-ticketing-windows-amd64.zip" }
$PayloadZip = (Resolve-Path $PayloadZip).Path
$payloadName = Split-Path -Leaf $PayloadZip
$payloadChecksum = Join-Path (Split-Path -Parent $PayloadZip) ($payloadName -replace '\.zip$', '.sha256')
if (-not (Test-Path $payloadChecksum)) { throw "Missing payload checksum: $payloadChecksum" }
$checksumLine = (Get-Content -Raw $payloadChecksum).Trim()
$checksumMatch = [regex]::Match($checksumLine, '^([0-9a-fA-F]{64}) [ *]([^\r\n]+)$')
if (-not $checksumMatch.Success -or $checksumMatch.Groups[2].Value -ne $payloadName) { throw "Malformed payload checksum: $payloadChecksum" }
if ((Get-FileHash -Algorithm SHA256 $PayloadZip).Hash.ToLower() -ne $checksumMatch.Groups[1].Value.ToLower()) { throw "Payload SHA-256 mismatch" }

if ([IO.Path]::IsPathRooted($OutputDirectory)) { $output = [IO.Path]::GetFullPath($OutputDirectory) }
else { $output = [IO.Path]::GetFullPath((Join-Path $root $OutputDirectory)) }
New-Item -ItemType Directory -Force -Path $output | Out-Null

$stageRoot = Join-Path $root (".tmp/nsis-" + $PID)
if (Test-Path $stageRoot) { throw "Refusing to overwrite existing staging directory: $stageRoot" }
$stage = Join-Path $stageRoot "payload"
New-Item -ItemType Directory -Force -Path $stage | Out-Null
Expand-Archive -LiteralPath $PayloadZip -DestinationPath $stage

function Escape-Nsis([string]$Value) {
    return $Value.Replace('"', '\"')
}

$installerPath = Join-Path $output "codex-ticketing-$version-windows-x86_64-setup.exe"
$scriptPath = Join-Path $stageRoot "codex-ticketing.nsi"
$stageForNsis = Escape-Nsis $stage
$installRoot = '$PROGRAMFILES64\codex-ticketing'
$nsi = @"
Unicode true
Name "codex-ticketing $version"
OutFile "$(Escape-Nsis $installerPath)"
InstallDir "$installRoot"
RequestExecutionLevel admin
ShowInstDetails show
ShowUninstDetails show
Page directory
Page instfiles
UninstPage uninstConfirm
UninstPage instfiles

Section "codex-ticketing" SEC_MAIN
  SetOutPath "`$INSTDIR"
  File /r "${stageForNsis}\*"
  WriteUninstaller "`$INSTDIR\codex-ticketing-uninstall.exe"
SectionEnd

Section "Uninstall"
  RMDir /r "`$INSTDIR"
SectionEnd
"@
Set-Content -LiteralPath $scriptPath -Value $nsi -Encoding UTF8
& $makensis.Source /V2 $scriptPath
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $installerPath)) { throw "makensis failed to create $installerPath" }

$hash = (Get-FileHash -Algorithm SHA256 $installerPath).Hash.ToLower()
"$hash  $(Split-Path -Leaf $installerPath)" | Set-Content -NoNewline -Encoding ascii "$installerPath.sha256"

if ($InstallationTest) {
    $testRoot = Join-Path $env:TEMP ("codex-ticketing-nsis-test-" + $PID)
    if (Test-Path $testRoot) { throw "Refusing to overwrite existing test directory: $testRoot" }
    New-Item -ItemType Directory -Force -Path $testRoot | Out-Null
    try {
        $install = Start-Process -FilePath $installerPath -ArgumentList @('/S', "/D=$testRoot") -Wait -PassThru
        if ($install.ExitCode -ne 0) { throw "NSIS install failed with exit code $($install.ExitCode)" }
        $command = Join-Path $testRoot "codex-ticketing.cmd"
        if (-not (Test-Path $command)) { throw "Installed NSIS payload is missing codex-ticketing.cmd" }
        $text = (& $command --version | Out-String).Trim()
        if ($LASTEXITCODE -ne 0 -or $text -notmatch "codex-ticketing v$([regex]::Escape($version))") { throw "Installed command failed version check" }
        $uninstallerPath = Join-Path $testRoot "codex-ticketing-uninstall.exe"
        if (-not (Test-Path $uninstallerPath)) { throw "NSIS installer did not create $uninstallerPath" }
        $uninstall = Start-Process -FilePath $uninstallerPath -ArgumentList '/S' -Wait -PassThru
        if ($uninstall.ExitCode -ne 0) { throw "NSIS uninstall failed with exit code $($uninstall.ExitCode)" }
        Write-Host "NSIS install, command, and uninstall checks passed."
    } finally {
        if (Test-Path $testRoot) { Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

Write-Output "Built $installerPath"
