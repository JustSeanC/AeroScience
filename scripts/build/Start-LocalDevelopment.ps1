#Requires -Version 7.0
[CmdletBinding()]
param(
    [ValidateSet('Offline', 'MSFS', 'XPlane')][string]$Simulator = 'Offline',
    [switch]$RefreshWeb,
    [switch]$RebuildLocales,
    [switch]$OpenDashboard,
    [string]$SimConnectRuntime
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$repo = (Resolve-Path "$PSScriptRoot/../..").Path
$root = Join-Path $repo 'artifacts/local-development'
[IO.Directory]::CreateDirectory($root) | Out-Null
$control = [IO.File]::Open((Join-Path $root 'session.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
$originalMode = $env:AEROSCIENCE_P08_SIMULATOR
$originalBrowser = $env:AEROSCIENCE_P08_OPEN_DASHBOARD
$started = $false
$verified = $false
Push-Location $repo
try {
    $state = Join-Path $root 'session.json'
    if ($RebuildLocales) {
        node scripts/build/build-locales.mjs
        if ($LASTEXITCODE) { throw 'Locale generation failed.' }
    }
    if ($RefreshWeb) {
        $session = Get-Content -LiteralPath $state -Raw | ConvertFrom-Json
        $process = Get-Process -Id $session.pid -ErrorAction Stop
        $expectedPath = Join-Path $root "$($session.instance)/app/AeroScience.exe"
        if ($process.Path -ne $expectedPath -or $process.StartTime.ToUniversalTime().Ticks -ne $session.started) {
            throw 'There is no matching live development companion.'
        }
        $web = Join-Path (Split-Path $expectedPath) 'wwwroot'
        Copy-Item -Path 'src/AeroScience.Engine/wwwroot/*' -Destination $web -Recurse -Force
        Write-Host 'Reload http://127.0.0.1:5091/ in the browser. Native/embedded resources require a rebuild.'
        return
    }
    if (Get-Process -Name AeroScience -ErrorAction SilentlyContinue) { throw 'Close the running AeroScience companion normally before starting development.' }
    if (Get-NetTCPConnection -State Listen -LocalPort 5091 -ErrorAction SilentlyContinue) { throw 'Development port 5091 is in use.' }
    if ($Simulator -eq 'MSFS' -and !(Test-Path -LiteralPath $SimConnectRuntime -PathType Leaf)) {
        throw 'Pass -SimConnectRuntime with a locally authorized x64 SDK runtime for explicit MSFS testing.'
    }
    . "$PSScriptRoot/Initialize-081NativeTools.ps1"
    Initialize-081NativeTools $repo
    $source = (git rev-parse HEAD).Trim()
    if ($LASTEXITCODE) { throw 'Cannot resolve development source.' }
    $dirty = [bool](git status --porcelain)
    if ($LASTEXITCODE) { throw 'Cannot resolve development working-tree state.' }
    $instance = [guid]::NewGuid().ToString('N')
    $attempt = Join-Path $root $instance
    $app = Join-Path $attempt 'app'
    $properties = @('-p:AeroScienceCandidate081=true', '-p:AeroScienceLocalDevelopment=true', '-p:Version=0.8.2-dev', '-p:AssemblyVersion=0.8.2.0', '-p:FileVersion=0.8.2.0', '-p:InformationalVersion=0.8.2-dev', '-p:Product=AeroScience Local Development', '-p:AssemblyTitle=AeroScience Local Development', "-p:AeroScienceCandidateInstance=$instance", "-p:SourceRevisionId=$source", "-p:LidarBuildDirectory=$attempt/native")
    dotnet restore src/AeroScience.Desktop --locked-mode --artifacts-path "$attempt/obj" @properties
    if ($LASTEXITCODE) { throw 'Locked development restore failed.' }
    dotnet build src/AeroScience.Desktop -c Release --no-restore --artifacts-path "$attempt/obj" --output $app @properties
    if ($LASTEXITCODE) { throw 'Development desktop build failed.' }
    if ($Simulator -eq 'MSFS') { Copy-Item -LiteralPath $SimConnectRuntime -Destination (Join-Path $app 'SimConnect.dll') }

    $profile = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) "AeroScience-Development-v0.8.2/$instance"
    for ($ancestor = [IO.DirectoryInfo]::new($profile); $ancestor; $ancestor = $ancestor.Parent) {
        if ($ancestor.Exists -and ($ancestor.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Development profile contains a junction or link.' }
    }
    if (Test-Path -LiteralPath $profile) { throw 'Expected a fresh development profile.' }
    [IO.Directory]::CreateDirectory($profile) | Out-Null
    @{ version = 1; source_commit = $source; instance = $instance } | ConvertTo-Json | Set-Content "$profile/candidate-profile.json"
    @{ MissionDirectory = "$profile/Missions"; ScienceLibraryDirectory = "$profile/ScienceLibrary"; SetupCompleted = $true } |
        ConvertTo-Json | Set-Content "$profile/settings.json"

    $env:AEROSCIENCE_P08_SIMULATOR = $Simulator
    $env:AEROSCIENCE_P08_OPEN_DASHBOARD = if ($OpenDashboard) { '1' } else { $null }
    $process = Start-Process -FilePath (Join-Path $app 'AeroScience.exe') -WorkingDirectory $app -PassThru
    $session = @{ pid = $process.Id; started = $process.StartTime.ToUniversalTime().Ticks; instance = $instance; source_commit = $source; source_dirty = $dirty; profile = $profile; simulator = $Simulator }
    $session | ConvertTo-Json | Set-Content -LiteralPath $state
    $started = $true
    $session | ConvertTo-Json | Set-Content -LiteralPath "$attempt/session.json"
    $base = 'http://127.0.0.1:5091'
    $health = $null
    for ($try = 0; $try -lt 30 -and !$health -and !$process.HasExited; $try++) {
        try { $health = Invoke-RestMethod "$base/api/health" -TimeoutSec 2 }
        catch { Start-Sleep -Seconds 1 }
    }
    if (!$health) { throw "Development engine startup timed out. Inspect the companion and the session log under $profile." }
    Invoke-RestMethod "$base/api/session" -Method Post -ContentType 'application/json' -Body '{}' -Headers @{ Origin = $base } -SessionVariable browserSession | Out-Null
    $build = Invoke-RestMethod "$base/api/build" -WebSession $browserSession
    if ($build.sourceCommit -ne $source -or $build.profile -ne 'local-development' -or $build.port -ne 5091) {
        throw 'The development engine build did not match the launched source and profile.'
    }
    $build | ConvertTo-Json | Set-Content -LiteralPath "$attempt/runtime.json"
    $verified = $true
    Write-Host "Development session $instance at $base with profile $profile"
} finally {
    Pop-Location
    $env:AEROSCIENCE_P08_SIMULATOR = $originalMode
    $env:AEROSCIENCE_P08_OPEN_DASHBOARD = $originalBrowser
    $control.Dispose()
    if ($started -and !$verified) {
        try { & "$PSScriptRoot/Stop-LocalDevelopment.ps1" }
        catch { Write-Warning "Development startup cleanup needs attention: $($_.Exception.Message)" }
    }
}
