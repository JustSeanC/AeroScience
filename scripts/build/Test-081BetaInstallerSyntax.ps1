#Requires -Version 7.0
# Compile-only structural fixture. NEVER launch, distribute or count as installed acceptance.
$ErrorActionPreference='Stop';$PSNativeCommandUseErrorActionPreference=$false
if(-not $IsWindows){throw 'The actual Inno compiler requires Windows.'}
$repo=(Resolve-Path "$PSScriptRoot/../..").Path
foreach($relative in @('scripts/release/Build-081BetaCandidate.ps1','scripts/build/Publish-081BetaCompanion.ps1','scripts/build/Initialize-081NativeTools.ps1','scripts/release/Open-081BetaAcceptance.ps1','scripts/release/Open-080BetaAcceptance.ps1')) {
    $tokens=$null;$errors=$null
    [void][Management.Automation.Language.Parser]::ParseFile((Join-Path $repo $relative),[ref]$tokens,[ref]$errors)
    if($errors){throw "PowerShell syntax failed in $relative`: $($errors|Out-String)"}
}
python -m unittest discover -s "$repo/tests" -p test_beta_checklist_window.py -v
if($LASTEXITCODE -ne 0){throw 'Checklist close/saved-note regression failed; no installer acceptance was granted.'}
. "$PSScriptRoot/../release/InnoSetup.ps1"
$compiler=Resolve-InnoSetupCompiler
$version=Get-InnoSetupCompilerVersion -CompilerPath $compiler
$fixture=Join-Path $env:RUNNER_TEMP ('beta081-inno-STRUCTURAL-'+[Guid]::NewGuid().ToString('N'))
New-Item (Join-Path $fixture 'application') -ItemType Directory|Out-Null
Set-Content (Join-Path $fixture 'application/LICENSE') 'SYNTHETIC COMPILER INPUT ONLY. NOT A DISTRIBUTION.'
Set-Content (Join-Path $fixture 'INSTALL-NOTES.txt') 'STRUCTURAL SYNTAX TEST. NO GENUINE APPLICATION, SDK OR RUNTIME.'
Set-Content (Join-Path $fixture 'VC_redist.x64.exe') 'NOT AN EXECUTABLE. NEVER INSTALL THIS FIXTURE.'
& $compiler "/DPayloadDir=$fixture" "/DVcRuntime=$fixture/VC_redist.x64.exe" "/DOutputDirectory=$fixture/output" "$PSScriptRoot/../installer/AeroScienceBeta081.iss"
if($LASTEXITCODE -ne 0){throw 'Beta installer Pascal/recipe syntax failed.'}
Write-Host "Beta recipe compiled with Inno $version. Structural syntax only; no installation, SDK or signing acceptance."
