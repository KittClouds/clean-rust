<#
.SYNOPSIS
    Unified Stage B native Win32 Job Object launcher (v02 — aggregate multi-phase resource enforcement).
    Preserves `Run-StageBNative-v01.ps1` (`cce86079...`) untouched.

    Covers EVERY Stage B execution phase under one Win32 Job Object launcher with cumulative
    aggregate accounting (`aggregate-resource-ledger-v01.json` in `-FlightRoot`):
      - PreflightOnly
      - BuildExclusions  (runs `build_l1_exclusion_sets_v01.py` under scoped prep grant)
      - BuildDevPanel    (runs compiled v02 release generator `0542a21b...`, separating target-free dir & custody targets dir)
      - ExtractFeatures  (runs `extract_stage_b_dev_features_v02.py` `8b0f88c3...` with >= 8,704 MiB VRAM check + Job Object)
      - PredictOnly      (runs `run_stage_b_native_v02.py --mode predict` with >= 8,704 MiB VRAM check + blind receipt `674a3af4...`)
      - ScoreAndReplay   (runs `run_stage_b_native_v02.py --mode score` CPU-only under separate scoring grant)

    Aggregate ceilings enforced across ALL phases of `-FlightRoot`:
      - Total CPU time across all phases <= 4 CPU-hours (14,400 s) -> remaining seconds passed to Win32 JOB_OBJECT_LIMIT_JOB_TIME
      - Total GPU wall time across ExtractFeatures + PredictOnly <= 10 GPU-hours (36,000 s) -> remaining ms passed to wall timeout
      - Per-phase host memory <= 16 GiB -> Win32 JOB_OBJECT_LIMIT_JOB_MEMORY + KILL_ON_JOB_CLOSE
      - Cumulative scratch/artifact bytes across `-FlightRoot` <= 10 GiB -> POST_RUN_MEASURED_NOT_OS_QUOTA
      - RTX 3080 free VRAM >= 8,704 MiB before ExtractFeatures & PredictOnly -> PRELAUNCH_ADMISSION_CHECK_NON_DISRUPTIVE
      - Outbound network block -> NOT_OS_ENFORCED_UNELEVATED (HF_HUB_OFFLINE=1, TRANSFORMERS_OFFLINE=1 set)
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("PreflightOnly", "BuildExclusions", "BuildDevPanel", "ExtractFeatures", "PredictOnly", "ScoreAndReplay")]
    [string]$Phase,
    [Parameter(Mandatory = $true)]
    [string]$FlightRoot,
    [Parameter(Mandatory = $true)]
    [string]$PhaseRunDir,
    [string]$GrantPath = "",
    [string]$BlindComparisonReceiptPath = "C:\Users\shuga\AppData\Local\Kammi-JEV-L1-BlindReview-v01\blind-comparison-receipt-v01.json",
    [string]$ExclusionPayloadPath = "",
    [string]$ExpectedExclusionSha256 = "",
    [string]$DevManifestDir = "",
    [string]$CustodyTargetsDir = "",
    [string]$CustodyTargetProbePath = "",
    [string]$PredictionSealPath = "",
    [string]$TargetJoinPath = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$PythonExe    = "C:\Users\shuga\AppData\Local\Programs\Python\Python313\python.exe"
$RepoRoot     = "C:\code land\clean-rust"
$PrepRoot     = Join-Path $RepoRoot "experiments\jev-l1-stage-b-prep-v01"
$Pkg2Root     = Join-Path $PrepRoot "package2_scientific_population"
$Pkg3Root     = Join-Path $PrepRoot "package3_executable_instrument"
$ExclPy       = Join-Path $Pkg2Root "build_l1_exclusion_sets_v01.py"
$GenExe       = "D:\cargo-targets\jev-l1-stage-b-generator-dev-v02\release\jev-l1-stage-b-dev-panel-generator-v01.exe"
$ExtractPy    = Join-Path $Pkg2Root "extract_stage_b_dev_features_v02.py"
$DriverV02Py  = Join-Path $Pkg3Root "run_stage_b_native_v02.py"
$CatalogPath  = Join-Path $Pkg2Root "candidate-catalog-proposal-v01.json"

