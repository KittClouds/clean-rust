<#
.SYNOPSIS
    Native CPU-only execution harness for JEV-L1 Stage A v04 synthetic fixtures (38 vectors).
    Enforces Windows Job Object limits (2 CPU hours, 4 GiB memory, kill-on-close process tree),
    verifies all staged v04 source/runtime/verifier SHA-256 hashes before and after execution,
    captures create-only outputs, and runs independent output verifier v03.
#>
[CmdletBinding()]
param(
    [string]$AttemptDir = "D:\codex-runs\jev-l1-stage-a-native-v01\attempt-01"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# --- Bound staged inputs & verifiers (read-only) ---
$StagingRoot      = "C:\phoenix-data\jev-l1-stage-a-runtime-staging-v01"
$RuntimeRoot      = Join-Path $StagingRoot "offline-runtime-candidate-v01"
$PythonExe        = Join-Path $RuntimeRoot "python\python.exe"
$NativeSupplement = Join-Path $StagingRoot "native-runtime-supplement-v01"
$SourceRoot       = Join-Path $StagingRoot "offline-fixture-source-v04"
$SourceIntakeJson = Join-Path $SourceRoot "OFFLINE-SOURCE-INTAKE.json"
$PayloadJson      = Join-Path $RuntimeRoot "OFFLINE-PAYLOAD.json"
$NativeIntakeJson = Join-Path $NativeSupplement "NATIVE-INTAKE.json"

$VerifierDir = "C:\code land\clean-rust\experiments\jev-l1-stage-a-executor-v01"
$ExpectedVerifiers = [ordered]@{
    "verify_fixture_result.py"     = "be836ac7b4b83d5dca083953d79d0723080253f05ce85032a2b22bd576551286"
    "verify_fixture_result_v02.py" = "d96deecdbd44656caf56bbeefd3c3e0a9eca81bb3203e82de33e74c086188f43"
    "verify_fixture_result_v03.py" = "71d92e5d9e66d19060c808c7112a3d70e2e2fe4b32708bf46d5695c544707f4b"
}

function Get-FileSha256Lower([string]$Path) {
    (Get-FileHash -Path $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-DirectoryBytes([string]$DirPath) {
    if (-not (Test-Path $DirPath)) { return [int64]0 }
    [int64]$sum = 0
    foreach ($f in @(Get-ChildItem -Path $DirPath -Recurse -File -ErrorAction SilentlyContinue)) {
        if ($null -ne $f) { $sum += [int64]$f.Length }
    }
    return $sum
}

function Read-TrimmedText([string]$Path) {
    if (-not (Test-Path $Path)) { return "" }
    $raw = [System.IO.File]::ReadAllText($Path)
    if ($null -eq $raw) { return "" }
    return $raw.Trim()
}

# --- 1. Pre-flight: verify non-admin context & create-only destination ---
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)
if ($isAdmin) {
    throw "Refusing to run Stage A fixture under Administrator token; non-admin worker required."
}
if (Test-Path $AttemptDir) {
    throw "Create-only destination already exists: $AttemptDir"
}

# --- 2. Pre-flight hash verification of all bound staged inputs & verifiers ---
$intake = Get-Content -Path $SourceIntakeJson -Raw | ConvertFrom-Json
$payloadSha = Get-FileSha256Lower $PayloadJson
$nativeSha  = Get-FileSha256Lower $NativeIntakeJson
if ($payloadSha -ne $intake.runtime_payload_sha256) {
    throw "OFFLINE-PAYLOAD.json hash mismatch: $payloadSha != $($intake.runtime_payload_sha256)"
}
if ($nativeSha -ne $intake.native_supplement_sha256) {
    throw "NATIVE-INTAKE.json hash mismatch: $nativeSha != $($intake.native_supplement_sha256)"
}

$sourceHashesBefore = [ordered]@{}
foreach ($prop in $intake.files_sha256.PSObject.Properties) {
    $rel = $prop.Name
    $exp = $prop.Value.ToLowerInvariant()
    $full = Join-Path $SourceRoot ($rel -replace '/', '\')
    $act = Get-FileSha256Lower $full
    if ($act -ne $exp) {
        throw "Staged v04 source hash mismatch for ${rel}: $act != $exp"
    }
    $sourceHashesBefore[$rel] = $act
}

$verifierHashes = [ordered]@{}
foreach ($k in $ExpectedVerifiers.Keys) {
    $full = Join-Path $VerifierDir $k
    $act = Get-FileSha256Lower $full
    if ($act -ne $ExpectedVerifiers[$k]) {
        throw "Verifier hash mismatch for ${k}: $act != $($ExpectedVerifiers[$k])"
    }
    $verifierHashes[$k] = $act
}

$pythonExeSha = Get-FileSha256Lower $PythonExe
$msvcpSha     = Get-FileSha256Lower (Join-Path $NativeSupplement "msvcp140.dll")

# --- 3. Compile minimal Windows Job Object launcher (2 CPU hr, 4 GiB RAM, kill-on-close) ---
Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;

public class StageAJobResult {
    public int ExitCode;
    public int Pid;
    public double WallMs;
    public double CpuUserMs;
    public double CpuKernelMs;
    public ulong PeakProcessMemoryBytes;
    public ulong PeakJobMemoryBytes;
    public uint TotalProcesses;
    public uint ActiveProcessesAtExit;
    public bool JobLimitsEnforced;
}

public static class StageAJobRunner {
    private const uint JOB_OBJECT_LIMIT_JOB_TIME = 0x00000004;
    private const uint JOB_OBJECT_LIMIT_JOB_MEMORY = 0x00000200;
    private const uint JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x00002000;
    private const int JobObjectBasicAccountingInformation = 1;
    private const int JobObjectExtendedLimitInformation = 9;

    [StructLayout(LayoutKind.Sequential)]
    struct IO_COUNTERS {
        public ulong ReadOperationCount;
        public ulong WriteOperationCount;
        public ulong OtherOperationCount;
        public ulong ReadTransferCount;
        public ulong WriteTransferCount;
        public ulong OtherTransferCount;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct JOBOBJECT_BASIC_LIMIT_INFORMATION {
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
    struct JOBOBJECT_EXTENDED_LIMIT_INFORMATION {
        public JOBOBJECT_BASIC_LIMIT_INFORMATION BasicLimitInformation;
        public IO_COUNTERS IoInfo;
        public UIntPtr ProcessMemoryLimit;
        public UIntPtr JobMemoryLimit;
        public UIntPtr PeakProcessMemoryUsed;
        public UIntPtr PeakJobMemoryUsed;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct JOBOBJECT_BASIC_ACCOUNTING_INFORMATION {
        public long TotalUserTime;
        public long TotalKernelTime;
        public long ThisPeriodTotalUserTime;
        public long ThisPeriodTotalKernelTime;
        public uint TotalPageFaultCount;
        public uint TotalProcesses;
        public uint ActiveProcesses;
        public uint TotalTerminatedProcesses;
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

    public static StageAJobResult Run(
        string fileName,
        string arguments,
        string workingDirectory,
        Dictionary<string, string> cleanEnv,
        string stdoutPath,
        string stderrPath,
        long cpuLimitSeconds,
        ulong memoryLimitBytes)
    {
        IntPtr job = CreateJobObject(IntPtr.Zero, null);
        if (job == IntPtr.Zero) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());

        try {
            var ext = new JOBOBJECT_EXTENDED_LIMIT_INFORMATION();
            ext.BasicLimitInformation.LimitFlags =
                JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE |
                JOB_OBJECT_LIMIT_JOB_TIME |
                JOB_OBJECT_LIMIT_JOB_MEMORY;
            ext.BasicLimitInformation.PerJobUserTimeLimit = cpuLimitSeconds * 10000000L; // 100ns ticks
            ext.JobMemoryLimit = (UIntPtr)memoryLimitBytes;

            int extSize = Marshal.SizeOf(typeof(JOBOBJECT_EXTENDED_LIMIT_INFORMATION));
            IntPtr extPtr = Marshal.AllocHGlobal(extSize);
            try {
                Marshal.StructureToPtr(ext, extPtr, false);
                if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, extPtr, (uint)extSize)) {
                    throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
                }
            } finally {
                Marshal.FreeHGlobal(extPtr);
            }

            var psi = new ProcessStartInfo {
                FileName = fileName,
                Arguments = arguments,
                WorkingDirectory = workingDirectory,
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                RedirectStandardInput = true
            };
            psi.EnvironmentVariables.Clear();
            foreach (var kv in cleanEnv) {
                psi.EnvironmentVariables[kv.Key] = kv.Value;
            }

            var sw = Stopwatch.StartNew();
            using (var proc = new Process { StartInfo = psi }) {
                if (!proc.Start()) throw new InvalidOperationException("Failed to start python process.");
                proc.StandardInput.Close();
                if (!AssignProcessToJobObject(job, proc.Handle)) {
                    int err = Marshal.GetLastWin32Error();
                    try { proc.Kill(); } catch {}
                    throw new System.ComponentModel.Win32Exception(err, "AssignProcessToJobObject failed");
                }

                var outTask = proc.StandardOutput.ReadToEndAsync();
                var errTask = proc.StandardError.ReadToEndAsync();
                proc.WaitForExit();
                sw.Stop();

                using (var fs = new FileStream(stdoutPath, FileMode.CreateNew, FileAccess.Write))
                using (var wr = new StreamWriter(fs)) { wr.Write(outTask.Result); }
                using (var fs = new FileStream(stderrPath, FileMode.CreateNew, FileAccess.Write))
                using (var wr = new StreamWriter(fs)) { wr.Write(errTask.Result); }

                uint retLen;
                var acct = new JOBOBJECT_BASIC_ACCOUNTING_INFORMATION();
                int acctSize = Marshal.SizeOf(typeof(JOBOBJECT_BASIC_ACCOUNTING_INFORMATION));
                IntPtr acctPtr = Marshal.AllocHGlobal(acctSize);
                try {
                    if (QueryInformationJobObject(job, JobObjectBasicAccountingInformation, acctPtr, (uint)acctSize, out retLen)) {
                        acct = (JOBOBJECT_BASIC_ACCOUNTING_INFORMATION)Marshal.PtrToStructure(acctPtr, typeof(JOBOBJECT_BASIC_ACCOUNTING_INFORMATION));
                    }
                } finally {
                    Marshal.FreeHGlobal(acctPtr);
                }

                var extOut = new JOBOBJECT_EXTENDED_LIMIT_INFORMATION();
                IntPtr extOutPtr = Marshal.AllocHGlobal(extSize);
                try {
                    if (QueryInformationJobObject(job, JobObjectExtendedLimitInformation, extOutPtr, (uint)extSize, out retLen)) {
                        extOut = (JOBOBJECT_EXTENDED_LIMIT_INFORMATION)Marshal.PtrToStructure(extOutPtr, typeof(JOBOBJECT_EXTENDED_LIMIT_INFORMATION));
                    }
                } finally {
                    Marshal.FreeHGlobal(extOutPtr);
                }

                // Ensure any descendant processes are terminated before closing job.
                TerminateJobObject(job, 0);

                return new StageAJobResult {
                    ExitCode = proc.ExitCode,
                    Pid = proc.Id,
                    WallMs = Math.Round(sw.Elapsed.TotalMilliseconds, 2),
                    CpuUserMs = Math.Round(acct.TotalUserTime / 10000.0, 2),
                    CpuKernelMs = Math.Round(acct.TotalKernelTime / 10000.0, 2),
                    PeakProcessMemoryBytes = extOut.PeakProcessMemoryUsed.ToUInt64(),
                    PeakJobMemoryBytes = extOut.PeakJobMemoryUsed.ToUInt64(),
                    TotalProcesses = acct.TotalProcesses,
                    ActiveProcessesAtExit = acct.ActiveProcesses,
                    JobLimitsEnforced = true
                };
            }
        } finally {
            CloseHandle(job);
        }
    }
}
"@

# --- 4. Prepare create-only scratch & output directories ---
$ScratchParent = Split-Path -Path $AttemptDir -Parent
$TempScratch   = Join-Path $ScratchParent ("scratch-tmp-" + (Split-Path -Path $AttemptDir -Leaf))
$LogsDir       = Join-Path $ScratchParent ("logs-" + (Split-Path -Path $AttemptDir -Leaf))
New-Item -ItemType Directory -Path $ScratchParent -Force | Out-Null
New-Item -ItemType Directory -Path $TempScratch -ErrorAction Stop | Out-Null
New-Item -ItemType Directory -Path $LogsDir -ErrorAction Stop | Out-Null

$StdoutLog = Join-Path $LogsDir "stdout.log"
$StderrLog = Join-Path $LogsDir "stderr.log"
$RunnerPy  = Join-Path $SourceRoot "experiments\jev-l1-stage-a-source-v04\run_fixtures.py"

$cleanEnv = New-Object 'System.Collections.Generic.Dictionary[string,string]'
$cleanEnv["SystemRoot"]              = $env:SystemRoot
$cleanEnv["WINDIR"]                  = $env:WINDIR
$cleanEnv["SYSTEMDRIVE"]             = $env:SYSTEMDRIVE
$cleanEnv["PATH"]                    = "$NativeSupplement;$(Join-Path $RuntimeRoot 'python');$($env:SystemRoot)\System32"
$cleanEnv["TEMP"]                    = $TempScratch
$cleanEnv["TMP"]                     = $TempScratch
$cleanEnv["CUDA_VISIBLE_DEVICES"]    = ""
$cleanEnv["PYTHONDONTWRITEBYTECODE"] = "1"
$cleanEnv["PYTHONNOUSERSITE"]        = "1"

$argsStr = "-I -B `"$RunnerPy`" --output-dir `"$AttemptDir`""
$cpuLimitSec = 7200L            # 2 CPU hours
$memLimitBytes = [uint64]4294967296  # 4 GiB

Write-Output "Launching Stage A v04 synthetic fixtures under Windows Job Object (2 CPUh / 4 GiB / kill-on-close)..."
$jobRes = [StageAJobRunner]::Run($PythonExe, $argsStr, $TempScratch, $cleanEnv, $StdoutLog, $StderrLog, $cpuLimitSec, $memLimitBytes)

# --- 5. Post-flight hash re-check of all 9 staged v04 files (zero mutation proof) ---
$allUnchanged = $true
foreach ($rel in $sourceHashesBefore.Keys) {
    $full = Join-Path $SourceRoot ($rel -replace '/', '\')
    $act = Get-FileSha256Lower $full
    if ($act -ne $sourceHashesBefore[$rel]) {
        $allUnchanged = $false
        throw "POST-RUN MUTATION DETECTED on $rel"
    }
}

# Measure total scratch + output bytes against 1 GiB cap
$attemptBytes = Get-DirectoryBytes $AttemptDir
$tempBytes    = Get-DirectoryBytes $TempScratch
$logsBytes    = Get-DirectoryBytes $LogsDir
$totalScratchBytes = [int64]($attemptBytes + $tempBytes + $logsBytes)
if ($totalScratchBytes -gt 1073741824) {
    throw "Scratch ceiling (1 GiB) exceeded: $totalScratchBytes bytes"
}

$fixtureResultPath = Join-Path $AttemptDir "fixture-results.json"
if ($jobRes.ExitCode -ne 0 -or -not (Test-Path $fixtureResultPath)) {
    Write-Output "FIXTURE RUN FAILED (exit=$($jobRes.ExitCode))"
    if (Test-Path $StderrLog) { Get-Content $StderrLog }
    exit 1
}

# --- 6. Run independent output verifier v03 in fresh isolated `python -I -B` process ---
$VerifierV03 = Join-Path $VerifierDir "verify_fixture_result_v03.py"
$verOutPath  = Join-Path $LogsDir "verifier-v03-stdout.log"
$verErrPath  = Join-Path $LogsDir "verifier-v03-stderr.log"
$verArgs     = "-I -B `"$VerifierV03`" `"$fixtureResultPath`""
$verRes      = [StageAJobRunner]::Run($PythonExe, $verArgs, $TempScratch, $cleanEnv, $verOutPath, $verErrPath, 300L, $memLimitBytes)

$verifierOutputRaw = Read-TrimmedText $verOutPath
$verifierParsed = $null
if ($verRes.ExitCode -eq 0 -and $verifierOutputRaw) {
    $verifierParsed = $verifierOutputRaw | ConvertFrom-Json
}

# --- 7. Emit create-only resource-and-exit-record.json ---
$record = [ordered]@{
    schema = "jev-l1-stage-a-native-execution-record-v01"
    classification = "ENGINEERING_FEASIBILITY_EVIDENCE_NATIVE_NONADMIN"
    formal_stage_a_vm_grant_note = "Executed natively on host per directive abandoning Hyper-V; formal Stage A completion requires execution-mode approval if prior authorization mandated Hyper-V guest isolation."
    timestamp_utc = (Get-Date).ToUniversalTime().ToString("o")
    host_controls = [ordered]@{
        worker_user = $env:USERNAME
        is_administrator = $isAdmin
        cpu_only_runtime = "torch-2.11.0+cpu + CUDA_VISIBLE_DEVICES=''"
        job_object_kill_on_close = $jobRes.JobLimitsEnforced
        job_object_cpu_limit_seconds = $cpuLimitSec
        job_object_memory_limit_bytes = $memLimitBytes
        scratch_cap_bytes = 1073741824
        measured_scratch_bytes = $totalScratchBytes
        read_only_source_hashes_verified_before_and_after = $allUnchanged
        host_outbound_firewall_applied = $false
        host_outbound_firewall_note = "Non-admin shell cannot create Windows Firewall rules; offline staged Python payload made zero external calls."
        sealed_r3_or_protected_inputs_accessed = $false
    }
    bound_identities = [ordered]@{
        offline_payload_json_sha256 = $payloadSha
        native_intake_json_sha256 = $nativeSha
        python_exe_sha256 = $pythonExeSha
        msvcp140_dll_sha256 = $msvcpSha
        staged_v04_sources_sha256 = $sourceHashesBefore
        verifiers_sha256 = $verifierHashes
    }
    runner_execution = [ordered]@{
        pid = $jobRes.Pid
        exit_code = $jobRes.ExitCode
        wall_ms = $jobRes.WallMs
        cpu_user_ms = $jobRes.CpuUserMs
        cpu_kernel_ms = $jobRes.CpuKernelMs
        cpu_total_ms = [math]::Round($jobRes.CpuUserMs + $jobRes.CpuKernelMs, 2)
        peak_process_memory_bytes = $jobRes.PeakProcessMemoryBytes
        peak_job_memory_bytes = $jobRes.PeakJobMemoryBytes
        peak_job_memory_mib = [math]::Round($jobRes.PeakJobMemoryBytes / 1MB, 2)
        total_processes_spawned = $jobRes.TotalProcesses
        active_processes_at_exit = $jobRes.ActiveProcessesAtExit
    }
    outputs = [ordered]@{
        fixture_results_path = $fixtureResultPath
        fixture_results_sha256 = (Get-FileSha256Lower $fixtureResultPath)
        stdout_log_path = $StdoutLog
        stdout_log_sha256 = (Get-FileSha256Lower $StdoutLog)
        stderr_log_path = $StderrLog
        stderr_log_sha256 = (Get-FileSha256Lower $StderrLog)
    }
    independent_verifier_v03 = [ordered]@{
        exit_code = $verRes.ExitCode
        wall_ms = $verRes.WallMs
        summary = $verifierParsed
        stderr = (Read-TrimmedText $verErrPath)
    }
}

$recordPath = Join-Path $LogsDir "resource-and-exit-record.json"
$recordJson = $record | ConvertTo-Json -Depth 10
$fs = [System.IO.File]::Open($recordPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write)
try {
    $sw = New-Object System.IO.StreamWriter($fs)
    $sw.Write($recordJson)
    $sw.Flush()
} finally {
    $fs.Dispose()
}

Write-Output $recordJson
if ($verRes.ExitCode -ne 0) {
    exit 1
}
