#Requires -Version 7.0
[CmdletBinding()]
param(
    [ValidateSet('Quick', 'Standard', 'Full')][string]$Level = 'Quick',
    [string]$DotNetFilter,
    [string[]]$BrowserSpec,
    [switch]$UseDisposablePostgres
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$repo = (Resolve-Path "$PSScriptRoot/../..").Path
$npm = if ($IsWindows) { 'npm.cmd' } else { 'npm' }
$results = [Collections.Generic.List[object]]::new()
$machineLock = if ($IsWindows) { [Threading.Mutex]::new($false, 'Local\AeroScience.LocalValidation') }
try {
    if ($machineLock -and !$machineLock.WaitOne(0)) { throw 'Another Windows local validation run owns the test ports.' }
} catch [Threading.AbandonedMutexException] {
    # The previous process exited. Windows transferred ownership to this run.
}
$root = Join-Path $repo 'artifacts/local-validation'
try {
    [IO.Directory]::CreateDirectory($root) | Out-Null
    # CI uses checkout-wide obj, node_modules and browser outputs.
    $lock = [IO.File]::Open((Join-Path $root 'checkout.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
} catch {
    if ($machineLock) { $machineLock.ReleaseMutex(); $machineLock.Dispose() }
    throw
}
$receipt = Join-Path $root ([DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($receipt) | Out-Null

function Invoke-Check([string]$Name, [string]$Tool, [string[]]$Arguments, [bool]$Ready = $true) {
    $entry = [ordered]@{ name = $Name; command = @($Tool) + $Arguments; status = 'Skipped'; seconds = 0 }
    $results.Add($entry)
    if (!$Ready) { $entry.reason = 'A preceding prerequisite failed'; return $false }
    if (!(Get-Command $Tool -ErrorAction SilentlyContinue)) {
        $entry.status = 'Unavailable'
        $entry.reason = "Missing executable: $Tool"
        return $false
    }
    $entry.log = "$Name.log"
    $timer = [Diagnostics.Stopwatch]::StartNew()
    Write-Host "Running $Name"
    & $Tool @Arguments *> (Join-Path $receipt $entry.log)
    $entry.exit_code = $LASTEXITCODE
    $entry.seconds = [math]::Round($timer.Elapsed.TotalSeconds, 2)
    $entry.status = if ($LASTEXITCODE -eq 0) { 'Passed' } else { 'Failed' }
    return $entry.status -eq 'Passed'
}

Push-Location $repo
$environment = [ordered]@{ platform = [Runtime.InteropServices.RuntimeInformation]::OSDescription; powershell = "$($PSVersionTable.PSVersion)" }
$coverage = [ordered]@{
    'Linux CI and native platform checks' = 'Requires Linux; see ci.yml linux and native jobs'
    'Docker deployment and recovery images' = 'Unavailable in this workflow; requires an isolated Docker environment'
    'PostgreSQL-backed authorization and recovery' = 'Unavailable in this workflow; PostgreSQL integration is disabled'
    'Genuine simulator and installed upgrade acceptance' = 'Requires genuine simulator testing and disposable Windows installation'
    'Hosted workflow and branch checks' = 'Requires future authorized hosted CI'
}
$originalDatabase = $env:AEROSCIENCE_ORG_TEST_DATABASE
$originalMeasurements = $env:AEROSCIENCE_P05_MEASUREMENTS
$originalBrowserArtifacts = $env:AEROSCIENCE_BROWSER_ARTIFACTS
$originalTemp = $env:TEMP
$originalTmp = $env:TMP
$originalTmpdir = $env:TMPDIR
$scratch = $null
try {
    # The Windows LASzip reader and library fixtures require a short temporary
    # path. Keep the unrelated checkout and diagnostic receipt paths out of it.
    $tempRoot = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path
    $scratchName = 'as-' + [guid]::NewGuid().ToString('N').Substring(0, 12)
    $scratch = (New-Item -Path (Join-Path $tempRoot $scratchName) -ItemType Directory).FullName
    if ($UseDisposablePostgres) {
        # Keep integration fixtures on the dedicated loopback identity used by CI.
        $testDatabase = 'Host=127.0.0.1;Port=55437;Database=aeroscience_org_tests;Username=aeroscience_test;Password=p13_disposable_loopback_only'
        if ($originalDatabase -cne $testDatabase) { throw 'Configure the dedicated disposable CI PostgreSQL service before enabling integration tests.' }
        $coverage['PostgreSQL-backed authorization and recovery'] = 'Disposable loopback enabled. Consult the individual test results in TRX.'
    } else {
        $env:AEROSCIENCE_ORG_TEST_DATABASE = $null
    }
    $env:AEROSCIENCE_P05_MEASUREMENTS = Join-Path $receipt 'storage.json'
    $env:AEROSCIENCE_BROWSER_ARTIFACTS = $receipt
    $env:TEMP = $env:TMP = $env:TMPDIR = $scratch
    $environment.commit = git rev-parse HEAD
    if ($LASTEXITCODE -ne 0) { throw 'Cannot resolve checkout source commit.' }
    $environment.dirty = [bool](git status --porcelain)
    if ($LASTEXITCODE -ne 0) { throw 'Cannot inspect checkout state.' }
    foreach ($tool in @('git', 'dotnet', 'node', $npm, 'python')) {
        $environment[$tool] = if (Get-Command $tool -ErrorAction SilentlyContinue) { "$(& $tool --version 2>&1)" } else { 'Missing' }
    }
    [void](Invoke-Check 'working-diff' git @('diff', '--check', 'HEAD'))
    [void](Invoke-Check 'information-audit' node @('scripts/build/audit-information.mjs', '--check'))
    $webReady = Test-Path node_modules/.package-lock.json
    if ($Level -ne 'Quick') {
        $webReady = Invoke-Check 'locked-npm' $npm @('ci', '--ignore-scripts')
        $railway = Invoke-Check 'locked-railway' $npm @('ci', '--ignore-scripts', '--prefix', 'deploy/organization/railway')
        [void](Invoke-Check 'railway' $npm @('test', '--prefix', 'deploy/organization/railway') $railway)
    }
    [void](Invoke-Check 'web-and-presentation' $npm @('run', 'check:web') $webReady)
    [void](Invoke-Check 'branding' $npm @('run', 'check:branding') $webReady)
    [void](Invoke-Check 'offline-assets' python @('scripts/build/verify_web_assets.py'))
    if ($Level -ne 'Quick' -or $DotNetFilter) {
        $restored = Invoke-Check 'locked-nuget' dotnet @('restore', 'AeroScience.sln', '--locked-mode')
        $built = Invoke-Check 'release-build' dotnet @('build', 'AeroScience.sln', '-c', 'Release', '--no-restore', '--nologo') $restored
        $testArgs = @('test', 'AeroScience.sln', '-c', 'Release', '--no-build', '--no-restore', '--results-directory', $receipt, '--logger', 'trx', '--blame-hang-timeout', '2m', '--blame-hang-dump-type', 'none')
        if ($DotNetFilter -and $Level -ne 'Full') { $testArgs += @('--filter', $DotNetFilter) }
        [void](Invoke-Check 'dotnet-tests' dotnet $testArgs $built)
    }
    if ($Level -ne 'Quick') {
        $browserArgs = @('-NoProfile', '-File', 'scripts/validation/Invoke-LocalBrowserRun.ps1')
        if ($Level -eq 'Standard') {
            if (!$BrowserSpec) {
                $BrowserSpec = @('runtime-version-082', 'simulator-selection-081', 'simulator-provenance-081',
                    'mission-layout-082', 'organizations-workspace-082', 'research-hierarchy-082', 'information-cleanup-082')
            }
            $browserArgs += $BrowserSpec
        }
        [void](Invoke-Check 'browser' pwsh $browserArgs ($webReady -and $built))
        if ($Level -eq 'Full') {
            $helper = if ($IsWindows) { 'windows-helpers' } else { $null }
            if ($helper) { [void](Invoke-Check 'python-helpers' python @('scripts/build/development_validation.py', $helper)) }
            else { [void](Invoke-Check 'python-helpers' python @('-m', 'unittest', 'discover', '-s', 'tests', '-p', 'test_*.py', '-v')) }
            if ($IsWindows) {
                [void](Invoke-Check 'installer-082' pwsh @('-NoProfile', '-File', 'scripts/build/Test-082BetaInstallerSyntax.ps1'))
                [void](Invoke-Check 'windows-earthdata-vault' dotnet @('run', '--project', 'tests/AeroScience.TestHost',
                    '-c', 'Release', '--no-build', '--no-restore', '--', '--earthdata-vault-probe') $built)
            }
            $hostDirectory = Join-Path $receipt 'recovery-host'
            $hostBuilt = Invoke-Check 'recovery-host' dotnet @('build', 'tests/AeroScience.TestHost', '-c', 'Release',
                '--no-restore', '--nologo', '--output', $hostDirectory) $built
            foreach ($smoke in 'recovery','evidence_recovery','library_recovery','source_deletion','aviation_recovery') {
                [void](Invoke-Check "smoke-$smoke" python @("scripts/build/smoke_$smoke.py", '--host-dll',
                    (Join-Path $hostDirectory 'AeroScience.TestHost.dll')) $hostBuilt)
            }
        } else {
            [void](Invoke-Check 'python-helpers' python @('-m', 'unittest', 'discover', '-s', 'tests', '-p', 'test_development_validation.py', '-v'))
        }
        [void](Invoke-Check 'dependency-locks' git @('diff', '--exit-code', 'HEAD', '--', '**/packages.lock.json', '**/package-lock.json', 'package-lock.json'))
    }
} finally {
    $env:AEROSCIENCE_ORG_TEST_DATABASE = $originalDatabase
    $env:AEROSCIENCE_P05_MEASUREMENTS = $originalMeasurements
    $env:AEROSCIENCE_BROWSER_ARTIFACTS = $originalBrowserArtifacts
    $env:TEMP = $originalTemp
    $env:TMP = $originalTmp
    $env:TMPDIR = $originalTmpdir
    try {
        $cleanup = [ordered]@{ name = 'scratch-cleanup'; status = 'Passed'; seconds = 0 }
        try {
            if ($scratch) {
                $verifiedScratch = (Resolve-Path -LiteralPath $scratch).Path
                if ($verifiedScratch -ne (Join-Path $tempRoot $scratchName) -or
                    ((Get-Item -LiteralPath $verifiedScratch).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                    throw 'Validation scratch is outside the expected run directory or is linked.'
                }
                Remove-Item -LiteralPath $verifiedScratch -Recurse -Force
            }
        } catch {
            $cleanup.status = 'Failed'
            $cleanup.reason = $_.Exception.Message
        }
        $results.Add($cleanup)
        $trx = @(Get-ChildItem $receipt -Filter '*.trx' | ForEach-Object {
            $report = ([xml](Get-Content $_.FullName -Raw)).TestRun
            $counters = $report.ResultSummary.Counters
            # VSTest can leave notExecuted at zero even when xUnit reports
            # skipped tests as NotExecuted results in the same TRX.
            $skipped = @($report.Results.UnitTestResult | Where-Object outcome -in 'NotExecuted','Skipped').Count
            @{ path = $_.Name; total = [int]$counters.total; passed = [int]$counters.passed
               failed = [int]$counters.failed; skipped = [Math]::Max($skipped, [int]$counters.notExecuted) }
        })
        $browserStats = if (Test-Path "$receipt/web-results.json") {
            (Get-Content "$receipt/web-results.json" -Raw | ConvertFrom-Json -Depth 100).stats
        }
        @{ level = $Level; environment = $environment; checks = $results; platform_gaps = $coverage;
           trx = $trx; browser = $browserStats; temporary_directory = $scratch } |
            ConvertTo-Json -Depth 8 | Set-Content (Join-Path $receipt 'receipt.json')
        @("# $Level local validation", '', "Source $($environment.commit) (dirty: $($environment.dirty))", '') +
            @($results | ForEach-Object { "- $($_.name) — $($_.status) ($($_.seconds)s) $($_.log) $($_.reason)" }) +
            @($trx | ForEach-Object { "- .NET $($_.passed) passed, $($_.failed) failed, $($_.skipped) skipped ($($_.path))" }) +
            @($(if ($browserStats) { "- Browser $($browserStats.expected) expected, $($browserStats.unexpected) unexpected, $($browserStats.skipped) skipped, $($browserStats.flaky) flaky" })) +
            @('', '## Platform coverage', '') + @($coverage.GetEnumerator() | ForEach-Object { "- $($_.Key) — $($_.Value)" }) |
            Set-Content (Join-Path $receipt 'summary.md')
        Write-Host "Validation receipt $receipt"
    } finally {
        Pop-Location
        $lock.Dispose()
        if ($machineLock) { $machineLock.ReleaseMutex(); $machineLock.Dispose() }
    }
}
if ($results.Where({ $_.status -ne 'Passed' }).Count) { throw 'One or more selected checks did not pass. See the validation receipt.' }
