#Requires -Version 7.0
[CmdletBinding()]
param([string]$InnoCompiler)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
if (!$IsWindows) { throw 'The actual Inno compiler requires Windows.' }
. "$PSScriptRoot/../release/InnoSetup.ps1"
$compiler = Resolve-InnoSetupCompiler -InnoCompiler $InnoCompiler
$root = Join-Path (Resolve-Path "$PSScriptRoot/../..").Path ('artifacts/beta082-structural/' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory("$root/payload/application") | Out-Null
Set-Content "$root/payload/application/LICENSE" 'Structural compiler fixture.'
Set-Content "$root/payload/INSTALL-NOTES.txt" 'STRUCTURAL FIXTURE. DO NOT INSTALL.'
Set-Content "$root/VC_redist.x64.exe" 'Synthetic input. No executable bytes.'
Set-Content "$root/payload/BETA-PAYLOAD.json" '{}'
Set-Content "$root/marker.ini" 'STRUCTURAL FIXTURE. DO NOT INSTALL.'
& $compiler "/DPayloadDir=$root/payload" "/DVcRuntime=$root/VC_redist.x64.exe" "/DOutputDirectory=$root/output" "/DInstallMarker=$root/marker.ini" "$PSScriptRoot/../installer/AeroScienceBeta082.iss"
if ($LASTEXITCODE) { throw 'Beta 082 structural installer compilation failed.' }
Write-Host "Structural compilation passed. Fixture output $root"
