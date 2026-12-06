#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$HistoricalCandidate,
    [Parameter(Mandatory)][string]$CandidateDirectory,
    [Parameter(Mandatory)][string]$VcRuntime
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
if (!$IsWindows) { throw 'The installed fixture requires Windows.' }
$repo = (Resolve-Path "$PSScriptRoot/../..").Path
$old = (Resolve-Path -LiteralPath $HistoricalCandidate).Path
$candidate = (Resolve-Path -LiteralPath $CandidateDirectory).Path
$redistributable = (Resolve-Path -LiteralPath $VcRuntime).Path
$proof = Get-Content "$candidate/engineering.json" -Raw | ConvertFrom-Json
if ($proof.source_commit -ne (git -C $repo rev-parse HEAD)) { throw 'The candidate must match the checked-out source.' }
function Hash([string]$Path) { (Get-FileHash -LiteralPath $Path).Hash.ToLowerInvariant() }
$oldHash = '6a6068670b0f02d1e1461eca2a83905822bfd31454823ca6fc2688e8cb34664a'
if ((Hash "$old/AeroScience-Setup-v0.8.1-beta.1.exe") -ne $oldHash -or
    (Hash "$candidate/$($proof.installer)") -ne $proof.sha256 -or
    (Hash "$candidate/payload/BETA-PAYLOAD.json") -ne $proof.payload_sha256 -or
    (Hash $redistributable) -ne $proof.vc_sha256) { throw 'An exact release input failed verification.' }
$vc = Get-ItemProperty 'HKLM:/SOFTWARE/Microsoft/VisualStudio/14.0/VC/Runtimes/x64'
if (!$vc.Installed -or [version]$vc.Version.TrimStart('v') -lt [version]$proof.vc_version) { throw 'A current VC runtime is required for the fixture.' }
. "$repo/scripts/release/InnoSetup.ps1"
$inno = Resolve-InnoSetupCompiler
$fixture = [guid]::NewGuid().ToString('N').Substring(0, 10)
$root = Join-Path $repo "artifacts/p09-upgrade/$fixture"
$guid = [guid]::NewGuid().ToString().ToUpperInvariant()
$registry = "Software\AeroScience\P09Fixture\$fixture"
$key = "HKCU:\$registry"
$install = Join-Path $root 'app'
$profile = Join-Path $root 'profile'
$missions = Join-Path $root 'custom-missions'
$library = Join-Path $root 'custom-library'
$marker = Join-Path $root 'incoming.ini'
$legacyMarker = Join-Path $root 'BETA081-INSTALL.ini'
$incoming = "$candidate/payload/BETA-PAYLOAD.json"
$helper = "$repo/scripts/installer/BetaUpgrade.ps1"
$legacyId = 'A081B101-37B0-4F61-9B2E-E89E876D516B'
$outcomes = [ordered]@{}
[IO.Directory]::CreateDirectory($root) | Out-Null
@('[AeroScienceBeta081]', "Product=$guid", 'Version=0.8.2-beta.1',
    "PayloadSha256=$($proof.payload_sha256)", "SourceCommit=$($proof.source_commit)") | Set-Content $marker -Encoding ascii
(Get-Content "$repo/scripts/installer/BETA081-INSTALL.ini" -Raw).Replace($legacyId, $guid) |
    Set-Content $legacyMarker -Encoding ascii

function Compile([string]$Version, [string]$Payload, [switch]$SyntheticNext) {
    $recipe = (Get-Content "$repo/scripts/installer/AeroScienceBeta$Version.iss" -Raw).
        Replace($legacyId, $guid).
        Replace('Software\AeroScience\Beta\v0.8.1', $registry).
        Replace('{localappdata}\Programs\AeroScience-Beta-v0.8.1', $install).
        Replace('{localappdata}\AeroScience-Beta-v0.8.1', $profile).
        Replace('AeroScience 0.8.1 Beta 1', "AeroScience P09 $fixture old").
        Replace('AeroScience Beta', "AeroScience P09 $fixture").
        Replace('Compression=lzma2', 'Compression=none').
        Replace('SolidCompression=yes', 'SolidCompression=no').
        Replace('MsgBox(', 'SuppressibleMsgBox(').
        Replace('..\..\src\AeroScience.Engine\wwwroot\branding\aeroscience.ico', "$repo/src/AeroScience.Engine/wwwroot/branding/aeroscience.ico").
        Replace('{#SourcePath}\BETA081-INSTALL.ini', $legacyMarker).
        Replace('{#SourcePath}\BetaUpgrade.ps1', $helper)
    # Convert historical notification calls in the disposable recipe only.
    $recipe = $recipe.Replace('SuppressibleSuppressibleMsgBox(', 'SuppressibleMsgBox(')
    if ($Version -eq '081') { $recipe = $recipe.Replace('mbError, MB_OK);', 'mbError, MB_OK, IDOK);') }
    if ($recipe.Contains($legacyId) -or $recipe.Contains('Software\AeroScience\Beta\v0.8.1')) { throw 'Fixture namespace isolation failed.' }
    $label = $Version
    $inputMarker = $marker
    if ($SyntheticNext) {
        $label = '083-synthetic'
        $inputMarker = Join-Path $root 'synthetic-next.ini'
        $recipe = $recipe.Replace('0.8.2-beta.1', '0.8.3-beta.1').Replace('0.8.2.1', '0.8.3.1')
    }
    $file = Join-Path $root "$label.iss"
    Set-Content -LiteralPath $file -Value $recipe -Encoding utf8
    & $inno "/DPayloadDir=$Payload" "/DVcRuntime=$redistributable" "/DOutputDirectory=$root" "/DInstallMarker=$inputMarker" $file *> "$root/compile-$label.log"
    if ($LASTEXITCODE) { throw "Fixture installer compilation failed. See $root/compile-$label.log." }
}

