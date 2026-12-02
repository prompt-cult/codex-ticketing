# build-msi.ps1 — build the Windows MSI for a codex-ticketing release.
#
# Usage: build-msi.ps1 [-PayloadZip <codex-ticketing-windows-amd64.zip>]
#                      [-OutputDirectory dist] [-ReleaseTag vX.Y.Z]
#                      [-InstallationTest]
#
# The MSI installs the release bundle tree into ProgramFiles64Folder\codex-ticketing,
# adds that directory to the machine PATH, and exposes codex-ticketing.cmd.
# WiX Toolset v4+ (dotnet tool) is required. -InstallationTest performs a real
# msiexec install, command/PATH checks, and uninstall on the current machine.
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

if (-not (Get-Command wix -ErrorAction SilentlyContinue)) {
    throw "WiX Toolset v4+ is required. Install it with: dotnet tool install --global wix"
}

$plugin = Get-Content -Raw (Join-Path $root "plugin.json") | ConvertFrom-Json
$version = [string]$plugin.version
if ($version -notmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$') {
    throw "plugin.json has a non-semver version: $version"
}
if (-not $ReleaseTag) { $ReleaseTag = "v$version" }
if ($ReleaseTag -ne "v$version") {
    throw "ReleaseTag '$ReleaseTag' does not match plugin.json version 'v$version'."
}

if (-not $PayloadZip) {
    $PayloadZip = Join-Path $root ".tmp/dist/codex-ticketing-windows-amd64.zip"
}
$PayloadZip = (Resolve-Path $PayloadZip).Path
$payloadName = Split-Path -Leaf $PayloadZip
$payloadChecksum = Join-Path (Split-Path -Parent $PayloadZip) ($payloadName -replace '\.zip$', '.sha256')
if (-not (Test-Path $payloadChecksum)) { throw "Missing payload checksum: $payloadChecksum" }
$checksumLine = (Get-Content -Raw $payloadChecksum).Trim()
$checksumMatch = [regex]::Match($checksumLine, '^([0-9a-fA-F]{64}) [ *]([^\r\n]+)$')
if (-not $checksumMatch.Success -or $checksumMatch.Groups[2].Value -ne $payloadName) {
    throw "Malformed or mismatched payload checksum: $payloadChecksum"
}
$payloadHash = (Get-FileHash -Algorithm SHA256 $PayloadZip).Hash.ToLower()
if ($payloadHash -ne $checksumMatch.Groups[1].Value.ToLower()) {
    throw "Payload SHA-256 mismatch for $payloadName"
}

if ([IO.Path]::IsPathRooted($OutputDirectory)) {
    $output = [IO.Path]::GetFullPath($OutputDirectory)
} else {
    $output = [IO.Path]::GetFullPath((Join-Path $root $OutputDirectory))
}
New-Item -ItemType Directory -Force -Path $output | Out-Null

$stageRoot = Join-Path $root (".tmp/msi-" + $PID)
if (Test-Path $stageRoot) { Remove-Item -Recurse -Force $stageRoot }
$stage = Join-Path $stageRoot "payload"
New-Item -ItemType Directory -Force -Path $stage | Out-Null
Expand-Archive -Path $PayloadZip -DestinationPath $stage

function Escape-Xml([string]$Value) {
    return [System.Security.SecurityElement]::Escape($Value)
}

