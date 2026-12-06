#Requires -Version 7.0
param([Parameter(ValueFromRemainingArguments)][string[]]$Specs)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
if (!$IsWindows) {
    npm run test:web -- @Specs
    exit $LASTEXITCODE
}

# Every descendant of this run, including Playwright workers, Chromium and
# fixture servers, is scoped to a Windows job. Closing it cannot affect Chrome
# or a server started by another process. The child waits until assigned.
Add-Type @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public static class AeroScienceBrowserJob
{
    [StructLayout(LayoutKind.Sequential)]
    private struct Limits
    {
        public long ProcessTime, JobTime;
        public uint Flags;
        public UIntPtr MinWorkingSet, MaxWorkingSet;
        public uint ActiveProcessLimit;
        public UIntPtr Affinity;
        public uint Priority, Scheduling;
        public ulong ReadOperations, WriteOperations, OtherOperations;
        public ulong ReadBytes, WriteBytes, OtherBytes;
        public UIntPtr ProcessMemory, JobMemory, PeakProcessMemory, PeakJobMemory;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern SafeFileHandle CreateJobObjectW(IntPtr attributes, IntPtr name);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetInformationJobObject(SafeFileHandle job, int type, ref Limits limits, int size);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool AssignProcessToJobObject(SafeFileHandle job, SafeProcessHandle process);

    public static SafeFileHandle Create()
    {
        var job = CreateJobObjectW(IntPtr.Zero, IntPtr.Zero);
        if (job.IsInvalid) throw new Win32Exception();
        var limits = new Limits { Flags = 0x2000 }; // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        if (SetInformationJobObject(job, 9, ref limits, Marshal.SizeOf<Limits>())) return job;
        var error = new Win32Exception();
        job.Dispose();
        throw error;
    }

    public static void Assign(SafeFileHandle job, SafeProcessHandle process)
    {
        if (!AssignProcessToJobObject(job, process)) throw new Win32Exception();
    }
}
'@

$gateName = 'Local\AeroScience.Browser.Start.' + [guid]::NewGuid().ToString('N')
$gate = [Threading.EventWaitHandle]::new($false, [Threading.EventResetMode]::AutoReset, $gateName)
$job = $null
$process = $null
$assigned = $false
$exitCode = 1
try {
    $job = [AeroScienceBrowserJob]::Create()
    $child = @'
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$gate = [Threading.EventWaitHandle]::OpenExisting($env:AEROSCIENCE_BROWSER_GATE)
try { if (!$gate.WaitOne(15000)) { throw 'Browser test process was not attached to its job.' } }
finally { $gate.Dispose() }
$specs = @(ConvertFrom-Json -InputObject $env:AEROSCIENCE_BROWSER_SPECS)
npm.cmd run test:web -- @specs
exit $LASTEXITCODE
'@
    $info = [Diagnostics.ProcessStartInfo]::new((Get-Process -Id $PID).Path)
    $info.UseShellExecute = $false
    $info.WorkingDirectory = (Get-Location).Path
    $info.Environment['AEROSCIENCE_BROWSER_GATE'] = $gateName
    $info.Environment['AEROSCIENCE_BROWSER_SPECS'] = ConvertTo-Json -InputObject @($Specs | Where-Object { $_ }) -Compress
    [void]$info.Environment.Remove('CHROMIUM_PATH')
    foreach ($argument in '-NoProfile', '-NonInteractive', '-EncodedCommand', [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($child))) {
        $info.ArgumentList.Add($argument)
    }
    $process = [Diagnostics.Process]::Start($info)
    [AeroScienceBrowserJob]::Assign($job, $process.SafeHandle)
    $assigned = $true
    [void]$gate.Set()
    $process.WaitForExit()
    $exitCode = $process.ExitCode
} finally {
    if ($job) { $job.Dispose() }
    if ($process) {
        if (!$assigned -and !$process.HasExited) { $process.Kill(); $process.WaitForExit() }
        $process.Dispose()
    }
    $gate.Dispose()
}
exit $exitCode
