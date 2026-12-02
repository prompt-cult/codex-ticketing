# build-msi.ps1 — build the Windows MSI for a codex-ticketing release.
#
# Usage: build-msi.ps1 [-PayloadZip <codex-ticketing-windows-amd64.zip>] [-OutputDirectory dist]
#
# The MSI installs the release bundle tree (run.cmd launcher, lunet runtime,
# app/, skills/) into ProgramFiles64Folder\codex-ticketing and puts that
# directory on the system PATH. WiX Toolset v4+ (dotnet tool) is required.
[CmdletBinding()]
param(
    [string]$PayloadZip,
    [string]$OutputDirectory = "dist"
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

if (-not (Get-Command wix -ErrorAction SilentlyContinue)) {
    throw "WiX Toolset v4+ is required. Install it with: dotnet tool install --global wix"
}

# 1. Version from plugin.json (single source of truth).
$pluginJson = Get-Content -Raw (Join-Path $root "plugin.json")
$versionMatch = [regex]::Match($pluginJson, '"version"\s*:\s*"([^"]+)"')
if (-not $versionMatch.Success) { throw "Could not read the version from plugin.json" }
$version = $versionMatch.Groups[1].Value

# 2. Stage the payload zip into a plain tree (WiX wants a directory).
if (-not $PayloadZip) {
    $PayloadZip = Join-Path $root ".tmp/dist/codex-ticketing-windows-amd64.zip"
}
if (-not (Test-Path $PayloadZip)) { throw "Missing payload zip: $PayloadZip" }

$stage = Join-Path $env:TEMP "codex-ticketing-msi-$PID"
if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
Expand-Archive -Path $PayloadZip -DestinationPath $stage

try {
    # 3. Generate the component XML from the staged tree (recursive file walk).
    $components = New-Object System.Text.StringBuilder
    [void]$components.AppendLine('  <Fragment>')
    [void]$components.AppendLine('    <ComponentGroup Id="ProductComponents" Directory="INSTALLFOLDER">')
    $componentId = 0
    Get-ChildItem -Path $stage -Recurse -File | ForEach-Object {
        $componentId++
        $relative = $_.FullName.Substring($stage.Length + 1).Replace('\', '/')
        [void]$components.AppendLine('      <Component Id="Component' + $componentId + '" Guid="*">')
        [void]$components.AppendLine('        <File Id="File' + $componentId + '" Source="' + $_.FullName + '" Name="' + $relative + '" />')
        [void]$components.AppendLine('      </Component>')
    }
    [void]$components.AppendLine('    </ComponentGroup>')
    [void]$components.AppendLine('  </Fragment>')

    $wxsPath = Join-Path $env:TEMP "codex-ticketing-components.wxs"
    Set-Content -Path $wxsPath -Value $components.ToString() -Encoding UTF8

    # 4. Build the MSI.
    $output = Join-Path $root $OutputDirectory
    New-Item -ItemType Directory -Force -Path $output | Out-Null
    $msi = Join-Path $output "codex-ticketing-$version-windows-x86_64.msi"

    & wix build `
        (Join-Path $root "installer/codex-ticketing.wxs") `
        $wxsPath `
        -arch x64 `
        -d "ProductVersion=$version" `
        -o $msi
    if ($LASTEXITCODE -ne 0) { throw "wix build failed with exit code $LASTEXITCODE" }

    $hash = (Get-FileHash -Algorithm SHA256 $msi).Hash.ToLower()
    $digestPath = "$msi.sha256"
    "$hash  $(Split-Path -Leaf $msi)" | Set-Content -NoNewline $digestPath

    Get-FileHash -Algorithm SHA256 $msi | Format-List
    Write-Host "Created $msi"
} finally {
    Remove-Item -Recurse -Force $stage -ErrorAction SilentlyContinue
}
