# gen-winget-manifests.ps1 — generates winget manifests for a codex-ticketing release.
# The Windows portable ZIP and its published checksum are downloaded and verified;
# the generated manifests are the only output and nothing is submitted here.
[CmdletBinding()]
param(
    [string]$Tag,
    [string]$PackageIdentifier = "PromptCult.CodexTicketing",
    [string]$OutputDirectory = "dist\winget\manifests"
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if (-not $Tag) {
    $plugin = Get-Content -Raw (Join-Path $root "plugin.json") | ConvertFrom-Json
    $Tag = "v" + $plugin.version
}
if ($Tag -notmatch '^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$') {
    throw "Expected a stable vX.Y.Z tag, got '$Tag'."
}
$version = $Tag.Substring(1)
$asset = "codex-ticketing-windows-amd64.zip"
$checksumAsset = "codex-ticketing-windows-amd64.sha256"
$releaseBase = "https://github.com/prompt-cult/codex-ticketing/releases/download/$Tag"
$work = Join-Path $root (".tmp/winget-" + $PID)
New-Item -ItemType Directory -Force -Path $work | Out-Null

try {
    $release = Invoke-RestMethod -Uri "https://api.github.com/repos/prompt-cult/codex-ticketing/releases/tags/$Tag" -Headers @{ "User-Agent" = "codex-ticketing-release-tooling" }
    if ($release.draft -ne $false -or $release.tag_name -ne $Tag) {
        throw "Release '$Tag' is not the matching published release."
    }

    $tempFile = Join-Path $work $asset
    $tempChecksum = Join-Path $work $checksumAsset
    & curl.exe -fsSL --retry 3 --connect-timeout 15 --max-time 600 "$releaseBase/$asset" -o $tempFile
    if ($LASTEXITCODE -ne 0) { throw "Failed to download $asset" }
    & curl.exe -fsSL --retry 3 --connect-timeout 15 --max-time 30 "$releaseBase/$checksumAsset" -o $tempChecksum
    if ($LASTEXITCODE -ne 0) { throw "Failed to download $checksumAsset" }

    $checksumLine = (Get-Content -Raw $tempChecksum).Trim()
    $match = [regex]::Match($checksumLine, '^([0-9a-fA-F]{64}) [ *]([^\r\n]+)$')
    if (-not $match.Success -or $match.Groups[2].Value -ne $asset) {
        throw "Malformed or mismatched published checksum: $checksumAsset"
    }
    $computed = (Get-FileHash -Algorithm SHA256 $tempFile).Hash.ToLower()
    if ($computed -ne $match.Groups[1].Value.ToLower()) {
        throw "${asset}: computed $computed does not match the published $($match.Groups[1].Value)"
    }
    $hash = $computed.ToUpper()
    $releaseDate = ([datetime]$release.published_at).ToString("yyyy-MM-dd")

    $letters = $PackageIdentifier.Split(".")
    $outDir = Join-Path $OutputDirectory ($letters[0].Substring(0, 1).ToLower())
    foreach ($part in ($letters + $version)) { $outDir = Join-Path $outDir $part }
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
    $idPath = Join-Path $outDir $PackageIdentifier
    $description = "Tickets for your agents: immutable bodies, append-only comments, one shared SQLite DB"

    @"
# yaml-language-server: `$schema=https://aka.ms/winget-manifest.version.1.12.0.schema.json
PackageIdentifier: $PackageIdentifier
PackageVersion: $version
DefaultLocale: en-US
ManifestType: version
ManifestVersion: 1.12.0
"@ | Set-Content -NoNewline "$idPath.yaml" -Encoding ascii

    @"
# yaml-language-server: `$schema=https://aka.ms/winget-manifest.defaultLocale.1.12.0.schema.json
PackageIdentifier: $PackageIdentifier
PackageVersion: $version
PackageLocale: en-US
Publisher: prompt-cult
PublisherUrl: https://github.com/prompt-cult
PackageName: codex-ticketing
PackageUrl: https://github.com/prompt-cult/codex-ticketing
License: MIT OR Apache-2.0
LicenseUrl: https://github.com/prompt-cult/codex-ticketing/blob/main/LICENSE-MIT
Copyright: Copyright (c) codex-ticketing contributors
ShortDescription: $description
Moniker: codex-ticketing
Tags:
- tickets
- agents
- mcp
- project-management
ManifestType: defaultLocale
ManifestVersion: 1.12.0
"@ | Set-Content -NoNewline "$idPath.locale.en-US.yaml" -Encoding ascii

    @"
# yaml-language-server: `$schema=https://aka.ms/winget-manifest.installer.1.12.0.schema.json
PackageIdentifier: $PackageIdentifier
PackageVersion: $version
Platform:
- Windows.Desktop
MinimumOSVersion: 10.0.0.0
InstallerType: zip
NestedInstallerType: portable
NestedInstallerFiles:
- RelativeFilePath: codex-ticketing.cmd
  PortableCommandAlias: codex-ticketing
ReleaseDate: $releaseDate
Installers:
- Architecture: x64
  InstallerUrl: $releaseBase/$asset
  InstallerSha256: $hash
ManifestType: installer
ManifestVersion: 1.12.0
"@ | Set-Content -NoNewline "$idPath.installer.yaml" -Encoding ascii

    $wingetCommand = Get-Command winget -ErrorAction SilentlyContinue
    if ($wingetCommand) {
        & winget validate --manifest $outDir
        if ($LASTEXITCODE -ne 0) { throw "winget validate failed with exit code $LASTEXITCODE" }
    } else {
        Write-Host "winget is not on PATH; skipped winget validate."
    }

    Write-Host "manifests: $outDir"
    Write-Host "portable zip sha256: $hash"
} finally {
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