function RunInstaller([string]$Exe, [string]$Name, [bool]$ShouldPass) {
    $arguments = @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART',('/DIR="{0}"' -f $install),('/LOG="{0}/{1}.log"' -f $root,$Name))
    $process = Start-Process -FilePath $Exe -ArgumentList $arguments -Wait -PassThru -WindowStyle Hidden
    if (($process.ExitCode -eq 0) -ne $ShouldPass) { throw "$Name returned $($process.ExitCode). See $root/$Name.log." }
    $outcomes[$Name] = 'Passed'
}

function CheckStores($Facts) {
    foreach ($file in $Facts.Keys) {
        if ((Hash $file) -ne $Facts[$file]) { throw "A fixture archive or setting changed: $file." }
    }
}

function UninstallFixture([string]$Directory, [string]$Name) {
    $uninstaller = Join-Path $Directory 'unins000.exe'
    if (!(Test-Path -LiteralPath $uninstaller)) { return $false }
    $process = Start-Process -FilePath $uninstaller -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART',
        ('/LOG="{0}/{1}.log"' -f $root,$Name)) -Wait -PassThru -WindowStyle Hidden
    if ($process.ExitCode -or (Test-Path "$Directory/application/AeroScience.exe")) { throw 'Fixture uninstall failed.' }
    return $true
}

