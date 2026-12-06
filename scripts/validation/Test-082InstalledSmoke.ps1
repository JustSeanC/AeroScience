#Requires -Version 7.0
[CmdletBinding()]
param([Parameter(Mandatory)][string]$CandidateDirectory)

$ErrorActionPreference = 'Stop'
if (!$IsWindows) { throw 'Installed smoke testing requires Windows.' }
$repo = (Resolve-Path "$PSScriptRoot/../..").Path
$candidate = (Resolve-Path -LiteralPath $CandidateDirectory).Path
$proof = Get-Content -LiteralPath "$candidate/engineering.json" -Raw | ConvertFrom-Json
$source = (git -C $repo rev-parse HEAD).Trim()
if ($LASTEXITCODE -or $proof.source_commit -ne $source -or $proof.version -ne '0.8.2-beta.1' -or
    $proof.installer -ne 'AeroScience-Engineering-Setup-v0.8.2-beta.1.exe') { throw 'The installer receipt must match this exact Beta 082 source checkout.' }
$setup = Join-Path $candidate $proof.installer
$manifestFile = Join-Path $candidate 'payload/BETA-PAYLOAD.json'
if ((Get-FileHash -LiteralPath $setup).Hash -ne $proof.sha256 -or
    (Get-FileHash -LiteralPath $manifestFile).Hash -ne $proof.payload_sha256) { throw 'Installer or payload manifest checksum mismatch.' }
$manifest = Get-Content -LiteralPath $manifestFile -Raw | ConvertFrom-Json -AsHashtable
if ($manifest.source_commit -ne $source -or $manifest.version -ne $proof.version) { throw 'Payload manifest source or version differs.' }
$local = [Environment]::GetFolderPath('LocalApplicationData')
$profile = Join-Path $local 'AeroScience-Beta-v0.8.1'
$key = 'HKCU:/Software/AeroScience/Beta/v0.8.1'
$uninstallKey = 'HKCU:/Software/Microsoft/Windows/CurrentVersion/Uninstall/{A081B101-37B0-4F61-9B2E-E89E876D516B}_is1'
if ((Test-Path -LiteralPath $profile) -or (Test-Path -LiteralPath $key) -or (Test-Path -LiteralPath $uninstallKey)) {
    throw 'The persistent beta identity is already in use. Use a disposable Windows account.'
}
if (Get-Process AeroScience,FlightSimulator,FlightSimulator2024,fspackagetool -ErrorAction SilentlyContinue) { throw 'Close AeroScience and MSFS first.' }
$vc = Get-ItemProperty 'HKLM:/SOFTWARE/Microsoft/VisualStudio/14.0/VC/Runtimes/x64'
if (!$vc.Installed -or [version]$vc.Version.TrimStart('v') -lt [version]$proof.vc_version) {
    throw 'The current VC runtime is too old for this non-privileged smoke test.'
}

$run = [guid]::NewGuid().ToString('N').Substring(0, 12)
$artifacts = Join-Path $repo "artifacts/installed-smoke/$run"
[IO.Directory]::CreateDirectory($artifacts) | Out-Null
$lock = [IO.File]::Open((Join-Path $repo 'artifacts/installed-smoke/beta082.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
$install = Join-Path $artifacts 'app'
$sentinel = Join-Path $profile 'P09-disposable-uninstall-test.txt'
$token = [guid]::NewGuid().ToString('N')
$results = [ordered]@{ source_commit=$source; installer_sha256=$proof.sha256; fresh_install='Pending'
    payload='Pending'; uninstall='Pending'; profile_preserved='Pending' }
$createdSentinel = $false
$silent = @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART')
try {
    if ((Test-Path -LiteralPath $profile) -or (Test-Path -LiteralPath $key)) { throw 'The tester identity was claimed by another process.' }
    $arguments = $silent + @(('/DIR="{0}"' -f $install), ('/LOG="{0}/install.log"' -f $artifacts))
    $process = Start-Process $setup -ArgumentList $arguments -Wait -PassThru -WindowStyle Hidden
    if ($process.ExitCode) { throw "Installer fixture failed with exit code $($process.ExitCode)." }
    if ((Get-ItemProperty -LiteralPath $key).InstallDirectory -ne $install -or
        !(Test-Path "$install/BETA081-INSTALL.ini") -or (Test-Path -LiteralPath $profile)) {
        throw 'Fresh install marker, ownership or profile was unexpected.'
    }
    $results.fresh_install = 'Passed'
    foreach ($item in $manifest.files.GetEnumerator()) {
        $file = [IO.Path]::GetFullPath((Join-Path $install $item.Key))
        if (!$file.StartsWith("$install\", [StringComparison]::OrdinalIgnoreCase) -or
            (Get-FileHash -LiteralPath $file).Hash -ne $item.Value) { throw "Installed payload differs: $($item.Key)." }
    }
    $results.payload = 'Passed'
    [IO.Directory]::CreateDirectory($profile) | Out-Null
    Set-Content -LiteralPath $sentinel -Value $token -NoNewline
    $createdSentinel = $true
} finally {
    try {
        $uninstaller = @(Get-ChildItem -LiteralPath $install -Filter unins*.exe -File -ErrorAction SilentlyContinue)
        if ($uninstaller.Count -eq 1) {
            $process = Start-Process $uninstaller[0].FullName -ArgumentList ($silent + ('/LOG="{0}/uninstall.log"' -f $artifacts)) -Wait -PassThru -WindowStyle Hidden
            if ($process.ExitCode -ne 0 -or (Test-Path "$install/application/AeroScience.exe") -or (Test-Path $uninstallKey)) {
                throw 'Disposable uninstall failed. Review the retained install diagnostics.'
            }
            $results.uninstall = 'Passed'
        } elseif ($results.fresh_install -eq 'Passed') { throw 'The disposable installation lacks one identifiable uninstaller.' }
        if ($createdSentinel) {
            if (!(Test-Path -LiteralPath $sentinel) -or (Get-Content -LiteralPath $sentinel -Raw) -ne $token) {
                throw 'The research profile sentinel did not survive uninstall.'
            }
            $results.profile_preserved = 'Passed'
            Remove-Item -LiteralPath $sentinel
            if (!(Get-ChildItem -LiteralPath $profile -Force)) { Remove-Item -LiteralPath $profile }
        }
        if (Test-Path -LiteralPath $key) {
            $registry = Get-Item -LiteralPath $key
            if (!$registry.ValueCount -and !$registry.SubKeyCount) { Remove-Item -LiteralPath $key }
        }
    } finally {
        $results | ConvertTo-Json | Tee-Object -FilePath "$artifacts/receipt.json"
        $lock.Dispose()
    }
}