try {
    $relativeDirectories = @(
        Get-ChildItem -Path $stage -Force -Recurse -Directory |
            ForEach-Object { $_.FullName.Substring($stage.Length + 1) }
    )
    $directoryIds = @{ '.' = 'INSTALLFOLDER' }
    $counter = 0
    foreach ($relative in ($relativeDirectories | Sort-Object -Property @{Expression = { ($_ -split '[\\/]').Count } }, @{Expression = { $_ } })) {
        $counter++
        $directoryIds[$relative] = "PayloadDir$counter"
    }

    $components = New-Object System.Text.StringBuilder
    [void]$components.AppendLine('  <Fragment>')
    [void]$components.AppendLine('    <ComponentGroup Id="ProductComponents">')
    $fileCounter = 0
    foreach ($file in (Get-ChildItem -Path $stage -Force -Recurse -File | Sort-Object FullName)) {
        $fileCounter++
        $relative = $file.FullName.Substring($stage.Length + 1)
        $parent = Split-Path -Parent $relative
        if (-not $parent) { $parent = '.' }
        $directoryId = $directoryIds[$parent]
        if (-not $directoryId) { throw "No directory mapping for $relative" }
        [void]$components.AppendLine("      <Component Id=""PayloadComponent$fileCounter"" Guid=""*"" Directory=""$(Escape-Xml $directoryId)"">")
        [void]$components.AppendLine("        <File Id=""PayloadFile$fileCounter"" Source=""$(Escape-Xml $file.FullName)"" Name=""$(Escape-Xml $file.Name)"" KeyPath=""yes"" />")
        [void]$components.AppendLine('      </Component>')
    }
    [void]$components.AppendLine('    </ComponentGroup>')

    foreach ($relative in ($relativeDirectories | Sort-Object -Property @{Expression = { ($_ -split '[\\/]').Count } }, @{Expression = { $_ } })) {
        $parent = Split-Path -Parent $relative
        if (-not $parent) { $parent = '.' }
        $parentId = $directoryIds[$parent]
        if (-not $parentId) { throw "No parent directory mapping for $relative" }
        [void]$components.AppendLine("    <DirectoryRef Id=""$(Escape-Xml $parentId)"">")
        [void]$components.AppendLine("      <Directory Id=""$(Escape-Xml $directoryIds[$relative])"" Name=""$(Escape-Xml (Split-Path -Leaf $relative))"" />")
        [void]$components.AppendLine('    </DirectoryRef>')
    }
    [void]$components.AppendLine('  </Fragment>')
    $componentsBody = @(
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<Wix xmlns="http://wixtoolset.org/schemas/v4/wxs">'
        $components.ToString()
        '</Wix>'
    ) -join "`r`n"

    $wxsPath = Join-Path $stageRoot "components.wxs"
    Set-Content -Path $wxsPath -Value $componentsBody -Encoding UTF8

    $msi = Join-Path $output "codex-ticketing-$version-windows-x86_64.msi"
    & wix build `
        (Join-Path $root "installer/codex-ticketing.wxs") `
        $wxsPath `
        -arch x64 `
        -d "ProductVersion=$version" `
        -o $msi
    if ($LASTEXITCODE -ne 0) { throw "wix build failed with exit code $LASTEXITCODE" }
    if (-not (Test-Path $msi)) { throw "WiX did not produce the expected MSI: $msi" }

    $hash = (Get-FileHash -Algorithm SHA256 $msi).Hash.ToLower()
    "$hash  $(Split-Path -Leaf $msi)" | Set-Content -NoNewline -Encoding ascii "$msi.sha256"

    $portable = Join-Path $output "codex-ticketing-windows-amd64-portable.zip"
    Copy-Item -Path $PayloadZip -Destination $portable -Force
    $portableHash = (Get-FileHash -Algorithm SHA256 $portable).Hash.ToLower()
    "$portableHash  $(Split-Path -Leaf $portable)" | Set-Content -NoNewline -Encoding ascii "$portable.sha256"

    if ($InstallationTest) {
        $installRoot = Join-Path $env:ProgramFiles "codex-ticketing"
        if (Test-Path $installRoot) { throw "Refusing to test over an existing install at $installRoot" }
        $installLog = Join-Path $output "msi-install.log"
        $uninstallLog = Join-Path $output "msi-uninstall.log"
        $attempted = $false
        try {
            $attempted = $true
            $installArguments = @('/i', "`"$msi`"", '/qn', '/norestart', '/l*v', "`"$installLog`"")
            $installProcess = Start-Process -FilePath "msiexec.exe" -ArgumentList $installArguments -Wait -PassThru
            if ($installProcess.ExitCode -ne 0) {
                throw "MSI install failed with exit code $($installProcess.ExitCode); see $installLog"
            }
            foreach ($required in @("codex-ticketing.cmd", "run.cmd", "lunet-run.exe", "plugin.json", ".agents\plugins\marketplace.json")) {
                if (-not (Test-Path (Join-Path $installRoot $required))) {
                    throw "Installed MSI is missing $required"
                }
            }
            $commandOutput = & (Join-Path $installRoot "codex-ticketing.cmd") --version
            $commandText = ($commandOutput | Out-String).Trim()
            if ($LASTEXITCODE -ne 0 -or $commandText -notmatch "codex-ticketing v$([regex]::Escape($version))") {
                throw "Installed codex-ticketing command failed its version check"
            }
            $machinePath = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment').Path
            if (($machinePath -split ';') -notcontains $installRoot) {
                throw "MSI did not add $installRoot to the machine PATH"
            }
            Write-Host "MSI install, command, and PATH checks passed."
        } finally {
            if ($attempted) {
                $uninstallArguments = @('/x', "`"$msi`"", '/qn', '/norestart', '/l*v', "`"$uninstallLog`"")
                $uninstallProcess = Start-Process -FilePath "msiexec.exe" -ArgumentList $uninstallArguments -Wait -PassThru
                if ($uninstallProcess.ExitCode -ne 0) {
                    throw "MSI uninstall failed with exit code $($uninstallProcess.ExitCode); see $uninstallLog"
                }
                if (Test-Path $installRoot) { throw "MSI uninstall left $installRoot behind" }
                $machinePath = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment').Path
                if (($machinePath -split ';') -contains $installRoot) {
                    throw "MSI uninstall left its PATH entry behind"
                }
                Write-Host "MSI uninstall and cleanup checks passed."
            }
        }
    }

    Get-FileHash -Algorithm SHA256 $msi | Format-List
    Write-Host "Created $msi"
    Write-Host "Created $portable"
} finally {
    Remove-Item -Recurse -Force $stageRoot -ErrorAction SilentlyContinue
}