$RequiredFreeVramMiB   = 8704.0                # Exact 8.5 GiB = 8,704 MiB
$AggregateCpuLimitSec  = 14400.0               # 4 CPU hours total across all phases
$AggregateGpuWallMs    = 36000000.0            # 10 GPU hours total across ExtractFeatures + PredictOnly
$HostMemLimitBytes     = [uint64]17179869184   # 16 GiB per-job OS Job Object ceiling
$AggregateScratchCapB  = [int64]10737418240    # 10 GiB cumulative post-run measured ceiling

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

# --- 1. Non-admin, target-boundary, & create-only checks ---
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)
if ($isAdmin) {
    throw "Refusing to launch Stage B under Administrator token; non-admin worker required."
}
if (($Phase -eq "PredictOnly" -or $Phase -eq "ExtractFeatures") -and $TargetJoinPath) {
    throw "EARLY_TARGET_ACCESS: -TargetJoinPath is strictly prohibited in -Phase $Phase."
}
if (Test-Path $PhaseRunDir) {
    throw "Create-only PhaseRunDir already exists: $PhaseRunDir"
}

# --- 2. Pin ALL frozen + v02 Package 1-3 + Blind Comparison Receipt SHA-256s ---
$PinnedHashes = [ordered]@{
    "probe.py"                             = @{ path = (Join-Path $RepoRoot "experiments\jev-frozen-readout-v01\probe.py"); expected = "a3049d52e1183c806c84522a617a05646eb86fbcb69af72b5bb26f4808852cb1" }
    "extract_lfm.py"                       = @{ path = (Join-Path $RepoRoot "experiments\jev-lfm-variable-v07\extract_lfm.py"); expected = "b8cd79a9a3265eca0fde5f509ba7c058bc2065d7747efe17ff7c7c1f6335b2d0" }
    "pkg1_binding.json"                    = @{ path = (Join-Path $PrepRoot "package1_checkpoint_identity\stage-b-checkpoint-and-backbone-binding-v01.json"); expected = "ffde7d51610275c925e0014eeb06f4d720309683cc6360c037df2069e78e4fb4" }
    "pkg2_catalog.json"                    = @{ path = $CatalogPath; expected = "8886b33510bf9458fcb88976598f0e5622572ac26ce1def638af205f4bc72887" }
    "pkg2_form.json"                       = @{ path = (Join-Path $Pkg2Root "blinded-adjudication-form-v01.json"); expected = "12ff9b5a64ba8b53df80c1a3b7e4d35b79a02c5d2f939fac98a8a562c37fd2e7" }
    "blind_comparison_receipt.json"        = @{ path = $BlindComparisonReceiptPath; expected = "674a3af44aada0234271a32f604fa6c32ab0367820547bba801ec0d0c71afa04" }
    "build_l1_exclusion_sets_v01.py"       = @{ path = $ExclPy; expected = "2886a1b87ba098726006db49701b6236193c6cbfc75a05dcb17746bb6ec49c26" }
    "generator_dev_v02_release.exe"        = @{ path = $GenExe; expected = "0542a21b873e4a962df99ffb24902db35d6663949ee8622af25abb092cd80f59" }
    "extract_stage_b_dev_features_v02.py"  = @{ path = $ExtractPy; expected = "8b0f88c33d4a1b424292f6b2b3e0b7612229c0a099d07086dc860d883daa284b" }
    "verify_adjudication_v01.py"           = @{ path = (Join-Path $Pkg2Root "verify_adjudication_v01.py"); expected = "763863a0cbaf699f7748449fbcc269ef5a32612a2805de9b909213108efb9132" }
    "stage_b_instrument_v01.py"            = @{ path = (Join-Path $Pkg3Root "stage_b_instrument_v01.py"); expected = "aece7c932ef79e30b16ff8543654f9c53ff0fdee1a166ebc95fa0e9d0d64af56" }
    "stage_b_analyze_and_replay_v01.py"    = @{ path = (Join-Path $Pkg3Root "stage_b_analyze_and_replay_v01.py"); expected = "c6fde32025206d3fc98b0bb686c87a61b47b91801d20e3f6f60f561b98f31b98" }
    "run_stage_b_native_v01.py"            = @{ path = (Join-Path $Pkg3Root "run_stage_b_native_v01.py"); expected = "cf8d11ff03594835f26229662b20b3c43cf093b272618036d03dbb5d90c85742" }
}
$VerifiedHashes = [ordered]@{}
foreach ($k in $PinnedHashes.Keys) {
    $act = Get-Sha256Lower $PinnedHashes[$k].path
    if ($act -ne $PinnedHashes[$k].expected) {
        throw "Bound hash mismatch for ${k}: $act != $($PinnedHashes[$k].expected)"
    }
    $VerifiedHashes[$k] = $act
}
$VerifiedHashes["run_stage_b_native_v02.py"] = Get-Sha256Lower $DriverV02Py
$VerifiedHashes["Run-StageBNative-v02.ps1"]  = Get-Sha256Lower $PSCommandPath

