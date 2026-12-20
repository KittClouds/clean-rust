<#
.SYNOPSIS
    Single versioned native entry point for JEV-L1 Stage B (v02 — closed end-to-end execution path).
    Strictly decouples target-free prediction (`-Phase PredictOnly`) from separately authorized
    post-seal scoring & replay (`-Phase ScoreAndReplay`), plus `-Phase PreflightOnly`.

    Accurate resource control model (explicitly labeled in every emitted launch record):
      - OS_ENFORCED_JOB_OBJECT: CPU time (4 CPU-h = 14,400 s), host RAM (16 GiB), KILL_ON_JOB_CLOSE
      - SUPERVISOR_WALL_TIMEOUT_KILL_JOB: GPU wall time (10 h = 36,000 s) -> TerminateJobObject
      - PRELAUNCH_ADMISSION_CHECK_NON_DISRUPTIVE: RTX 3080 >= 8,704 MiB free VRAM (never kills other workloads)
      - IN_PROCESS_PYTORCH_CAP_AND_POST_MEASURED: <= 8 GiB PyTorch GPU memory fraction + peak telemetry
      - POST_RUN_MEASURED_NOT_OS_QUOTA: 10 GiB scratch/artifact ceiling (measured post-run, not OS disk quota)
      - LAUNCHER_CREATE_ONLY_CHECK: refuses existing -RunDir
      - NOT_OS_ENFORCED_UNELEVATED: host outbound firewall (unelevated worker cannot add Windows Firewall rules;
        sets HF_HUB_OFFLINE=1 and TRANSFORMERS_OFFLINE=1)
      - TWO_PHASE_CUSTODY_SEPARATION: targets remain under independent Chief/protected custody until
        prediction-seal-v01.json is sealed; PredictOnly refuses any target argument or target file.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("PreflightOnly", "PredictOnly", "ScoreAndReplay")]
    [string]$Phase,
    [Parameter(Mandatory = $true)]
    [string]$RunDir,
    [string]$GrantPath = "",
    [string]$CompletedAdjudicationPath = "",
    [string]$DevManifestDir = "",
    [string]$PredictionSealPath = "",
    [string]$TargetJoinPath = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$PythonExe = "C:\Users\shuga\AppData\Local\Programs\Python\Python313\python.exe"
$RepoRoot  = "C:\code land\clean-rust"
$PrepRoot  = Join-Path $RepoRoot "experiments\jev-l1-stage-b-prep-v01"
$DriverPy  = Join-Path $PrepRoot "package3_executable_instrument\run_stage_b_native_v01.py"

$RequiredFreeVramMiB = 8704.0                # Exact 8.5 GiB = 8,704 MiB
$CpuLimitSeconds     = 14400L                # 4 CPU hours (v03 cap)
$WallTimeoutMs       = 36000000              # 10 GPU hours (v03 cap)
$HostMemLimitBytes   = [uint64]17179869184   # 16 GiB (v03 cap)
$ScratchCapBytes     = [int64]10737418240    # 10 GiB (v03 cap)