try {
    Compile '081' "$old/payload"
    Compile '082' "$candidate/payload"
    $legacy = Join-Path $root 'AeroScience-Setup-v0.8.1-beta.1.exe'
    $update = Join-Path $root $proof.installer
    $upgradeFolder = $install
    $install = Join-Path $root 'fresh-app'
    try {
        RunInstaller $update 'fresh-fixture-install' $true
        if ((Hash "$install/application/AeroScience.exe") -ne (Hash "$candidate/payload/application/AeroScience.exe") -or
            (Test-Path -LiteralPath $profile)) { throw 'Fresh install payload or profile state differs.' }
    } finally {
        try { [void](UninstallFixture $install 'fresh-uninstall') }
        finally { $install = $upgradeFolder }
    }
    RunInstaller $legacy 'legacy-fixture-install' $true
    if ((Get-ItemProperty -LiteralPath $key).InstallDirectory -ne $install) { throw 'The historical fixture installed outside its controlled path.' }
    $legacyOwner = Hash "$install/application/AeroScience.exe"
    $hosts = @(Get-ChildItem "$candidate/Intermediate/bin/AeroScience.TestHost" -Filter AeroScience.TestHost.dll -Recurse -File)
    if ($hosts.Count -ne 1) { throw 'The engineering build must include its compiled persistence fixture host.' }
    dotnet $hosts[0].FullName --p05-persistence-fixture "$root/archive-fixture"
    if ($LASTEXITCODE) { throw 'The source-qualified persistence fixture failed.' }
    $archives = Get-Content "$root/archive-fixture/fixture.json" -Raw | ConvertFrom-Json
    New-Item -ItemType Directory -Path $profile,$missions | Out-Null
    Copy-Item -LiteralPath (Join-Path $archives.missionDirectory 'missions.db') -Destination "$missions/missions.db"
    Move-Item -LiteralPath $archives.scienceDirectory -Destination $library
    @{ MissionDirectory=$missions; ScienceLibraryDirectory=$library; Initialized=$true; SetupCompleted=$true
       Simulator=@{ Version=1; Id='xplane12'; XPlanePort=8090 }; Presentation=@{ Theme='Dark'; Locale='fr-FR' } } |
        ConvertTo-Json -Depth 5 | Set-Content "$profile/settings.json" -Encoding utf8NoBOM
    Set-Content "$profile/organization-fixture.json" '{"endpoint":"https://fixture.invalid","token":"synthetic"}' -Encoding utf8NoBOM
    Set-Content "$library/retained-source.dat" 'Original fixture bytes'
    Set-Content "$install/application/unowned.note" 'Preserve this unowned file'
    $facts = @{}
    foreach ($f in @("$missions/missions.db","$library/Observations/science.sqlite","$library/library.json",
        "$profile/settings.json","$profile/organization-fixture.json","$library/retained-source.dat")) { $facts[$f] = Hash $f }

    $created = $false
    $desktop = [Threading.Mutex]::new($true, 'Local\AeroScience.Desktop', [ref]$created)
    try {
        if (!$created) { throw 'Close the running AeroScience application before testing process exclusion.' }
        RunInstaller $update 'active-app-refused' $false
    } finally {
        if ($created) { $desktop.ReleaseMutex() }
        $desktop.Dispose()
    }
    $simulatorPath = Join-Path $root 'FlightSimulator2024.exe'
    Copy-Item -LiteralPath "$env:WINDIR/System32/ping.exe" -Destination $simulatorPath
    $simulator = Start-Process -FilePath $simulatorPath -ArgumentList @('-t','127.0.0.1') -PassThru -WindowStyle Hidden
    try { RunInstaller $update 'simulator-process-refused' $false }
    finally {
        if (!$simulator.HasExited) { $simulator.Kill(); $simulator.WaitForExit() }
        $simulator.Dispose()
    }
    Move-Item -LiteralPath $library -Destination "$library.offline"
    try { RunInstaller $update 'missing-storage-refused' $false }
    finally { Move-Item -LiteralPath "$library.offline" -Destination $library }
    if ((Hash "$install/application/AeroScience.exe") -ne $legacyOwner) { throw 'A refused install modified the previous application.' }
    $database = "$missions/missions.db"
    $backup = "$root/mission-original.sqlite"
    Copy-Item -LiteralPath $database -Destination $backup
    python -c 'import sqlite3,sys; db=sqlite3.connect(sys.argv[1]); db.execute("PRAGMA user_version=999"); db.close()' $database
    try { RunInstaller $update 'future-schema-refused' $false }
    finally { Copy-Item -LiteralPath $backup -Destination $database -Force }
    CheckStores $facts
    RunInstaller $update 'in-place-update' $true
    CheckStores $facts
    if ((Get-ItemProperty -LiteralPath $key).InstallDirectory -ne $install -or
        (Hash "$install/application/AeroScience.exe") -ne (Hash "$candidate/payload/application/AeroScience.exe") -or
        (Test-Path "$install/application/BETA081-PAYLOAD.json") -or !(Test-Path "$install/application/unowned.note")) {
        throw 'The in-place update did not preserve ownership or remove a known obsolete file.'
    }
    RunInstaller $legacy 'downgrade-refused' $false
    RunInstaller $update 'same-version-repair' $true
    CheckStores $facts

    $synthetic = Join-Path $root 'synthetic-next'
    [IO.Directory]::CreateDirectory("$synthetic/application") | Out-Null
    $source = Join-Path $root 'SyntheticNext.cs'
    @'
using System.Reflection;
[assembly: AssemblyVersion("0.8.3.0")]
[assembly: AssemblyFileVersion("0.8.3.1")]
internal static class SyntheticNext { private static void Main() { } }
'@ | Set-Content -LiteralPath $source
    & "$env:WINDIR/Microsoft.NET/Framework64/v4.0.30319/csc.exe" /nologo /target:winexe "/out:$synthetic/application/AeroScience.exe" $source
    if ($LASTEXITCODE) { throw 'Could not compile the synthetic newer-beta EXE.' }
    Copy-Item -LiteralPath "$candidate/payload/application/LICENSE" -Destination "$synthetic/application/LICENSE"
    Set-Content "$synthetic/INSTALL-NOTES.txt" 'Synthetic newer beta fixture. Never distribute.'
    $nextFiles = @{}
    foreach ($file in 'application/AeroScience.exe','application/LICENSE','INSTALL-NOTES.txt') {
        $nextFiles[$file] = Hash "$synthetic/$file"
    }
    @{ version='0.8.3-beta.1'; files=$nextFiles } | ConvertTo-Json -Depth 5 |
        Set-Content "$synthetic/BETA-PAYLOAD.json" -Encoding utf8NoBOM
    @('[AeroScienceBeta081]', "Product=$guid", 'Version=0.8.3-beta.1', "PayloadSha256=$(Hash "$synthetic/BETA-PAYLOAD.json")") |
        Set-Content "$root/synthetic-next.ini" -Encoding ascii
    Compile '082' $synthetic -SyntheticNext
    RunInstaller "$root/AeroScience-Engineering-Setup-v0.8.3-beta.1.exe" 'synthetic-newer-upgrade' $true
    if ((Hash "$install/application/AeroScience.exe") -ne $nextFiles['application/AeroScience.exe']) { throw 'Synthetic upgrade switched install identity or failed to update executable bytes.' }
    RunInstaller $update 'p09-downgrade-refused' $false
    CheckStores $facts
} finally {
    try {
        if ((UninstallFixture $install 'uninstall') -and $facts) {
            CheckStores $facts
            if (!(Test-Path "$install/application/unowned.note")) { throw 'Uninstall removed an unowned fixture file.' }
            $outcomes['uninstall-preserves-research'] = 'Passed'
        }
    } finally {
        @{ source_commit=$proof.source_commit; installer_sha256=$proof.sha256; verified_historical_installer_sha256=$oldHash
           historical_installer_executed=$false; scoped_fixture_installers_executed=$true; cases=$outcomes } |
            ConvertTo-Json -Depth 5 | Tee-Object -FilePath "$root/receipt.json"
    }
}
