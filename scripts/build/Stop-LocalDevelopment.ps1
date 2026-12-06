#Requires -Version 7.0
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../artifacts/local-development").Path
$control = [IO.File]::Open((Join-Path $root 'session.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
try {
    $session = Get-Content -LiteralPath (Join-Path $root 'session.json') -Raw | ConvertFrom-Json
    $process = Get-Process -Id $session.pid -ErrorAction SilentlyContinue
    if (!$process) { Write-Host 'The development session has already exited.'; return }
    if ($session.instance -notmatch '^[a-f0-9]{32}$' -or
        $process.Path -ne (Join-Path $root "$($session.instance)\app\AeroScience.exe") -or
        $process.StartTime.ToUniversalTime().Ticks -ne $session.started) { throw 'The recorded process does not match the development session for this checkout.' }
    $closeEvent = [Threading.EventWaitHandle]::OpenExisting("Local\AeroScience.Development.Close.$($session.instance)")
    try { [void]$closeEvent.Set() }
    finally { $closeEvent.Dispose() }
    if (!$process.WaitForExit(30000)) {
        throw 'Graceful close is pending or was declined. Check the companion window for an active operation or confirmation.'
    }
    Write-Host 'Development companion and its in-process engine exited.'
} finally { $control.Dispose() }