# Verify grant hashes for any non-preflight phase BEFORE starting Job Object
if ($Phase -ne "PreflightOnly") {
    if (-not $GrantPath -or -not (Test-Path $GrantPath)) {
        throw "GRANT_INVALID: -GrantPath required for -Phase $Phase"
    }
    $grantObj = Get-Content -Path $GrantPath -Raw | ConvertFrom-Json
    if ($grantObj.status -ne "AUTHORIZED") {
        throw "GRANT_INVALID: grant status is '$($grantObj.status)', expected 'AUTHORIZED'"
    }
    if ($null -eq $grantObj.admitted_code_sha256s) {
        throw "GRANT_INVALID: grant missing admitted_code_sha256s"
    }
    foreach ($prop in $grantObj.admitted_code_sha256s.PSObject.Properties) {
        $cname = $prop.Name
        $cexp  = $prop.Value.ToLowerInvariant()
        if ($VerifiedHashes.Contains($cname) -and $VerifiedHashes[$cname] -ne $cexp) {
            throw "GRANT_INVALID: code hash drift for ${cname}: $($VerifiedHashes[$cname]) != $cexp"
        }
    }
}

# --- 3. Load or initialize aggregate resource ledger across ALL Stage B phases ---
New-Item -ItemType Directory -Path $FlightRoot -Force | Out-Null
$LedgerPath = Join-Path $FlightRoot "aggregate-resource-ledger-v01.json"
if (Test-Path $LedgerPath) {
    $ledger = Get-Content -Path $LedgerPath -Raw | ConvertFrom-Json
    $spentCpuSec   = [double]$ledger.cumulative_cpu_seconds
    $spentGpuWallMs = [double]$ledger.cumulative_gpu_wall_ms
    $priorPhases   = @($ledger.phases)
} else {
    $spentCpuSec    = 0.0
    $spentGpuWallMs = 0.0
    $priorPhases    = @()
}

$remCpuSec    = [math]::Floor($AggregateCpuLimitSec - $spentCpuSec)
$remGpuWallMs = [math]::Floor($AggregateGpuWallMs - $spentGpuWallMs)
if ($remCpuSec -le 1) {
    throw "BUDGET_BREACH: aggregate 4 CPU-hour ceiling exhausted ($spentCpuSec s spent)"
}
$needsGpu = ($Phase -eq "PreflightOnly" -or $Phase -eq "ExtractFeatures" -or $Phase -eq "PredictOnly")
if ($needsGpu -and $remGpuWallMs -le 1000) {
    throw "BUDGET_BREACH: aggregate 10 GPU-hour wall ceiling exhausted ($spentGpuWallMs ms spent)"
}

# --- 4. Immediate non-disruptive RTX 3080 VRAM & disk check ---
$smiRaw   = (& nvidia-smi --query-gpu=name,driver_version,memory.total,memory.free,memory.used --format=csv,noheader,nounits).Trim()
$smiParts = $smiRaw -split ',' | ForEach-Object { $_.Trim() }
$gpuName      = $smiParts[0]
$driverVer    = $smiParts[1]
$vramTotalMiB = [double]$smiParts[2]
$vramFreeMiB  = [double]$smiParts[3]
$vramUsedMiB  = [double]$smiParts[4]
$meetsVram    = (-not $needsGpu) -or (($gpuName -eq "NVIDIA GeForce RTX 3080") -and ($vramFreeMiB -ge $RequiredFreeVramMiB))

$driveInfo     = [System.IO.DriveInfo]::new("D")
$diskFreeBytes = [int64]$driveInfo.AvailableFreeSpace
$meetsDisk     = ($diskFreeBytes -ge $AggregateScratchCapB)

