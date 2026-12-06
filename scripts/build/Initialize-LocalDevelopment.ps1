#Requires -Version 7.0
[CmdletBinding()]
param([switch]$Restore, [switch]$InstallChromium, [string]$SdkRoot = 'C:\MSFS 2024 SDK')

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$repo = (Resolve-Path "$PSScriptRoot/../..").Path
Push-Location $repo
try {
    $checks = [ordered]@{ checkout = $repo; powershell = "$($PSVersionTable.PSVersion)" }
    $missing = @()
    foreach ($tool in @('git', 'dotnet', 'node', 'npm.cmd', 'python')) {
        if (Get-Command $tool -ErrorAction SilentlyContinue) {
            $checks[$tool] = "$(& $tool --version 2>&1)"
            if ($LASTEXITCODE -ne 0) { $missing += $tool }
        } else { $checks[$tool] = 'Unavailable'; $missing += $tool }
    }
    if ($checks.node -match '^v(\d+\.\d+\.\d+)' -and [version]$Matches[1] -lt [version]'22.12.0') { $missing += 'Node >=22.12.0' }
    $checks.sdk_pin = (Get-Content global.json -Raw | ConvertFrom-Json).sdk
    $checks.sdk_root = $SdkRoot
    $checks.simconnect_sdk = Test-Path (Join-Path $SdkRoot 'SimConnect SDK/lib/SimConnect.dll') -PathType Leaf
    $checks.msfs_package_tool = Test-Path (Join-Path $SdkRoot 'Tools/bin/fspackagetool.exe') -PathType Leaf
    $checks.vc_runtime = Test-Path "$env:SystemRoot/System32/vcruntime140_1.dll" -PathType Leaf
    $checks.docker = [bool](Get-Command docker -ErrorAction SilentlyContinue)
    $checks.postgresql_client = [bool](Get-Command psql -ErrorAction SilentlyContinue)
    $checks.wsl = if (Get-Command wsl -ErrorAction SilentlyContinue) { @(wsl --list --quiet 2>&1 | ForEach-Object { "$_".Replace("`0", '') }) } else { @() }
    $checks.free_bytes = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($repo)).AvailableFreeSpace
    $checks.loopback_ports = @(Get-NetTCPConnection -State Listen -LocalPort 5091,5092,5093 -ErrorAction SilentlyContinue | Select-Object LocalAddress,LocalPort,OwningProcess)
    $checks.processes = @(Get-Process -Name AeroScience,FlightSimulator,FlightSimulator2024,X-Plane -ErrorAction SilentlyContinue | Select-Object Id,ProcessName)
    . "$PSScriptRoot/../release/InnoSetup.ps1"
    try { $checks.inno = Resolve-InnoSetupCompiler } catch { $checks.inno = 'Unavailable' }
    . "$PSScriptRoot/Initialize-081NativeTools.ps1"
    try {
        Initialize-081NativeTools $repo
        $checks.native_compiler = (Get-Command cl.exe).Source
    } catch { $checks.native_compiler = $_.Exception.Message }

    if ($missing.Count) { throw "Missing or unusable core tools: $($missing -join ', ')." }
    if ($Restore) {
        dotnet restore AeroScience.sln --locked-mode
        if ($LASTEXITCODE) { throw 'Locked NuGet restore failed.' }
        npm.cmd ci --ignore-scripts
        if ($LASTEXITCODE) { throw 'Locked npm restore failed.' }
    }
    if ($InstallChromium) {
        node node_modules/@playwright/test/cli.js install chromium
        if ($LASTEXITCODE) { throw 'Pinned Playwright Chromium installation failed. Restore npm dependencies first.' }
    }
} finally {
    if (Test-Path node_modules/@playwright/test/cli.js) {
        $checks.playwright = "$(node node_modules/@playwright/test/cli.js --version)"
        $checks.chromium_executable = "$(node --input-type=module -e 'import {chromium} from "@playwright/test"; console.log(chromium.executablePath())')"
        $checks.chromium_present = Test-Path -LiteralPath $checks.chromium_executable -PathType Leaf
    } else { $checks.playwright = 'Unavailable; restore npm dependencies' }
    [IO.Directory]::CreateDirectory((Join-Path $repo 'artifacts/local-development')) | Out-Null
    $checks | ConvertTo-Json -Depth 6 | Tee-Object -FilePath artifacts/local-development/prerequisites.json
    Pop-Location
}
