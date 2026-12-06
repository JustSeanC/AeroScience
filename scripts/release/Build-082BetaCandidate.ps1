#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')][string]$ExpectedSourceCommit,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [Parameter(Mandatory)][string]$VcRuntimePath,
    [Parameter(Mandatory)][string]$RuntimeApprovalRecord,
    [string]$SdkRoot = 'C:\MSFS 2024 SDK',
    [string]$InnoCompiler,
    [switch]$RuntimeRedistributionConfirmed
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
if (!$IsWindows -or [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture -ne 'X64') {
    throw 'The full engineering installer requires Windows x64.'
}
if (!$RuntimeRedistributionConfirmed) { throw 'Confirm the hash-bound SimConnect redistribution permission before packaging.' }
$repo = (Resolve-Path "$PSScriptRoot/../..").Path
$output = [IO.Path]::GetFullPath($OutputDirectory)
$sdk = (Resolve-Path -LiteralPath $SdkRoot).Path
$approval = (Resolve-Path -LiteralPath $RuntimeApprovalRecord).Path
$vc = (Resolve-Path -LiteralPath $VcRuntimePath).Path
$vcSignature = Get-AuthenticodeSignature -LiteralPath $vc
$vcVersion = [Diagnostics.FileVersionInfo]::GetVersionInfo($vc)
if ($vcSignature.Status -ne 'Valid' -or $vcSignature.SignerCertificate.Subject -notmatch 'Microsoft Corporation' -or
    $vcVersion.FileMajorPart -ne 14 -or $vcVersion.ProductName -notmatch 'Visual C\+\+' -or
    ($vcVersion.OriginalFilename -notmatch 'x64' -and $vcVersion.ProductName -notmatch 'x64')) {
    throw 'Supply the signed Microsoft Visual C++ v14 x64 redistributable.'
}
. "$PSScriptRoot/InnoSetup.ps1"
$compiler = Resolve-InnoSetupCompiler -InnoCompiler $InnoCompiler
$compilerVersion = Get-InnoSetupCompilerVersion -CompilerPath $compiler
. "$repo/scripts/build/Initialize-081NativeTools.ps1"
Initialize-081NativeTools $repo
$policy = "$PSScriptRoot/beta_release_082.py"
$originalTemp = $env:TEMP
$originalTmp = $env:TMP
Push-Location $repo
try {
    $locks = Join-Path $repo 'artifacts/local-validation'
    [IO.Directory]::CreateDirectory($locks) | Out-Null
    $checkout = [IO.File]::Open((Join-Path $locks 'checkout.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    $preflight = Join-Path $locks ('Beta082-preflight-' + [guid]::NewGuid().ToString('N') + '.json')
    python $policy preflight --source $ExpectedSourceCommit --folder $output --sdk $sdk --approval $approval --confirmed --report $preflight
    if ($LASTEXITCODE) { throw "Packaging preflight failed. Review $preflight." }
    New-Item -Path $output -ItemType Directory | Out-Null
    $logs = New-Item -Path "$output/Logs" -ItemType Directory
    Copy-Item -LiteralPath $preflight -Destination "$output/preflight.json"
    $proof = Get-Content $preflight -Raw | ConvertFrom-Json
    $env:TEMP = $env:TMP = (New-Item -Path "$output/Temporary" -ItemType Directory).FullName

    function Step([string]$Name, [string]$Tool, [string[]]$Arguments) {
        $log = Join-Path $logs.FullName "$Name.log"
        Write-Host "Running $Name"
        & $Tool @Arguments *> $log
        if ($LASTEXITCODE) { throw "$Name failed. See $log." }
        return $log
    }

    $app = Join-Path $output 'payload/application'
    $payload = Split-Path $app
    $intermediate = Join-Path $output 'Intermediate'
    $native = Join-Path $output 'Lidar'
    $properties = @('-p:AeroScienceBeta082=true', "-p:SourceRevisionId=$ExpectedSourceCommit", "-p:LidarBuildDirectory=$native")
    [void](Step 'locked-npm' npm.cmd @('ci', '--ignore-scripts'))
    [void](Step 'canonical-locales' node @('scripts/build/build-locales.mjs', '--check'))
    [void](Step 'locked-nuget' dotnet (@('restore', 'AeroScience.sln', '--locked-mode', '--artifacts-path', $intermediate) + $properties))
    [void](Step 'publish' dotnet (@('publish', 'src/AeroScience.Desktop', '-c', 'Release', '-r', 'win-x64',
        '--self-contained', 'true', '--no-restore', '--artifacts-path', $intermediate, '-o', $app) + $properties))
    foreach ($name in 'AeroScience.Engine.exe', 'createdump.exe') {
        if (Test-Path "$app/$name") { Remove-Item -LiteralPath "$app/$name" }
    }
    Get-ChildItem -LiteralPath $app -Recurse -File -Filter *.pdb | Remove-Item
    [void](Step 'desktop-branding' python @('scripts/build/verify_desktop_branding.py', '--folder', $app))
    $profileLog = Step 'compiled-profile' dotnet (@('run','--project','tests/AeroScience.TestHost','-c','Release',
        '--no-restore','--artifacts-path',$intermediate) + $properties + @('--','--profile-probe-beta082',"$app/AeroScience.Engine.dll",$ExpectedSourceCommit))
    $profile = @(Get-Content $profileLog | Where-Object { $_.StartsWith('{') -and $_.Contains('configuration_directory') })
    if ($profile.Count -ne 1) { throw 'Expected one published assembly and adapter identity proof.' }
    Set-Content "$app/compiled-profile.json" $profile
    Copy-Item -LiteralPath "$native/build.json",'native/lidar/source-policy.json','native/lidar/laszip/AUTHORS.txt' -Destination "$app/LidarRuntime"
    $decode = Step 'retained-laz' python @('scripts/release/private_validation_080.py','decoder-probe','--folder',"$app/LidarRuntime/AeroScience.LidarReader.exe")
    Copy-Item -LiteralPath $decode -Destination "$app/lidar-check.json"
    $hosts = @(Get-ChildItem "$intermediate/bin/AeroScience.TestHost" -Filter AeroScience.TestHost.dll -Recurse -File)
    if ($hosts.Count -ne 1) { throw 'Expected one isolated test host for the published-runtime smoke.' }
    $harness = Join-Path $output 'Temporary/startup-harness'
    Copy-Item -LiteralPath $hosts[0].Directory.FullName -Destination $harness -Recurse
    Get-ChildItem -LiteralPath $app | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $harness -Recurse -Force }
    $stableBetaProfile = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'AeroScience-Beta-v0.8.1'
    if (Test-Path -LiteralPath $stableBetaProfile) {
        $identity = Get-Content "$app/compiled-profile.json" -Raw | ConvertFrom-Json
        @{ status='Blocked'; reason='Existing beta profile preserved'; source_commit=$ExpectedSourceCommit
           engine_sha256=$identity.engine_sha256 } | ConvertTo-Json | Set-Content "$app/startup-no-simconnect.json"
    } else {
        [void](Step 'published-xplane-startup' dotnet @("$harness/AeroScience.TestHost.dll",'--beta082-startup',"$app/startup-no-simconnect.json"))
    }

    $stage = Join-Path $output 'SDK-Stage'
    [void](Step 'stage-toolbar' python @($policy,'stage','--source',$ExpectedSourceCommit,'--folder',$stage))
    [void](Step 'native-javascript' node @('scripts/build/native-javascript.mjs', $stage))
    $sdkInputs = ($proof.checks | Where-Object name -eq 'genuine-SDK-inputs').evidence
    $builder = Join-Path $sdk 'Tools/bin/fspackagetool.exe'
    $header = Join-Path $sdk 'SimConnect SDK/include/SimConnect.h'
    $runtime = Join-Path $sdk 'SimConnect SDK/lib/SimConnect.dll'
    function Hash([string]$Path) { (Get-FileHash -LiteralPath $Path).Hash.ToLowerInvariant() }
    function Assert-Sdk {
        if ((Hash $builder) -ne $sdkInputs.'fspackagetool.exe' -or (Hash $header) -ne $sdkInputs.'SimConnect.h' -or
            (Hash $runtime) -ne $sdkInputs.'SimConnect.dll') { throw 'SDK inputs changed after preflight.' }
    }
    Assert-Sdk
    [void](Step 'sdk-abi' cl.exe @('/nologo','/c','/EHsc','/std:c++17',"/I$(Split-Path $header)",
        "$repo/scripts/build/sdk-contract.cpp","/Fo$stage/sdk-contract.obj"))
    if (Get-Process -Name FlightSimulator,FlightSimulator2024,fspackagetool -ErrorAction SilentlyContinue) { throw 'Close MSFS and the SDK package builder first.' }
    Push-Location $stage
    try { [void](Step 'sdk-package' $builder @("$stage/AeroScience.xml", '-outputdir', "$stage/Output", '-tempdir', "$stage/PackageTemp", '-nopause')) }
    finally { Pop-Location }
    Assert-Sdk
    $packages = @(Get-ChildItem "$stage/Output" -Recurse -File -Filter manifest.json | Where-Object { $_.Directory.Name -eq 'aeroscience-beta-v0-8-1-toolbar' })
    if ($packages.Count -ne 1) { throw 'Expected one genuine SDK-built Beta 082 package.' }
    [IO.Directory]::CreateDirectory("$app/Toolbar") | Out-Null
    Copy-Item -LiteralPath $packages[0].Directory.FullName -Destination "$app/Toolbar" -Recurse
    $toolbar = "$app/Toolbar/aeroscience-beta-v0-8-1-toolbar"
    $files = Step 'verify-sdk' python @($policy,'toolbar','--source',$ExpectedSourceCommit,'--folder',$toolbar)
    @{ variant='toolbar-beta-082'; version='0.8.2-beta.1'; source_commit=$ExpectedSourceCommit; source_dirty=$false
       sdk_contract='passed'; builder_sha256=(Hash $builder); sdk_header_sha256=(Hash $header)
       built_utc=[DateTimeOffset]::UtcNow.ToString('o')
       files=(Get-Content $files -Raw | ConvertFrom-Json -AsHashtable)
       native_javascript=(Get-Content "$stage/native-javascript.json" -Raw | ConvertFrom-Json -AsHashtable) } |
        ConvertTo-Json -Depth 20 | Set-Content "$app/Toolbar/sdk-build.json"
    $runtimeProof = ($proof.checks | Where-Object name -eq 'native-runtime-loading-exports-authorization').evidence
    if ((Hash $runtime) -ne $runtimeProof.report.sha256) { throw 'SimConnect authorization does not match the SDK DLL.' }
    Copy-Item -LiteralPath $runtime -Destination "$app/SimConnect.dll"
    $publicRuntime = [ordered]@{}
    foreach ($key in 'checked_utc','sha256','file_version','architecture','export_check','exports') {
        if ($runtimeProof.report.PSObject.Properties[$key]) { $publicRuntime[$key] = $runtimeProof.report.$key }
    }
    $publicRuntime | ConvertTo-Json -Depth 10 | Set-Content "$app/runtime-check.json"
    $runtimeProof.public_authorization | ConvertTo-Json -Depth 10 | Set-Content "$app/RUNTIME-AUTHORIZATION.json"
    $dependencies = [ordered]@{}
    foreach ($relative in 'SimConnect.dll','LidarRuntime/AeroScience.LidarReader.exe') {
        $imports = Step ('imports-' + [IO.Path]::GetFileNameWithoutExtension($relative)) dumpbin.exe @('/DEPENDENTS',"$app/$relative")
        $dependencies[$relative] = @{ sha256=(Hash "$app/$relative"); imports=@(Get-Content $imports | ForEach-Object {
            if ($_ -match '^\s+([A-Za-z0-9_.-]+\.dll)\s*$') { $Matches[1].ToLowerInvariant() }
        } | Sort-Object -Unique) }
    }
    $dependencies | ConvertTo-Json -Depth 8 | Set-Content "$app/native-dependencies.json"
    Copy-Item -LiteralPath 'LICENSE','THIRD-PARTY-NOTICES.md' -Destination $app
    Copy-Item -LiteralPath 'licenses' -Destination $app -Recurse -Force
    Copy-Item -Path 'docs/beta/v0.8.2-beta.1/*' -Destination $payload
    @{ profile='beta082'; version='0.8.2-beta.1'; channel='beta'; source_commit=$ExpectedSourceCommit
       source_dirty=$false; stage='engineering'; target='win-x64'; public_release_approved=$false } |
        ConvertTo-Json | Set-Content "$app/build-info.json"
    [void](Step 'seal-payload' python @($policy,'seal','--source',$ExpectedSourceCommit,'--folder',$payload,'--report',"$app/Toolbar/sdk-build.json"))
    $marker = Join-Path $intermediate 'BETA081-INSTALL.ini'
    @('[AeroScienceBeta081]', 'Product=A081B101-37B0-4F61-9B2E-E89E876D516B', 'Version=0.8.2-beta.1',
        "PayloadSha256=$(Hash "$payload/BETA-PAYLOAD.json")", "SourceCommit=$ExpectedSourceCommit") | Set-Content -LiteralPath $marker -Encoding ascii
    $vcHash = Hash $vc
    [void](Step 'installer' $compiler @("/DPayloadDir=$payload","/DVcRuntime=$vc","/DOutputDirectory=$output",
        "/DInstallMarker=$marker","$repo/scripts/installer/AeroScienceBeta082.iss"))
    if ((Hash $vc) -ne $vcHash) { throw 'The runtime redistributable changed during compilation.' }
    [void](Step 'verify-seal' python @($policy,'verify','--source',$ExpectedSourceCommit,'--folder',$payload))
    $setup = Join-Path $output 'AeroScience-Engineering-Setup-v0.8.2-beta.1.exe'
    $checksum = Hash $setup
    "$checksum *$([IO.Path]::GetFileName($setup))" | Set-Content "$setup.sha256" -Encoding ascii
    @{ version='0.8.2-beta.1'; source_commit=$ExpectedSourceCommit; installer=[IO.Path]::GetFileName($setup); sha256=$checksum
       installer_signature=[string](Get-AuthenticodeSignature -LiteralPath $setup).Status; compiler_version="$compilerVersion"
       compiler_sha256=(Hash $compiler); vc_sha256=$vcHash; vc_version=$vcVersion.FileVersion
       payload_sha256=(Hash "$payload/BETA-PAYLOAD.json")
       engineering_status='Packaging checks passed'; installed_validation='Pending'; genuine_simulator='Pending'
       distribution_authorized=$false; public_release_accepted=$false } | ConvertTo-Json | Set-Content "$output/engineering.json"
    Write-Host "Unaccepted engineering installer $setup"
} finally {
    if ($checkout) { $checkout.Dispose() }
    $env:TEMP = $originalTemp
    $env:TMP = $originalTmp
    Pop-Location
}
