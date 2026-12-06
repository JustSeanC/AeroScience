[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Prepare', 'Verify', 'Recover')][string]$Action,
    [Parameter(Mandatory)][string]$Install,
    [Parameter(Mandatory)][string]$Profile,
    [Parameter(Mandatory)][string]$IncomingManifest,
    [Parameter(Mandatory)][string]$IncomingMarker,
    [string]$PreviousVersion,
    [Parameter(Mandatory)][string]$Result
)

$ErrorActionPreference = 'Stop'
# The installer can be started from a newer PowerShell with a different
# module search path. This Windows PowerShell process uses its own modules.
$env:PSModulePath = Join-Path $PSHOME 'Modules'

function SafePath([string]$Path) {
    if ($Path -notmatch '^[A-Za-z]:[\\/]') { throw 'A local drive path is required.' }
    $full = [IO.Path]::GetFullPath($Path)
    $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($full))
    if (!$drive.IsReady -or $drive.DriveType -notin 'Fixed','Removable') { throw 'Reconnect the configured local storage drive.' }
    for ($item = $full; $item; $item = [IO.Path]::GetDirectoryName($item)) {
        $entry = Get-Item -LiteralPath $item -Force -ErrorAction SilentlyContinue
        if ($entry -and ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Installation and storage paths must not traverse links or junctions.'
        }
    }
    return $full
}

function Member([string]$Root, [string]$Name) {
    if ($Name -notmatch '^(application/[^\\:*?"<>|]+|[A-Z][A-Z0-9.-]+\.(md|txt|html|ini|json))$' -or
        $Name -match '(^|/)(\.{1,2}|[^/]*[ .])(/|$)|//|[\x00-\x1f]') { throw 'An installer inventory contains an unsafe path.' }
    SafePath (Join-Path $Root $Name)
}

function Digest([string]$Path) {
    $stream = [IO.File]::OpenRead($Path)
    $algorithm = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-', '') }
    finally { $algorithm.Dispose(); $stream.Dispose() }
}

function JsonFile([string]$Path) {
    $path = SafePath $Path
    if ((Get-Item -LiteralPath $path).Length -gt 2MB) { throw 'An installer or profile record exceeds its supported size.' }
    Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
}

function Inventory($Object) {
    $entries = @($Object.PSObject.Properties)
    if (!$entries.Count -or $entries.Count -gt 10000) { throw 'The payload inventory size is unsupported.' }
    $files = @{}
    foreach ($entry in $entries) {
        [void](Member $Install $entry.Name)
        if ($files.ContainsKey($entry.Name) -or $entry.Value -notmatch '^[a-fA-F0-9]{64}$') {
            throw 'The payload inventory has a repeated file or invalid hash.'
        }
        $files.Add($entry.Name, [string]$entry.Value)
    }
    return $files
}

function MatchesFile([string]$File, [string]$Hash) {
    (Test-Path -LiteralPath $File -PathType Leaf) -and (Digest $File) -eq $Hash
}