New-Item -ItemType Directory -Path $PhaseRunDir -ErrorAction Stop | Out-Null
$LogsDir = Join-Path $PhaseRunDir "logs-v02"
New-Item -ItemType Directory -Path $LogsDir -ErrorAction Stop | Out-Null

$ResourceAudit = [ordered]@{
    aggregate_cpu_time_seconds    = @{ ceiling = $AggregateCpuLimitSec; spent_before_phase = $spentCpuSec; remaining_enforced_job_sec = $remCpuSec; enforcement_mode = "OS_ENFORCED_JOB_OBJECT_AGGREGATE_REMAINING" }
    aggregate_gpu_wall_time_ms    = @{ ceiling = $AggregateGpuWallMs; spent_before_phase = $spentGpuWallMs; remaining_enforced_ms = $remGpuWallMs; enforcement_mode = "SUPERVISOR_WALL_TIMEOUT_KILL_JOB_AGGREGATE_REMAINING" }
    host_memory_limit_bytes       = @{ ceiling = $HostMemLimitBytes; enforcement_mode = "OS_ENFORCED_JOB_OBJECT" }
    process_tree_termination      = @{ enabled = $true; enforcement_mode = "OS_ENFORCED_JOB_OBJECT" }
    gpu_vram_free_floor_mib       = @{ floor = $RequiredFreeVramMiB; observed_mib = $vramFreeMiB; enforcement_mode = "PRELAUNCH_ADMISSION_CHECK_NON_DISRUPTIVE"; unrelated_gpu_workloads_terminated = $false }
    gpu_allocation_cap_mib        = @{ ceiling = 8192; enforcement_mode = if ($needsGpu) { "IN_PROCESS_PYTORCH_CAP_AND_POST_MEASURED" } else { "CPU_ONLY_CUDA_HIDDEN" } }
    aggregate_scratch_cap_bytes   = @{ ceiling = $AggregateScratchCapB; enforcement_mode = "POST_RUN_MEASURED_NOT_OS_QUOTA" }
    create_only_phase_dir         = @{ enforced = $true; enforcement_mode = "LAUNCHER_CREATE_ONLY_CHECK" }
    host_outbound_network_block   = @{ applied = $false; enforcement_mode = "NOT_OS_ENFORCED_UNELEVATED"; note = "Unelevated shuga cannot create Windows Firewall rules; HF_HUB_OFFLINE=1 and TRANSFORMERS_OFFLINE=1 set in child environment." }
    target_custody_boundary       = @{ enforcement_mode = "TWO_PHASE_CUSTODY_SEPARATION_WITH_NEGATIVE_PROBE"; note = "BuildDevPanel writes targets only into physically separate CustodyTargetsDir; PredictOnly accepts no target path, checks DevManifestDir for zero target files, and runs negative read probe against CustodyTargetProbePath when supplied." }
}

if (-not $meetsVram -or -not $meetsDisk) {
    $deferRecord = [ordered]@{
        schema = "jev-l1-stage-b-native-launch-record-v03"
        phase = $Phase
        status = if (-not $meetsVram) { "STAGE_B_ADMISSION_DEFERRED_INSUFFICIENT_VRAM" } else { "STAGE_B_ADMISSION_DEFERRED_INSUFFICIENT_DISK" }
        timestamp_utc = (Get-Date).ToUniversalTime().ToString("o")
        worker_user = $env:USERNAME
        is_administrator = $isAdmin
        gpu_check = [ordered]@{
            gpu_name = $gpuName; driver_version = $driverVer
            vram_total_mib = $vramTotalMiB; vram_free_mib = $vramFreeMiB; vram_used_mib = $vramUsedMiB
            required_free_vram_mib = $RequiredFreeVramMiB
            deficit_mib = [math]::Round([math]::Max(0.0, $RequiredFreeVramMiB - $vramFreeMiB), 2)
            passed = $meetsVram
        }
        disk_check = [ordered]@{ drive = "D:"; free_bytes = $diskFreeBytes; required_bytes = $AggregateScratchCapB; passed = $meetsDisk }
        resource_controls_audit = $ResourceAudit
        verified_hashes = $VerifiedHashes
        job_object_launched = $false
    }
    $recPath = Join-Path $LogsDir "launch-record-v03.json"
    $json = $deferRecord | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($recPath, $json + "`n")
    Write-Output $json
    exit 2
}