function Get-Sha256Lower([string]$Path) {
    (Get-FileHash -Path $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-DirBytes([string]$DirPath) {
    if (-not (Test-Path $DirPath)) { return [int64]0 }
    [int64]$sum = 0
    foreach ($f in @(Get-ChildItem -Path $DirPath -Recurse -File -ErrorAction SilentlyContinue)) {
        if ($null -ne $f) { $sum += [int64]$f.Length }
    }
    return $sum
}

function Read-Trimmed([string]$Path) {
    if (-not (Test-Path $Path)) { return "" }
    $raw = [System.IO.File]::ReadAllText($Path)
    if ($null -eq $raw) { return "" }
    return $raw.Trim()
}

# --- 1. Non-admin, phase argument separation, & create-only RunDir ---
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)
if ($isAdmin) {
    throw "Refusing to launch Stage B under Administrator token; non-admin worker required."
}
if ($Phase -eq "PredictOnly" -and $TargetJoinPath) {
    throw "EARLY_TARGET_ACCESS: -TargetJoinPath is strictly prohibited in -Phase PredictOnly."
}
if (Test-Path $RunDir) {
    throw "Create-only RunDir already exists: $RunDir"
}

# --- 2. Verify exact frozen & admitted code/binding SHA-256s ---
$StaticExpected = [ordered]@{
    "probe.py"                 = @{ path = (Join-Path $RepoRoot "experiments\jev-frozen-readout-v01\probe.py"); expected = "a3049d52e1183c806c84522a617a05646eb86fbcb69af72b5bb26f4808852cb1" }
    "extract_lfm.py"           = @{ path = (Join-Path $RepoRoot "experiments\jev-lfm-variable-v07\extract_lfm.py"); expected = "b8cd79a9a3265eca0fde5f509ba7c058bc2065d7747efe17ff7c7c1f6335b2d0" }
    "pkg1_binding.json"        = @{ path = (Join-Path $PrepRoot "package1_checkpoint_identity\stage-b-checkpoint-and-backbone-binding-v01.json"); expected = "ffde7d51610275c925e0014eeb06f4d720309683cc6360c037df2069e78e4fb4" }
    "pkg2_catalog.json"        = @{ path = (Join-Path $PrepRoot "package2_scientific_population\candidate-catalog-proposal-v01.json"); expected = "8886b33510bf9458fcb88976598f0e5622572ac26ce1def638af205f4bc72887" }
    "pkg2_form.json"           = @{ path = (Join-Path $PrepRoot "package2_scientific_population\blinded-adjudication-form-v01.json"); expected = "12ff9b5a64ba8b53df80c1a3b7e4d35b79a02c5d2f939fac98a8a562c37fd2e7" }
}
$VerifiedHashes = [ordered]@{}
foreach ($k in $StaticExpected.Keys) {
    $act = Get-Sha256Lower $StaticExpected[$k].path
    if ($act -ne $StaticExpected[$k].expected) {
        throw "Frozen dependency hash mismatch for ${k}: $act != $($StaticExpected[$k].expected)"
    }
    $VerifiedHashes[$k] = $act
}
$CodePaths = [ordered]@{
    "verify_adjudication_v01.py"        = (Join-Path $PrepRoot "package2_scientific_population\verify_adjudication_v01.py")
    "stage_b_instrument_v01.py"         = (Join-Path $PrepRoot "package3_executable_instrument\stage_b_instrument_v01.py")
    "stage_b_analyze_and_replay_v01.py" = (Join-Path $PrepRoot "package3_executable_instrument\stage_b_analyze_and_replay_v01.py")
    "run_stage_b_native_v01.py"         = $DriverPy
    "Run-StageBNative-v01.ps1"          = $PSCommandPath
}
foreach ($k in $CodePaths.Keys) {
    $VerifiedHashes[$k] = Get-Sha256Lower $CodePaths[$k]
}

# If PredictOnly or ScoreAndReplay, also verify the launcher's own code hashes against the scoped grant BEFORE launching Python
if ($Phase -ne "PreflightOnly") {
    if (-not $GrantPath -or -not (Test-Path $GrantPath)) {
        throw "GRANT_INVALID: -GrantPath is required for -Phase $Phase"
    }
    $grantObj = Get-Content -Path $GrantPath -Raw | ConvertFrom-Json
    if ($null -eq $grantObj.admitted_code_sha256s) {
        throw "GRANT_INVALID: grant missing admitted_code_sha256s"
    }
    foreach ($prop in $grantObj.admitted_code_sha256s.PSObject.Properties) {
        $cname = $prop.Name
        $cexp  = $prop.Value.ToLowerInvariant()
        if ($VerifiedHashes.Contains($cname)) {
            if ($VerifiedHashes[$cname] -ne $cexp) {
                throw "GRANT_INVALID: launcher pre-check code hash drift for ${cname}: $($VerifiedHashes[$cname]) != $cexp"
            }
        }
    }
}

# --- 3. Immediate non-disruptive GPU VRAM & disk check ---
$smiRaw = (& nvidia-smi --query-gpu=name,driver_version,memory.total,memory.free,memory.used --format=csv,noheader,nounits).Trim()
$smiParts = $smiRaw -split ',' | ForEach-Object { $_.Trim() }
$gpuName      = $smiParts[0]
$driverVer    = $smiParts[1]
$vramTotalMiB = [double]$smiParts[2]
$vramFreeMiB  = [double]$smiParts[3]
$vramUsedMiB  = [double]$smiParts[4]
$needsGpu     = ($Phase -ne "ScoreAndReplay")
$meetsVram    = (-not $needsGpu) -or (($gpuName -eq "NVIDIA GeForce RTX 3080") -and ($vramFreeMiB -ge $RequiredFreeVramMiB))

$driveInfo = [System.IO.DriveInfo]::new("D")
$diskFreeBytes = [int64]$driveInfo.AvailableFreeSpace
$meetsDisk = ($diskFreeBytes -ge $ScratchCapBytes)

New-Item -ItemType Directory -Path $RunDir -ErrorAction Stop | Out-Null
$LogsDir = Join-Path $RunDir "logs-v01"
New-Item -ItemType Directory -Path $LogsDir -ErrorAction Stop | Out-Null

$ResourceAudit = [ordered]@{
    cpu_time_limit_seconds        = @{ ceiling = $CpuLimitSeconds; enforcement_mode = "OS_ENFORCED_JOB_OBJECT" }
    host_memory_limit_bytes       = @{ ceiling = $HostMemLimitBytes; enforcement_mode = "OS_ENFORCED_JOB_OBJECT" }
    process_tree_termination      = @{ enabled = $true; enforcement_mode = "OS_ENFORCED_JOB_OBJECT" }
    gpu_wall_time_limit_ms        = @{ ceiling = $WallTimeoutMs; enforcement_mode = "SUPERVISOR_WALL_TIMEOUT_KILL_JOB" }
    gpu_vram_free_floor_mib       = @{ floor = $RequiredFreeVramMiB; observed_mib = $vramFreeMiB; enforcement_mode = "PRELAUNCH_ADMISSION_CHECK_NON_DISRUPTIVE"; unrelated_gpu_workloads_terminated = $false }
    gpu_allocation_cap_mib        = @{ ceiling = 8192; enforcement_mode = if ($needsGpu) { "IN_PROCESS_PYTORCH_CAP_AND_POST_MEASURED" } else { "CPU_ONLY_CUDA_HIDDEN" } }
    scratch_and_output_cap_bytes  = @{ ceiling = $ScratchCapBytes; enforcement_mode = "POST_RUN_MEASURED_NOT_OS_QUOTA" }
    create_only_output_dir        = @{ enforced = $true; enforcement_mode = "LAUNCHER_CREATE_ONLY_CHECK" }
    host_outbound_network_block   = @{ applied = $false; enforcement_mode = "NOT_OS_ENFORCED_UNELEVATED"; note = "Non-admin worker cannot add Windows Firewall rules; HF_HUB_OFFLINE=1 and TRANSFORMERS_OFFLINE=1 set in child environment." }
    target_custody_boundary       = @{ enforcement_mode = "TWO_PHASE_CUSTODY_SEPARATION"; note = "PredictOnly accepts no target path and rejects any target file in DevManifestDir; targets stay under independent Chief/protected custody until prediction-seal-v01.json is recorded, then release only to separately authorized ScoreAndReplay." }
}

if (-not $meetsVram -or -not $meetsDisk) {
    $deferRecord = [ordered]@{
        schema = "jev-l1-stage-b-native-launch-record-v02"
        phase = $Phase
        status = if (-not $meetsVram) { "STAGE_B_ADMISSION_DEFERRED_INSUFFICIENT_VRAM" } else { "STAGE_B_ADMISSION_DEFERRED_INSUFFICIENT_DISK" }
        timestamp_utc = (Get-Date).ToUniversalTime().ToString("o")
        worker_user = $env:USERNAME
        is_administrator = $isAdmin
        gpu_check = [ordered]@{
            gpu_name = $gpuName
            driver_version = $driverVer
            vram_total_mib = $vramTotalMiB
            vram_free_mib = $vramFreeMiB
            vram_used_mib = $vramUsedMiB
            required_free_vram_mib = $RequiredFreeVramMiB
            deficit_mib = [math]::Round([math]::Max(0.0, $RequiredFreeVramMiB - $vramFreeMiB), 2)
            passed = $meetsVram
        }
        disk_check = [ordered]@{
            drive = "D:"
            free_bytes = $diskFreeBytes
            required_bytes = $ScratchCapBytes
            passed = $meetsDisk
        }
        resource_controls_audit = $ResourceAudit
        verified_hashes = $VerifiedHashes
        job_object_launched = $false
    }
    $recPath = Join-Path $LogsDir "launch-record-v02.json"
    $json = $deferRecord | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($recPath, $json + "`n")
    Write-Output $json
    exit 2
}

# --- 4. Compile Win32 Job Object launcher ---
Add-Type -TypeDefinition @"
using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;

public class StageBJobResultV2 {
    public int ExitCode;
    public int Pid;
    public double WallMs;
    public double CpuUserMs;
    public double CpuKernelMs;
    public ulong PeakJobMemoryBytes;
    public uint TotalProcesses;
    public uint ActiveProcessesAtExit;
    public bool TimedOut;
}

public static class StageBJobRunnerV2 {
    private const uint JOB_OBJECT_LIMIT_JOB_TIME = 0x00000004;
    private const uint JOB_OBJECT_LIMIT_JOB_MEMORY = 0x00000200;
    private const uint JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x00002000;
    private const int JobObjectBasicAccountingInformation = 1;
    private const int JobObjectExtendedLimitInformation = 9;

    [StructLayout(LayoutKind.Sequential)]
    struct IO_COUNTERS {
        public ulong ReadOperationCount, WriteOperationCount, OtherOperationCount;
        public ulong ReadTransferCount, WriteTransferCount, OtherTransferCount;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct JOBOBJECT_BASIC_LIMIT_INFORMATION {
        public long PerProcessUserTimeLimit, PerJobUserTimeLimit;
        public uint LimitFlags;
        public UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize;
        public uint ActiveProcessLimit;
        public UIntPtr Affinity;
        public uint PriorityClass, SchedulingClass;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct JOBOBJECT_EXTENDED_LIMIT_INFORMATION {
        public JOBOBJECT_BASIC_LIMIT_INFORMATION BasicLimitInformation;
        public IO_COUNTERS IoInfo;
        public UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct JOBOBJECT_BASIC_ACCOUNTING_INFORMATION {
        public long TotalUserTime, TotalKernelTime, ThisPeriodTotalUserTime, ThisPeriodTotalKernelTime;
        public uint TotalPageFaultCount, TotalProcesses, ActiveProcesses, TotalTerminatedProcesses;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr CreateJobObject(IntPtr lpJobAttributes, string lpName);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool SetInformationJobObject(IntPtr hJob, int infoType, IntPtr lpJobObjectInfo, uint cbJobObjectInfoLength);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool QueryInformationJobObject(IntPtr hJob, int infoType, IntPtr lpJobObjectInfo, uint cbJobObjectInfoLength, out uint lpReturnLength);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool AssignProcessToJobObject(IntPtr hJob, IntPtr hProcess);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool TerminateJobObject(IntPtr hJob, uint uExitCode);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool CloseHandle(IntPtr hObject);

    public static StageBJobResultV2 Run(
        string fileName, string arguments, string workDir,
        string stdoutPath, string stderrPath,
        long cpuLimitSec, ulong memLimitBytes, int wallTimeoutMs, bool hideCuda)
    {
        IntPtr job = CreateJobObject(IntPtr.Zero, null);
        if (job == IntPtr.Zero) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        try {
            var ext = new JOBOBJECT_EXTENDED_LIMIT_INFORMATION();
            ext.BasicLimitInformation.LimitFlags =
                JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_JOB_TIME | JOB_OBJECT_LIMIT_JOB_MEMORY;
            ext.BasicLimitInformation.PerJobUserTimeLimit = cpuLimitSec * 10000000L;
            ext.JobMemoryLimit = (UIntPtr)memLimitBytes;
            int extSize = Marshal.SizeOf(typeof(JOBOBJECT_EXTENDED_LIMIT_INFORMATION));
            IntPtr extPtr = Marshal.AllocHGlobal(extSize);
            try {
                Marshal.StructureToPtr(ext, extPtr, false);
                if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, extPtr, (uint)extSize))
                    throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            } finally { Marshal.FreeHGlobal(extPtr); }

            var psi = new ProcessStartInfo {
                FileName = fileName, Arguments = arguments, WorkingDirectory = workDir,
                UseShellExecute = false, CreateNoWindow = true,
                RedirectStandardOutput = true, RedirectStandardError = true, RedirectStandardInput = true
            };
            psi.EnvironmentVariables["PYTHONDONTWRITEBYTECODE"] = "1";
            psi.EnvironmentVariables["PYTHONNOUSERSITE"] = "1";
            psi.EnvironmentVariables["HF_HUB_OFFLINE"] = "1";
            psi.EnvironmentVariables["TRANSFORMERS_OFFLINE"] = "1";
            if (hideCuda) {
                psi.EnvironmentVariables["CUDA_VISIBLE_DEVICES"] = "";
            }

            var sw = Stopwatch.StartNew();
            using (var proc = new Process { StartInfo = psi }) {
                if (!proc.Start()) throw new InvalidOperationException("Failed to start Stage B Python process.");
                proc.StandardInput.Close();
                if (!AssignProcessToJobObject(job, proc.Handle)) {
                    int err = Marshal.GetLastWin32Error();
                    try { proc.Kill(); } catch {}
                    throw new System.ComponentModel.Win32Exception(err, "AssignProcessToJobObject failed");
                }
                var outTask = proc.StandardOutput.ReadToEndAsync();
                var errTask = proc.StandardError.ReadToEndAsync();
                bool exited = proc.WaitForExit(wallTimeoutMs);
                bool timedOut = !exited;
                if (timedOut) {
                    TerminateJobObject(job, 124);
                    proc.WaitForExit();
                }
                sw.Stop();
                File.WriteAllText(stdoutPath, outTask.Result);
                File.WriteAllText(stderrPath, errTask.Result);

                uint retLen;
                var acct = new JOBOBJECT_BASIC_ACCOUNTING_INFORMATION();
                int acctSize = Marshal.SizeOf(typeof(JOBOBJECT_BASIC_ACCOUNTING_INFORMATION));
                IntPtr acctPtr = Marshal.AllocHGlobal(acctSize);
                try {
                    if (QueryInformationJobObject(job, JobObjectBasicAccountingInformation, acctPtr, (uint)acctSize, out retLen))
                        acct = (JOBOBJECT_BASIC_ACCOUNTING_INFORMATION)Marshal.PtrToStructure(acctPtr, typeof(JOBOBJECT_BASIC_ACCOUNTING_INFORMATION));
                } finally { Marshal.FreeHGlobal(acctPtr); }

                var extOut = new JOBOBJECT_EXTENDED_LIMIT_INFORMATION();
                IntPtr extOutPtr = Marshal.AllocHGlobal(extSize);
                try {
                    if (QueryInformationJobObject(job, JobObjectExtendedLimitInformation, extOutPtr, (uint)extSize, out retLen))
                        extOut = (JOBOBJECT_EXTENDED_LIMIT_INFORMATION)Marshal.PtrToStructure(extOutPtr, typeof(JOBOBJECT_EXTENDED_LIMIT_INFORMATION));
                } finally { Marshal.FreeHGlobal(extOutPtr); }

                TerminateJobObject(job, 0);
                return new StageBJobResultV2 {
                    ExitCode = proc.ExitCode, Pid = proc.Id,
                    WallMs = Math.Round(sw.Elapsed.TotalMilliseconds, 2),
                    CpuUserMs = Math.Round(acct.TotalUserTime / 10000.0, 2),
                    CpuKernelMs = Math.Round(acct.TotalKernelTime / 10000.0, 2),
                    PeakJobMemoryBytes = extOut.PeakJobMemoryUsed.ToUInt64(),
                    TotalProcesses = acct.TotalProcesses,
                    ActiveProcessesAtExit = acct.ActiveProcesses,
                    TimedOut = timedOut
                };
            }
        } finally { CloseHandle(job); }
    }
}
"@

# Build phase-specific Python CLI args
if ($Phase -eq "PreflightOnly") {
    $pyArgs = "-B `"$DriverPy`" --mode preflight --run-dir `"$RunDir`""
} elseif ($Phase -eq "PredictOnly") {
    if (-not $CompletedAdjudicationPath -or -not $DevManifestDir) {
        throw "PredictOnly requires -GrantPath, -CompletedAdjudicationPath, and -DevManifestDir."
    }
    $pyArgs = "-B `"$DriverPy`" --mode predict --run-dir `"$RunDir`" --grant-path `"$GrantPath`" --completed-adjudication `"$CompletedAdjudicationPath`" --dev-manifest-dir `"$DevManifestDir`""
} else {
    if (-not $PredictionSealPath -or -not $TargetJoinPath) {
        throw "ScoreAndReplay requires -GrantPath, -PredictionSealPath, and -TargetJoinPath."
    }
    $pyArgs = "-B `"$DriverPy`" --mode score --run-dir `"$RunDir`" --grant-path `"$GrantPath`" --prediction-seal-path `"$PredictionSealPath`" --target-join-path `"$TargetJoinPath`""
}

$stdoutPath = Join-Path $LogsDir "stdout.log"
$stderrPath = Join-Path $LogsDir "stderr.log"
$hideCuda = ($Phase -eq "ScoreAndReplay")
$jobRes = [StageBJobRunnerV2]::Run($PythonExe, $pyArgs, $RunDir, $stdoutPath, $stderrPath, $CpuLimitSeconds, $HostMemLimitBytes, $WallTimeoutMs, $hideCuda)

$scratchBytes = Get-DirBytes $RunDir
$ResourceAudit.scratch_and_output_cap_bytes["measured_bytes"] = $scratchBytes
if ($scratchBytes -gt $ScratchCapBytes) {
    throw "Stage B 10 GiB scratch cap exceeded (post-run measurement): $scratchBytes bytes"
}

$record = [ordered]@{
    schema = "jev-l1-stage-b-native-launch-record-v02"
    phase = $Phase
    status = if ($jobRes.ExitCode -eq 0) { "STAGE_B_${Phase}_PASS" } else { "STAGE_B_${Phase}_FAILED" }
    timestamp_utc = (Get-Date).ToUniversalTime().ToString("o")
    worker_user = $env:USERNAME
    is_administrator = $isAdmin
    resource_controls_audit = $ResourceAudit
    execution = [ordered]@{
        pid = $jobRes.Pid
        exit_code = $jobRes.ExitCode
        timed_out = $jobRes.TimedOut
        wall_ms = $jobRes.WallMs
        cpu_user_ms = $jobRes.CpuUserMs
        cpu_kernel_ms = $jobRes.CpuKernelMs
        peak_job_memory_bytes = $jobRes.PeakJobMemoryBytes
        total_processes = $jobRes.TotalProcesses
        active_processes_at_exit = $jobRes.ActiveProcessesAtExit
    }
    verified_hashes = $VerifiedHashes
    stdout_excerpt = (Read-Trimmed $stdoutPath)
    stderr_excerpt = (Read-Trimmed $stderrPath)
}

$recPath = Join-Path $LogsDir "launch-record-v02.json"
$jsonOut = $record | ConvertTo-Json -Depth 10
[System.IO.File]::WriteAllText($recPath, $jsonOut + "`n")
Write-Output $jsonOut
exit $jobRes.ExitCode