function CheckSchema([string]$Path, [int]$Supported) {
    $file = SafePath $Path
    if (!(Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "A configured database is missing. Reconnect its drive or recover the archive in the current beta."
    }
    $wal = Get-Item -LiteralPath (SafePath "$file-wal") -ErrorAction SilentlyContinue
    if ($wal -and $wal.Length) {
        throw 'A database has uncheckpointed data. Close AeroScience cleanly on that drive, then retry the installer.'
    }
    $header = New-Object byte[] 100
    $stream = [IO.File]::Open($file, 'Open', 'Read', 'Read')
    try { $length = $stream.Read($header, 0, $header.Length) } finally { $stream.Dispose() }
    $schema = ([int64]$header[60] * 16777216) + ([int]$header[61] * 65536) + ([int]$header[62] * 256) + $header[63]
    if ($length -ne 100 -or [Text.Encoding]::ASCII.GetString($header, 0, 16) -ne "SQLite format 3`0" -or
        ($schema -ne $Supported)) {
        throw 'The configured archive schema is incompatible. Open it with a compatible beta before updating.'
    }
}

function CheckStorage {
    $settingsFile = SafePath (Join-Path $Profile 'settings.json')
    if (!(Test-Path -LiteralPath $settingsFile)) {
        if (Test-Path -LiteralPath $Profile) { throw 'The existing beta profile is missing settings. Restore its settings before updating.' }
        return
    }
    if (Test-Path -LiteralPath (Join-Path $Profile 'storage-migration.json')) {
        throw 'Finish the pending storage operation in AeroScience before updating.'
    }
    $settings = JsonFile $settingsFile
    if ($null -eq $settings -or $settings.Initialized -isnot [bool]) { throw 'The beta settings record is invalid.' }
    foreach ($name in 'MissionDirectory','ScienceLibraryDirectory','CommunityDirectory') {
        if (!$settings.$name) {
            if (!$settings.Initialized -or $name -eq 'CommunityDirectory') { continue }
            throw 'The beta storage settings are incomplete.'
        }
        $store = if ($name -eq 'CommunityDirectory') { [IO.Path]::GetFullPath($settings.$name) } else { SafePath $settings.$name }
        $installRoot = $Install.TrimEnd('\') + '\'
        $storeRoot = $store.TrimEnd('\') + '\'
        if ($storeRoot.StartsWith($installRoot, 'OrdinalIgnoreCase') -or $installRoot.StartsWith($storeRoot, 'OrdinalIgnoreCase')) {
            throw 'The selected application folder overlaps configured storage.'
        }
    }
    if (!$settings.Initialized) { return }
    CheckSchema (Join-Path $settings.MissionDirectory 'missions.db') 14
    $library = JsonFile (Join-Path $settings.ScienceLibraryDirectory 'library.json')
    $id = [guid]::Empty
    if ($library.formatVersion -ne 1 -or ![guid]::TryParse($library.libraryId, [ref]$id) -or $id -eq [guid]::Empty) {
        throw 'The existing Scientific Library ownership record is invalid.'
    }
    $science = Join-Path $settings.ScienceLibraryDirectory 'Observations/science.sqlite'
    if ((Test-Path -LiteralPath $science) -or
        (Test-Path -LiteralPath (Join-Path $settings.ScienceLibraryDirectory '.science-storage.json'))) {
        CheckSchema $science 4
    }
}

function PreviousFiles {
    if (!$PreviousVersion) { return @{} }
    $marker = Member $Install 'BETA081-INSTALL.ini'
    if ($PreviousVersion -eq '0.8.1-beta.1') {
        $name = 'application/BETA081-PAYLOAD.json'
        $receipt = Member $Install $name
        $hash = '4c1616480877b9ec22629fa161ede2bb1c5b819d94c8ff091a67172232ff8068'
        if (!(MatchesFile $receipt $hash)) { throw 'The installed Beta 081 payload receipt differs from the supported installer.' }
        $document = JsonFile $receipt
        $old = @{}
        foreach ($item in $document.files.PSObject.Properties) { $old.Add(('application/' + $item.Name), $item.Value) }
        $old.Add($name, $hash)
        $old.Add('INSTALL-NOTES.txt', '2912fbbb25ab3e42973445baa1da96954ea529e6c338c2726e0b71e6ad0ae5a0')
        $old.Add('KNOWN-ISSUES.md', 'cda021c6a5257ff6782544f6f1abc055f9946c289dac3ca5b3871c4d39fc68c3')
        $old.Add('RELEASE-NOTES.md', 'aae7b92afce19113dd754e2513d16d51a1840a2781b16040cbabdd7b44af6f01')
        $old.Add('START-HERE.html', '03ca29737054fc30f7a7d8cd1388d08f3b1e814459f994f2cc8d747f3fe795dc')
        $old.Add('TEST-CARDS.md', '6444c41f5e58ea2e59556d5263a8aa4a8ad3f280931f61e89067f3c057de1124')
    } else {
        $name = 'BETA-PAYLOAD.json'
        $receipt = Member $Install $name
        $document = JsonFile $receipt
        $hash = Digest $receipt
        $markerText = Get-Content -LiteralPath $marker -Raw
        if ($document.version -ne $PreviousVersion -or $markerText -notmatch "(?im)^PayloadSha256=$hash\s*$") {
            throw 'The installed beta payload receipt does not match its ownership marker.'
        }
        $old = Inventory $document.files
        $old.Add($name, $hash)
    }
    $old.Add('BETA081-INSTALL.ini', (Digest $marker))
    return $old
}

function RecoverPending {
    if (!(Test-Path -LiteralPath $pending)) { return }
    $journal = JsonFile (Join-Path $pending 'journal.json')
    if ($journal.incomingVersion -ne (JsonFile $IncomingManifest).version) {
        throw 'An upgrade for a different release is pending. Run that release installer to recover it.'
    }
    $old = Inventory $journal.previous
    $next = Inventory $journal.incoming
    foreach ($name in $old.Keys) {
        if (!(MatchesFile (Member "$pending/files" $name) $old[$name])) { throw 'The rollback backup failed verification.' }
    }
    foreach ($name in $next.Keys) {
        $file = Member $Install $name
        if (!$old.ContainsKey($name) -and (MatchesFile $file $next[$name])) { Remove-Item -LiteralPath $file }
    }
    foreach ($name in $old.Keys) {
        $file = Member $Install $name
        if (MatchesFile $file $old[$name]) { continue }
        if (Test-Path -LiteralPath $file) {
            $saved = Member "$pending/displaced" $name
            if (Test-Path -LiteralPath $saved) { throw 'A previous recovery already preserved a conflicting file. Keep the recovery folder for inspection.' }
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($saved))
            [IO.File]::Move($file, $saved)
        }
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file))
        [IO.File]::Copy((Member "$pending/files" $name), $file, $false)
        if (!(MatchesFile $file $old[$name])) { throw 'The restored file failed verification.' }
    }
    [IO.Directory]::Move($pending, (Join-Path $recovery ('recovered-' + [guid]::NewGuid().ToString('N'))))
}

