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
$legacyMarker = Join-Path $root 'historical-fixture.ini'
$incoming = "$candidate/payload/BETA-PAYLOAD.json"
$helper = "$repo/scripts/installer/BetaUpgrade.ps1"
$legacyId = 'A081B101-37B0-4F61-9B2E-E89E876D516B'
$outcomes = [ordered]@{}
[IO.Directory]::CreateDirectory($root) | Out-Null
@('[AeroScienceBeta081]', "Product=$guid", 'Version=0.8.2-beta.1',
    "PayloadSha256=$($proof.payload_sha256)", "SourceCommit=$($proof.source_commit)") | Set-Content $marker -Encoding ascii
(Get-Content "$repo/scripts/installer/BETA081-INSTALL.ini" -Raw).Replace($legacyId, $guid) |
    Set-Content $legacyMarker -Encoding ascii

function Compile([string]$Version, [string]$Payload) {
    $recipe = (Get-Content "$repo/scripts/installer/AeroScienceBeta$Version.iss" -Raw).
        Replace($legacyId, $guid).
        Replace('Software\AeroScience\Beta\v0.8.1', $registry).
        Replace('{localappdata}\Programs\AeroScience-Beta-v0.8.1', $install).
        Replace('{localappdata}\AeroScience-Beta-v0.8.1', $profile).
        Replace('AeroScience 0.8.1 Beta 1', "AeroScience P09 $fixture old").
        Replace('AeroScience Beta', "AeroScience P09 $fixture").
        Replace('..\..\src\AeroScience.Engine\wwwroot\branding\aeroscience.ico', "$repo/src/AeroScience.Engine/wwwroot/branding/aeroscience.ico").
        Replace('{#SourcePath}\BETA081-INSTALL.ini', $legacyMarker).
        Replace('{#SourcePath}\BetaUpgrade.ps1', $helper)
    if ($recipe.Contains($legacyId) -or $recipe.Contains('Software\AeroScience\Beta\v0.8.1')) { throw 'Fixture namespace isolation failed.' }
    $file = Join-Path $root "$Version.iss"
    Set-Content -LiteralPath $file -Value $recipe -Encoding utf8
    & $inno "/DPayloadDir=$Payload" "/DVcRuntime=$redistributable" "/DOutputDirectory=$root" "/DInstallMarker=$marker" $file *> "$root/compile-$Version.log"
    if ($LASTEXITCODE) { throw "Fixture installer compilation failed. See $root/compile-$Version.log." }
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

try {
    Compile '081' "$old/payload"
    Compile '082' "$candidate/payload"
    $legacy = Join-Path $root 'AeroScience-Setup-v0.8.1-beta.1.exe'
    $update = Join-Path $root $proof.installer
    RunInstaller $legacy 'legacy-fixture-install' $true
    if ((Get-ItemProperty -LiteralPath $key).InstallDirectory -ne $install) { throw 'The historical fixture installed outside its controlled path.' }
    $legacyOwner = Hash "$install/application/AeroScience.exe"
    New-Item -ItemType Directory -Path $profile,$missions,"$library/Observations" | Out-Null
    @'
import sqlite3, sys
for path, version in [(sys.argv[1], 14), (sys.argv[2], 4)]:
    with sqlite3.connect(path) as connection:
        connection.execute(f"PRAGMA user_version={version}")
        connection.execute("CREATE TABLE retained_fixture (name)")
        connection.executemany("INSERT INTO retained_fixture VALUES (?)", [(n,) for n in ("Flight", "Research", "Template", "Test card", "Original evidence")])
'@ | python - "$missions/missions.db" "$library/Observations/science.sqlite"
    if ($LASTEXITCODE) { throw 'Fixture SQLite initialization failed.' }
    @{ formatVersion=1; libraryId=[guid]::NewGuid() } | ConvertTo-Json | Set-Content "$library/library.json" -Encoding utf8NoBOM
    @{ MissionDirectory=$missions; ScienceLibraryDirectory=$library; Initialized=$true; SetupCompleted=$true
       Simulator=@{ Version=1; Id='xplane12'; XPlanePort=8090 }; Presentation=@{ Theme='Dark'; Locale='fr-FR' } } |
        ConvertTo-Json -Depth 5 | Set-Content "$profile/settings.json" -Encoding utf8NoBOM
    Set-Content "$profile/organization-fixture.json" '{"endpoint":"https://fixture.invalid","token":"synthetic"}' -Encoding utf8NoBOM
    Set-Content "$library/retained-source.dat" 'Original fixture bytes'
    Set-Content "$install/application/unowned.note" 'Preserve this unowned file'
    $facts = @{}
    foreach ($f in @("$missions/missions.db","$library/Observations/science.sqlite","$library/library.json",
        "$profile/settings.json","$profile/organization-fixture.json","$library/retained-source.dat")) { $facts[$f] = Hash $f }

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
} finally {
    try {
        $uninstaller = "$install/unins000.exe"
        if (Test-Path -LiteralPath $uninstaller) {
            $process = Start-Process -FilePath $uninstaller -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART',
                ('/LOG="{0}/uninstall.log"' -f $root)) -Wait -PassThru -WindowStyle Hidden
            if ($process.ExitCode -or (Test-Path "$install/application/AeroScience.exe")) { throw 'Fixture uninstall failed.' }
            if ($facts) {
                CheckStores $facts
                $outcomes['uninstall-preserves-research'] = 'Passed'
            }
        }
    } finally {
        @{ source_commit=$proof.source_commit; installer_sha256=$proof.sha256; verified_historical_installer_sha256=$oldHash
           historical_installer_executed=$false; scoped_fixture_installers_executed=$true; cases=$outcomes } |
            ConvertTo-Json -Depth 5 | Tee-Object -FilePath "$root/receipt.json"
    }
}
