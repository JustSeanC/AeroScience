#Requires -Version 7.0
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')][string]$ExpectedSourceCommit,
    [Parameter(Mandatory)][string]$ArtifactsPath,[Parameter(Mandatory)][string]$OutputDirectory,[switch]$AllowUnsignedBeta)
$ErrorActionPreference='Stop';$PSNativeCommandUseErrorActionPreference=$false
if(-not $IsWindows -or [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture -ne 'X64'){throw 'Beta081 publication requires Windows x64; structural output alone is not a complete SDK installer.'}
$repo=(Resolve-Path "$PSScriptRoot/../..").Path;$policy=Join-Path $repo 'scripts/release/beta_release_081.py'
. "$PSScriptRoot/Initialize-081NativeTools.ps1"
Initialize-081NativeTools $repo
Push-Location $repo
try {
    python $policy source-check --source $ExpectedSourceCommit
    if($LASTEXITCODE -ne 0){throw 'Exact clean main, develop/v0.8.1 or pinned detached source is required.'}
    python $policy publication-paths --folder $OutputDirectory --intermediate $ArtifactsPath
    if($LASTEXITCODE -ne 0){throw 'Fresh opt-in beta081 publication paths were refused.'}
    $native=Join-Path $ArtifactsPath 'native-lidar'
    $properties=@('-p:AeroScienceBeta081=true',"-p:SourceRevisionId=$ExpectedSourceCommit","-p:LidarBuildDirectory=$native")
    dotnet restore AeroScience.sln --locked-mode --artifacts-path $ArtifactsPath @properties
    if($LASTEXITCODE -ne 0){throw 'Beta081 locked restore failed. Do not regenerate dependency locks.'}
    dotnet publish src/AeroScience.Desktop -c Release -r win-x64 --self-contained true --no-restore --artifacts-path $ArtifactsPath @properties -o $OutputDirectory
    if($LASTEXITCODE -ne 0){throw 'Beta081 Windows publication failed.'}
    foreach($name in 'AeroScience.Engine.exe','createdump.exe'){$file=Join-Path $OutputDirectory $name;if(Test-Path -LiteralPath $file){Remove-Item -LiteralPath $file}}
    Get-ChildItem -LiteralPath $OutputDirectory -File -Recurse -Filter *.pdb|Remove-Item
    python scripts/build/verify_desktop_branding.py --folder $OutputDirectory
    if($LASTEXITCODE -ne 0){throw 'Actual Windows branding verification failed.'}
    $proof=& dotnet run --project tests/AeroScience.TestHost -c Release --no-restore --artifacts-path $ArtifactsPath @properties -- --profile-probe-beta081 (Join-Path $OutputDirectory 'AeroScience.Engine.dll') $ExpectedSourceCommit
    if($LASTEXITCODE -ne 0){throw 'Actual compiled beta081 metadata/adapter/native/locale verification failed.'}
    $lines=@($proof|Where-Object {$_.StartsWith('{') -and $_.Contains('configuration_directory')})
    if($lines.Count -ne 1){throw 'Expected exactly one actual beta081 compiled identity proof.'}
    [IO.File]::WriteAllText((Join-Path $OutputDirectory 'compiled-profile.json'),$lines[0],[Text.UTF8Encoding]::new($false))
    Copy-Item -LiteralPath (Join-Path $native 'build.json') -Destination (Join-Path $OutputDirectory 'LidarRuntime/build.json')
    Copy-Item -LiteralPath (Join-Path $repo 'native/lidar/source-policy.json') -Destination (Join-Path $OutputDirectory 'LidarRuntime/source-policy.json')
    Copy-Item -LiteralPath (Join-Path $repo 'native/lidar/laszip/AUTHORS.txt') -Destination (Join-Path $OutputDirectory 'LidarRuntime/AUTHORS.txt')
    $decode=& python scripts/release/private_validation_080.py decoder-probe --folder (Join-Path $OutputDirectory 'LidarRuntime/AeroScience.LidarReader.exe')
    if($LASTEXITCODE -ne 0){throw 'Actual genuine Windows LAZ decode failed.'}
    [IO.File]::WriteAllText((Join-Path $OutputDirectory 'lidar-check.json'),($decode -join "`n"),[Text.UTF8Encoding]::new($false))
    $hostFiles=@(Get-ChildItem (Join-Path $ArtifactsPath 'bin/AeroScience.TestHost') -Recurse -File -Filter AeroScience.TestHost.dll)
    if($hostFiles.Count -ne 1){throw 'Expected one isolated startup test harness.'}
    $harness=Join-Path $ArtifactsPath 'startup-harness';Copy-Item -LiteralPath $hostFiles[0].Directory.FullName -Destination $harness -Recurse
    Get-ChildItem -LiteralPath $OutputDirectory|ForEach-Object {Copy-Item -LiteralPath $_.FullName -Destination $harness -Recurse -Force}
    # Refuses an existing Beta081 profile or companion; creates/removes only its own
    # fresh fixture. Use a clean Windows build account if this beta is already in use.
    dotnet (Join-Path $harness 'AeroScience.TestHost.dll') --beta081-startup (Join-Path $OutputDirectory 'startup-no-simconnect.json')
    if($LASTEXITCODE -ne 0){throw 'Published beta081 startup failed. Existing user profiles were not opened; use a clean Windows build account.'}
    Remove-Item -LiteralPath $harness -Recurse -Force
    $dependencies=@{}
    foreach($relative in @('AeroScience.exe','LidarRuntime/AeroScience.LidarReader.exe')) {
        $file=Join-Path $OutputDirectory $relative;$signature=Get-AuthenticodeSignature -LiteralPath $file;$names=@()
        if($relative -ne 'AeroScience.exe') {
            $imports=& dumpbin.exe /DEPENDENTS $file;if($LASTEXITCODE -ne 0){throw 'Native dependency inspection failed.'}
            $names=@($imports|ForEach-Object {if($_ -match '^\s+([A-Za-z0-9_.-]+\.dll)\s*$'){$Matches[1].ToLowerInvariant()}}|Sort-Object -Unique)
        }
        $dependencies[$relative]=@{sha256=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant();imports=$names;signature_status=[string]$signature.Status}
    }
    @{schema='aeroscience-beta081-native-1';signing_policy=$(if($AllowUnsignedBeta){'allow-unsigned-beta'}else{'require-signed'});files=$dependencies}|ConvertTo-Json -Depth 10|Set-Content (Join-Path $OutputDirectory 'native-dependencies.json') -Encoding utf8
    @{profile='beta081';version='0.8.1-beta.1';channel='beta';source_commit=$ExpectedSourceCommit;source_dirty=$false;target='win-x64';stable_release_approved=$false}|ConvertTo-Json|Set-Content (Join-Path $OutputDirectory 'build-info.json') -Encoding utf8
    python -c 'import sys;from pathlib import Path;sys.path.insert(0,"scripts/release");import beta_release_081 as b;b.native_integrity(Path(sys.argv[1]),require_sdk=False)' $OutputDirectory
    if($LASTEXITCODE -ne 0){throw 'Beta081 native/identity/startup proof failed. Structural output is not a complete SDK installer.'}
    git diff --exit-code -- '**/packages.lock.json'
    if($LASTEXITCODE -ne 0){throw 'Beta081 publication changed committed dependency locks.'}
    Write-Host 'Actual Windows beta081 identity, both adapters, embedded locales, retained LAZ and SimConnect-free X-Plane fixture startup verified. SDK/installer/installed acceptance still Not Tested.'
} finally {Pop-Location}