try {
    $Install = SafePath $Install
    $Profile = SafePath $Profile
    $recovery = SafePath (Join-Path $Install '.beta-upgrade')
    $pending = SafePath (Join-Path $recovery 'pending')
    if ($Action -eq 'Recover') { RecoverPending; exit 0 }
    $incoming = JsonFile $IncomingManifest
    $next = Inventory $incoming.files
    $next.Add('BETA-PAYLOAD.json', (Digest $IncomingManifest))
    $next.Add('BETA081-INSTALL.ini', (Digest $IncomingMarker))
    if ($Action -eq 'Verify') {
        foreach ($name in $next.Keys) {
            if (!(MatchesFile (Member $Install $name) $next[$name])) { throw 'Installed payload verification failed. Rerun setup to restore and retry.' }
        }
        if (Test-Path -LiteralPath $pending) {
            $old = Inventory (JsonFile (Join-Path $pending 'journal.json')).previous
            foreach ($name in $old.Keys) {
                if ($next.ContainsKey($name)) { continue }
                $file = Member $Install $name
                if (MatchesFile $file $old[$name]) { Remove-Item -LiteralPath $file }
            }
            [IO.Directory]::Move($pending, (Join-Path $recovery ('previous-' + [guid]::NewGuid().ToString('N'))))
        }
        exit 0
    }
    if (Test-Path -LiteralPath $pending) { throw 'A previous upgrade is pending. Let setup recover the application first.' }
    CheckStorage
    $old = PreviousFiles
    [int64]$bytes = 0
    foreach ($name in $old.Keys) {
        $file = Member $Install $name
        if (!(MatchesFile $file $old[$name])) { throw "A previously owned application file changed or is missing: $name. Repair the current beta first." }
        $bytes += (Get-Item -LiteralPath $file).Length
    }
    foreach ($name in $next.Keys) {
        if (!$old.ContainsKey($name) -and (Test-Path -LiteralPath (Member $Install $name))) {
            throw "An unowned file conflicts with the incoming package: $name."
        }
    }
    if ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($Install)).AvailableFreeSpace -lt ($bytes + 512MB)) {
        throw 'Free additional space on the application drive for the installation and rollback backup.'
    }
    if ($old.Count) {
        $staged = SafePath (Join-Path $recovery ('backup-' + [guid]::NewGuid().ToString('N')))
        foreach ($name in $old.Keys) {
            $file = Member "$staged/files" $name
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file))
            [IO.File]::Copy((Member $Install $name), $file, $false)
            if (!(MatchesFile $file $old[$name])) { throw 'Could not verify the application rollback backup.' }
        }
        @{ previous=$old; incoming=$next; incomingVersion=$incoming.version } |
            ConvertTo-Json -Depth 5 | Set-Content -LiteralPath "$staged/journal.json" -Encoding UTF8
        [IO.Directory]::Move($staged, $pending)
    }
    exit 0
} catch {
    Set-Content -LiteralPath $Result -Encoding UTF8 -Value $_.Exception.Message
    exit 1
}
