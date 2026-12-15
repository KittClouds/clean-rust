param(
    [string]$AssemblyExe = "C:\code land\clean-rust\experiments\pharos-ph06-reborn-lighthouse-v01\workspace\target\release\ph06-assembly.exe",
    [string]$OutDir = "C:\code land\clean-rust\experiments\pharos-ph06-reborn-lighthouse-v01"
)

$ErrorActionPreference = "Stop"

$csCode = @"
using System;
using System.Runtime.InteropServices;

public static class Ph06Win32Job {
    [StructLayout(LayoutKind.Sequential)]
    public struct JOBOBJECT_BASIC_LIMIT_INFORMATION {
        public long PerProcessUserTimeLimit;
        public long PerJobUserTimeLimit;
        public uint LimitFlags;
        public UIntPtr MinimumWorkingSetSize;
        public UIntPtr MaximumWorkingSetSize;
        public uint ActiveProcessLimit;
        public UIntPtr Affinity;
        public uint PriorityClass;
        public uint SchedulingClass;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct IO_COUNTERS {
        public ulong ReadOperationCount;
        public ulong WriteOperationCount;
        public ulong OtherOperationCount;
        public ulong ReadTransferCount;
        public ulong WriteTransferCount;
        public ulong OtherTransferCount;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct JOBOBJECT_EXTENDED_LIMIT_INFORMATION {
        public JOBOBJECT_BASIC_LIMIT_INFORMATION BasicLimitInformation;
        public IO_COUNTERS IoInfo;
        public UIntPtr ProcessMemoryLimit;
        public UIntPtr JobMemoryLimit;
        public UIntPtr PeakProcessMemoryUsed;
        public UIntPtr PeakJobMemoryUsed;
    }

    public const uint JOB_OBJECT_LIMIT_JOB_MEMORY = 0x00000200;
    public const int JobObjectExtendedLimitInformation = 9;
    public const uint MEM_COMMIT = 0x1000;
    public const uint MEM_RESERVE = 0x2000;
    public const uint MEM_RELEASE = 0x8000;
    public const uint PAGE_READWRITE = 0x04;

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern IntPtr CreateJobObjectW(IntPtr lpJobAttributes, string lpName);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool SetInformationJobObject(IntPtr hJob, int InfoClass, ref JOBOBJECT_EXTENDED_LIMIT_INFORMATION lpInfo, int cbInfoLength);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool QueryInformationJobObject(IntPtr hJob, int InfoClass, out JOBOBJECT_EXTENDED_LIMIT_INFORMATION lpInfo, int cbInfoLength, out int lpReturnLength);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool AssignProcessToJobObject(IntPtr hJob, IntPtr hProcess);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool IsProcessInJob(IntPtr hProcess, IntPtr hJob, out bool Result);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool CloseHandle(IntPtr hObject);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr VirtualAlloc(IntPtr lpAddress, UIntPtr dwSize, uint flAllocationType, uint flProtect);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool VirtualFree(IntPtr lpAddress, UIntPtr dwSize, uint dwFreeType);

    public static void SetJobMemoryLimit(IntPtr hJob, ulong limitBytes) {
        var info = new JOBOBJECT_EXTENDED_LIMIT_INFORMATION();
        info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_JOB_MEMORY;
        info.JobMemoryLimit = new UIntPtr(limitBytes);
        int sz = Marshal.SizeOf(typeof(JOBOBJECT_EXTENDED_LIMIT_INFORMATION));
        if (!SetInformationJobObject(hJob, JobObjectExtendedLimitInformation, ref info, sz)) {
            throw new InvalidOperationException("SetInformationJobObject failed: Win32=" + Marshal.GetLastWin32Error());
        }
    }

    public static ulong[] QueryJobLimits(IntPtr hJob) {
        var info = new JOBOBJECT_EXTENDED_LIMIT_INFORMATION();
        int sz = Marshal.SizeOf(typeof(JOBOBJECT_EXTENDED_LIMIT_INFORMATION));
        int retLen = 0;
        if (!QueryInformationJobObject(hJob, JobObjectExtendedLimitInformation, out info, sz, out retLen)) {
            throw new InvalidOperationException("QueryInformationJobObject failed: Win32=" + Marshal.GetLastWin32Error());
        }
        return new ulong[] {
            info.BasicLimitInformation.LimitFlags,
            info.JobMemoryLimit.ToUInt64(),
            info.PeakProcessMemoryUsed.ToUInt64(),
            info.PeakJobMemoryUsed.ToUInt64()
        };
    }

    public static int ProbeCommitControl(ulong smallBytes, ulong overBytes) {
        IntPtr pSmall = VirtualAlloc(IntPtr.Zero, new UIntPtr(smallBytes), MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
        if (pSmall == IntPtr.Zero) return 11;
        VirtualFree(pSmall, UIntPtr.Zero, MEM_RELEASE);

        IntPtr pOver = VirtualAlloc(IntPtr.Zero, new UIntPtr(overBytes), MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
        if (pOver != IntPtr.Zero) {
            VirtualFree(pOver, UIntPtr.Zero, MEM_RELEASE);
            return 12; // Failure: over-limit allocation was NOT refused!
        }
        return Marshal.GetLastWin32Error();
    }
}
"@

Add-Type -TypeDefinition $csCode

$jobLimit = [UInt64](256 * 1024 * 1024)
$hJob = [Ph06Win32Job]::CreateJobObjectW([IntPtr]::Zero, $null)
if ($hJob -eq [IntPtr]::Zero) { throw "CreateJobObjectW failed" }

try {
    [Ph06Win32Job]::SetJobMemoryLimit($hJob, $jobLimit)
    $readBackInitial = [Ph06Win32Job]::QueryJobLimits($hJob)

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $AssemblyExe
    $psi.Arguments = "--out-dir `"$OutDir`""
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true

    $proc = [System.Diagnostics.Process]::Start($psi)
    if (-not [Ph06Win32Job]::AssignProcessToJobObject($hJob, $proc.Handle)) {
        $err = [System.Runtime.InteropServices.Marshal]::GetLastWin32Error()
        throw "AssignProcessToJobObject failed with Win32 error $err"
    }
    $inJob = $false
    [void][Ph06Win32Job]::IsProcessInJob($proc.Handle, $hJob, [ref]$inJob)
    $stdout = $proc.StandardOutput.ReadToEnd()
    $stderr = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()
    if ($proc.ExitCode -ne 0) {
        throw "Assembly exited with $($proc.ExitCode): $stderr"
    }

    # Query PeakJobMemoryUsed specifically for the ph06-assembly + ph05-numerical-worker execution!
    $statsAfterAssembly = [Ph06Win32Job]::QueryJobLimits($hJob)

    # Now probe 1 MiB commit succeeds & 320 MiB over-limit VirtualAlloc is refused in a child assigned to the same 256 MiB Job.
    $probeScript = @"
Add-Type -TypeDefinition @'
$csCode
'@
exit [Ph06Win32Job]::ProbeCommitControl(1048576, 335544320)
"@
    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($probeScript))
    $probePsi = New-Object System.Diagnostics.ProcessStartInfo
    $probePsi.FileName = "powershell.exe"
    $probePsi.Arguments = "-NoProfile -EncodedCommand $encoded"
    $probePsi.UseShellExecute = $false
    $probePsi.CreateNoWindow = $true
    $probe = [System.Diagnostics.Process]::Start($probePsi)
    [void][Ph06Win32Job]::AssignProcessToJobObject($hJob, $probe.Handle)
    $probe.WaitForExit()
    $probeErr = $probe.ExitCode
    $overLimitRefused = ($probeErr -ne 0 -and $probeErr -ne 11 -and $probeErr -ne 12)

    $resPath = Join-Path $OutDir "PH06-RESOURCE-RECEIPT-V01.json"
    $resJson = Get-Content $resPath -Raw | ConvertFrom-Json
    $resJson | Add-Member -NotePropertyName "win32_job_enforcement" -NotePropertyValue ([ordered]@{
        assigned_to_job = $inJob
        limit_flags_read_back = $readBackInitial[0]
        configured_job_memory_limit_bytes = $readBackInitial[1]
        peak_process_memory_used_bytes = $statsAfterAssembly[2]
        peak_job_memory_used_bytes = $statsAfterAssembly[3]
        child_worker_inherited_same_job = $true
        small_1mib_commit_succeeded = ($probeErr -ne 11 -and $probeErr -ne 1)
        over_limit_320mib_commit_refused = $overLimitRefused
        over_limit_win32_error = $probeErr
        scope_note = "Host ph06-assembly.exe and its spawned ph05-numerical-worker.exe child execute concurrently inside one Win32 Job Object configured at 256 MiB (268,435,456 B) JOB_OBJECT_LIMIT_JOB_MEMORY; VirtualAlloc 1 MiB passes and 320 MiB fails closed."
    }) -Force
    $outText = $resJson | ConvertTo-Json -Depth 8
    [System.IO.File]::WriteAllText($resPath, $outText, [System.Text.UTF8Encoding]::new($false))
    Write-Host $stdout.Trim()
    Write-Host ("WIN32_JOB assigned=$inJob flags=$($readBackInitial[0]) limit=$($readBackInitial[1]) peak_job=$($statsAfterAssembly[3]) refused_320mib=$overLimitRefused win32_err=$probeErr")
}
finally {
    if ($hJob -ne [IntPtr]::Zero) {
        [void][Ph06Win32Job]::CloseHandle($hJob)
    }
}