# --- 5. Compile Win32 Job Object runner ---
Add-Type -TypeDefinition @"
using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;

public class StageBJobResultV3 {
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

public static class StageBJobRunnerV3 {
    private const uint JOB_OBJECT_LIMIT_JOB_TIME = 0x00000004;
    private const uint JOB_OBJECT_LIMIT_JOB_MEMORY = 0x00000200;
    private const uint JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x00002000;
    private const int JobObjectBasicAccountingInformation = 1;
    private const int JobObjectExtendedLimitInformation = 9;

    [StructLayout(LayoutKind.Sequential)]
    struct IO_COUNTERS { public ulong ReadOperationCount, WriteOperationCount, OtherOperationCount, ReadTransferCount, WriteTransferCount, OtherTransferCount; }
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

    public static StageBJobResultV3 Run(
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
            if (hideCuda) { psi.EnvironmentVariables["CUDA_VISIBLE_DEVICES"] = ""; }

            var sw = Stopwatch.StartNew();
            using (var proc = new Process { StartInfo = psi }) {
                if (!proc.Start()) throw new InvalidOperationException("Failed to start Stage B child process.");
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
                if (timedOut) { TerminateJobObject(job, 124); proc.WaitForExit(); }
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
                return new StageBJobResultV3 {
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

# --- 6. Build phase command line ---
$childExe = $PythonExe
$childArgs = ""
$hideCuda = (-not $needsGpu)
$wallLimitMs = if ($needsGpu) { [int][math]::Min($remGpuWallMs, 36000000.0) } else { [int][math]::Min($remCpuSec * 1000.0, 14400000.0) }

switch ($Phase) {
    "PreflightOnly" {
        $childArgs = "-B `"$DriverV02Py`" --mode preflight --run-dir `"$PhaseRunDir`" --blind-comparison-receipt `"$BlindComparisonReceiptPath`""
    }
    "BuildExclusions" {
        $outExclDir = Join-Path $PhaseRunDir "l1-exclusions-v01"
        $childArgs = "-B `"$ExclPy`" --authorized-output-dir `"$outExclDir`""
    }
    "BuildDevPanel" {
        if (-not $DevManifestDir -or -not $CustodyTargetsDir -or -not $ExclusionPayloadPath -or -not $ExpectedExclusionSha256) {
            throw "BuildDevPanel requires -DevManifestDir, -CustodyTargetsDir, -ExclusionPayloadPath, and -ExpectedExclusionSha256."
        }
        $childExe  = $GenExe
        $childArgs = "`"$DevManifestDir`" `"$CustodyTargetsDir`" `"$ExclusionPayloadPath`" `"$ExpectedExclusionSha256`" `"$CatalogPath`" `"$($VerifiedHashes['pkg2_catalog.json'])`""
    }
    "ExtractFeatures" {
        if (-not $DevManifestDir) { throw "ExtractFeatures requires -DevManifestDir." }
        $childArgs = "-B `"$ExtractPy`" --authorized-dev-manifest-dir `"$DevManifestDir`""
    }
    "PredictOnly" {
        if (-not $DevManifestDir) { throw "PredictOnly requires -GrantPath and -DevManifestDir." }
        $childArgs = "-B `"$DriverV02Py`" --mode predict --run-dir `"$PhaseRunDir`" --grant-path `"$GrantPath`" --blind-comparison-receipt `"$BlindComparisonReceiptPath`" --dev-manifest-dir `"$DevManifestDir`""
        if ($CustodyTargetProbePath) {
            $childArgs += " --custody-target-probe-path `"$CustodyTargetProbePath`""
        }
    }
    "ScoreAndReplay" {
        if (-not $PredictionSealPath -or -not $TargetJoinPath) { throw "ScoreAndReplay requires -GrantPath, -PredictionSealPath, and -TargetJoinPath." }
        $childArgs = "-B `"$DriverV02Py`" --mode score --run-dir `"$PhaseRunDir`" --grant-path `"$GrantPath`" --prediction-seal-path `"$PredictionSealPath`" --target-join-path `"$TargetJoinPath`""
    }
}

$stdoutPath = Join-Path $LogsDir "stdout.log"
$stderrPath = Join-Path $LogsDir "stderr.log"
$jobRes = [StageBJobRunnerV3]::Run($childExe, $childArgs, $PhaseRunDir, $stdoutPath, $stderrPath, [int64]$remCpuSec, $HostMemLimitBytes, $wallLimitMs, $hideCuda)

# --- 7. Update aggregate multi-phase resource ledger & check 10 GiB cumulative scratch ceiling ---
$phaseCpuSec    = [math]::Round(($jobRes.CpuUserMs + $jobRes.CpuKernelMs) / 1000.0, 4)
$newCpuSec      = [math]::Round($spentCpuSec + $phaseCpuSec, 4)
$phaseGpuWallMs = if ($Phase -eq "ExtractFeatures" -or $Phase -eq "PredictOnly") { $jobRes.WallMs } else { 0.0 }
$newGpuWallMs   = [math]::Round($spentGpuWallMs + $phaseGpuWallMs, 2)
$cumScratchB    = Get-DirBytes $FlightRoot
$ResourceAudit.aggregate_scratch_cap_bytes["measured_cumulative_bytes"] = $cumScratchB

$phaseEntry = [ordered]@{
    phase = $Phase
    phase_run_dir = $PhaseRunDir
    timestamp_utc = (Get-Date).ToUniversalTime().ToString("o")
    exit_code = $jobRes.ExitCode
    wall_ms = $jobRes.WallMs
    cpu_seconds = $phaseCpuSec
    gpu_wall_ms = $phaseGpuWallMs
    peak_job_memory_bytes = $jobRes.PeakJobMemoryBytes
    active_processes_at_exit = $jobRes.ActiveProcessesAtExit
}
$updatedLedger = [ordered]@{
    schema = "jev-l1-stage-b-aggregate-resource-ledger-v01"
    flight_root = $FlightRoot
    ceilings = [ordered]@{
        cpu_seconds = $AggregateCpuLimitSec
        gpu_wall_ms = $AggregateGpuWallMs
        host_memory_bytes = $HostMemLimitBytes
        scratch_bytes = $AggregateScratchCapB
    }
    cumulative_cpu_seconds = $newCpuSec
    cumulative_gpu_wall_ms = $newGpuWallMs
    cumulative_scratch_bytes = $cumScratchB
    phases = @($priorPhases + $phaseEntry)
}
[System.IO.File]::WriteAllText($LedgerPath, ($updatedLedger | ConvertTo-Json -Depth 10) + "`n")

if ($cumScratchB -gt $AggregateScratchCapB) {
    throw "BUDGET_BREACH: aggregate 10 GiB scratch cap exceeded ($cumScratchB bytes across $FlightRoot)"
}

$record = [ordered]@{
    schema = "jev-l1-stage-b-native-launch-record-v03"
    phase = $Phase
    status = if ($jobRes.ExitCode -eq 0) { "STAGE_B_${Phase}_PASS" } else { "STAGE_B_${Phase}_FAILED" }
    timestamp_utc = (Get-Date).ToUniversalTime().ToString("o")
    worker_user = $env:USERNAME
    is_administrator = $isAdmin
    aggregate_ledger_path = $LedgerPath
    aggregate_spent_after_phase = [ordered]@{
        cpu_seconds = $newCpuSec
        gpu_wall_ms = $newGpuWallMs
        scratch_bytes = $cumScratchB
    }
    resource_controls_audit = $ResourceAudit
    execution = [ordered]@{
        pid = $jobRes.Pid; exit_code = $jobRes.ExitCode; timed_out = $jobRes.TimedOut
        wall_ms = $jobRes.WallMs; cpu_user_ms = $jobRes.CpuUserMs; cpu_kernel_ms = $jobRes.CpuKernelMs
        peak_job_memory_bytes = $jobRes.PeakJobMemoryBytes
        total_processes = $jobRes.TotalProcesses; active_processes_at_exit = $jobRes.ActiveProcessesAtExit
    }
    verified_hashes = $VerifiedHashes
    stdout_excerpt = (Read-Trimmed $stdoutPath)
    stderr_excerpt = (Read-Trimmed $stderrPath)
}
$recPath = Join-Path $LogsDir "launch-record-v03.json"
$jsonOut = $record | ConvertTo-Json -Depth 10
[System.IO.File]::WriteAllText($recPath, $jsonOut + "`n")
Write-Output $jsonOut
exit $jobRes.ExitCode
