$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public sealed class ReplayJob : IDisposable {
  [StructLayout(LayoutKind.Sequential)] struct IoCounters {
    public UInt64 ReadOperationCount, WriteOperationCount, OtherOperationCount;
    public UInt64 ReadTransferCount, WriteTransferCount, OtherTransferCount;
  }
  [StructLayout(LayoutKind.Sequential)] struct BasicLimit {
    public Int64 PerProcessUserTimeLimit, PerJobUserTimeLimit;
    public UInt32 LimitFlags;
    public UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize;
    public UInt32 ActiveProcessLimit;
    public UIntPtr Affinity;
    public UInt32 PriorityClass, SchedulingClass;
  }
  [StructLayout(LayoutKind.Sequential)] struct ExtendedLimit {
    public BasicLimit BasicLimitInformation;
    public IoCounters IoInfo;
    public UIntPtr ProcessMemoryLimit, JobMemoryLimit;
    public UIntPtr PeakProcessMemoryUsed, PeakJobMemoryUsed;
  }
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  static extern IntPtr CreateJobObjectW(IntPtr attrs, string name);
  [DllImport("kernel32.dll", SetLastError=true)]
  static extern bool SetInformationJobObject(IntPtr job, Int32 infoClass, IntPtr info, UInt32 length);
  [DllImport("kernel32.dll", SetLastError=true)]
  static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
  [DllImport("kernel32.dll", SetLastError=true)]
  static extern bool CloseHandle(IntPtr handle);
  IntPtr handle;
  public ReplayJob(UInt64 memoryLimitBytes, Int64 cpuLimit100ns) {
    handle = CreateJobObjectW(IntPtr.Zero, null);
    if (handle == IntPtr.Zero) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), "CreateJobObjectW");
    var x = new ExtendedLimit();
    x.BasicLimitInformation.PerJobUserTimeLimit = cpuLimit100ns;
    x.BasicLimitInformation.LimitFlags = 0x00000004 | 0x00000008 | 0x00000100 | 0x00000200 | 0x00002000;
    x.BasicLimitInformation.ActiveProcessLimit = 2;
    x.ProcessMemoryLimit = new UIntPtr(memoryLimitBytes);
    x.JobMemoryLimit = new UIntPtr(memoryLimitBytes);
    IntPtr p = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(ExtendedLimit)));
    try {
      Marshal.StructureToPtr(x, p, false);
      if (!SetInformationJobObject(handle, 9, p, (UInt32)Marshal.SizeOf(typeof(ExtendedLimit))))
        throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), "SetInformationJobObject");
    } catch { Dispose(); throw; }
    finally { Marshal.FreeHGlobal(p); }
  }
  public void Assign(IntPtr processHandle) {
    if (!AssignProcessToJobObject(handle, processHandle))
      throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), "AssignProcessToJobObject");
  }
  public void Dispose() {
    if (handle != IntPtr.Zero) { CloseHandle(handle); handle = IntPtr.Zero; }
  }
}
"@

$workspace = 'C:\code land\clean-rust\experiments\abyss-chiasma-bci-02-receipt-calculus-v01'
$archive = 'D:\1Download\CHIASMA-BCI02-passes-II-V-replay-v01.zip'
$archiveCopy = Join-Path $workspace 'sources\original\CHIASMA-BCI02-passes-II-V-replay-v01.zip'
$replay = Join-Path $workspace 'replay\II-V-REPLAY-A003'
$frozen = Join-Path $replay 'frozen-extraction'
$expected = Join-Path $replay 'expected'
$run = Join-Path $replay 'run'
$logs = Join-Path $replay 'logs'
$results = Join-Path $workspace 'results'
$python = 'C:\Users\shuga\AppData\Local\Programs\Python\Python313\python.exe'
$archiveSha = '47f3d5250a847a14c27b182202920ba18136dbd6892dd28a258dad140db004fb'
$archiveBytes = 20405L
$memoryLimit = [UInt64](2GB)
$cpuLimitSeconds = 1799
$wallLimitSeconds = 3599
$memoryFloor = [UInt64](6GB)
$steps = @(
  @{name='evidence_memory';file='chiasma_bci02_evidence_memory.py';result='chiasma_bci02_evidence_memory_results.json';depends=@()},
  @{name='receipt_algebra';file='chiasma_bci02_receipt_algebra.py';result='chiasma_bci02_receipt_algebra_results.json';depends=@()},
  @{name='geometric_restoration';file='chiasma_bci02_geometric_restoration.py';result='chiasma_bci02_geometric_restoration_results.json';depends=@()},
  @{name='numerical_bloodstream';file='chiasma_bci02_numerical_bloodstream.py';result='chiasma_bci02_numerical_bloodstream_results.json';depends=@()},
  @{name='continuity_ledger';file='chiasma_bci02_continuity_ledger.py';result='chiasma_bci02_continuity_ledger_results.json';depends=@('receipt_algebra','numerical_bloodstream')}
)
$manifest = Get-Content -Raw -LiteralPath (Join-Path $frozen 'MANIFEST.json') | ConvertFrom-Json
$entries = @($manifest.files)
if ($entries.Count -ne 10) { throw "Manifest entry count mismatch: $($entries.Count)" }
$manifestBytes = (Get-Item -LiteralPath (Join-Path $frozen 'MANIFEST.json')).Length
$manifestHash = (Get-FileHash -LiteralPath (Join-Path $frozen 'MANIFEST.json') -Algorithm SHA256).Hash.ToLowerInvariant()
if ($manifestBytes -ne 2090 -or $manifestHash -ne 'bf6223c60086b2f832f64de7f5f4778bf7ed0d9e6b8750dca068fd9e7fea8bd3') { throw 'Pinned manifest identity mismatch.' }
foreach ($path in @($archive, $archiveCopy)) {
  $item = Get-Item -LiteralPath $path
  $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($item.Length -ne $archiveBytes -or $hash -ne $archiveSha) { throw "Archive identity mismatch: $path" }
}
$verifiedMembers = @()
foreach ($entry in $entries) {
  $name = [string]$entry.name
  if ([IO.Path]::IsPathRooted($name) -or $name.Contains('..') -or $name.Contains('\') -or $name.Contains('/')) { throw "Unsafe archive member path: $name" }
  $memberPath = Join-Path $frozen $name
  if (-not (Test-Path -LiteralPath $memberPath -PathType Leaf)) { throw "Missing frozen member: $memberPath" }
  $actualHash = (Get-FileHash -LiteralPath $memberPath -Algorithm SHA256).Hash.ToLowerInvariant()
  $actualBytes = (Get-Item -LiteralPath $memberPath).Length
  if ($actualHash -ne ([string]$entry.sha256).ToLowerInvariant() -or $actualBytes -ne [long]$entry.bytes) { throw "Frozen manifest mismatch: $memberPath" }
  if ($name -like '*_results.json') {
    $expectedPath = Join-Path $expected $name
    if (-not (Test-Path -LiteralPath $expectedPath -PathType Leaf)) { throw "Missing separate expected result: $expectedPath" }
    $expectedHash = (Get-FileHash -LiteralPath $expectedPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $expectedBytes = (Get-Item -LiteralPath $expectedPath).Length
    if ($expectedHash -ne ([string]$entry.sha256).ToLowerInvariant() -or $expectedBytes -ne [long]$entry.bytes) { throw "Expected-result manifest mismatch: $expectedPath" }
  }
  $verifiedMembers += $name
}
$scriptNames = @($steps | ForEach-Object file)
$expectedNames = @($entries | Where-Object { $_.name -like '*.py' } | ForEach-Object { $_.name })
if (@(Compare-Object ($scriptNames | Sort-Object) ($expectedNames | Sort-Object)).Count -ne 0) { throw 'Replay script set differs from manifest.' }
$actualFrozenNames = @(Get-ChildItem -LiteralPath $frozen -File | ForEach-Object Name | Sort-Object)
$pinnedFrozenNames = @(@($entries | ForEach-Object name) + 'MANIFEST.json' | Sort-Object)
if (@(Compare-Object $actualFrozenNames $pinnedFrozenNames).Count -ne 0) { throw 'Frozen extraction has missing or unexpected members.' }
foreach ($step in $steps) {
  $frozenScript = Join-Path $frozen $step.file
  $runScript = Join-Path $run $step.file
  $frozenHash = (Get-FileHash -LiteralPath $frozenScript -Algorithm SHA256).Hash
  $runHash = (Get-FileHash -LiteralPath $runScript -Algorithm SHA256).Hash
  if ($frozenHash -ne $runHash) { throw "Run copy differs from frozen source: $($step.file)" }
  if (Test-Path -LiteralPath (Join-Path $run $step.result)) { throw "Refusing to overwrite prior replay output: $($step.result)" }
}
foreach ($step in $steps) {
  foreach ($leaf in @("$($step.name).stdout.txt", "$($step.name).stderr.txt")) {
    if (Test-Path -LiteralPath (Join-Path $logs $leaf)) { throw "Refusing to overwrite prior log: $leaf" }
  }
}
$os = Get-CimInstance -ClassName Win32_OperatingSystem
$freeRam = [UInt64]$os.FreePhysicalMemory * 1KB
$dFree = [UInt64]([IO.DriveInfo]::new('D:\').AvailableFreeSpace)
$admission = [ordered]@{
  status='ADMITTED_FOR_ISOLATED_REPLAY'
  archive_sha256=$archiveSha
  archive_bytes=$archiveBytes
  archive_source=$archive
  preserved_archive_copy=$archiveCopy
  manifest_sha256=(Get-FileHash -LiteralPath (Join-Path $frozen 'MANIFEST.json') -Algorithm SHA256).Hash.ToLowerInvariant()
  manifest_entry_count=$entries.Count
  manifest_members_verified=$verifiedMembers.Count
  extracted_members_verified=$true
  run_scripts_match_frozen_sources=$true
  expected_outputs_are_separate_and_hash_verified=$true
  free_ram_bytes_at_admission=$freeRam
  required_free_ram_floor_bytes=$memoryFloor
  d_free_bytes_at_admission=$dFree
  g_drive_touched=$false
  python_executable=$python
  python_version=( & $python --version 2>&1 | Out-String ).Trim()
  invocation='python -B -S -c <assert sys.flags.optimize == 0; exec frozen run copy>'
  optimization_disabled=$false
  job_object_limits=@{job_and_process_commit_bytes=$memoryLimit; monitored_working_set_bytes=$memoryLimit; active_processes=2; aggregate_user_cpu_seconds=$cpuLimitSeconds; aggregate_wall_seconds=$wallLimitSeconds; kill_on_job_close=$true}
  execution_order=@($steps | ForEach-Object name)
  timestamp_utc=[DateTime]::UtcNow.ToString('o')
}
if ($freeRam -lt $memoryFloor) { throw "Available RAM below admission floor: $freeRam" }
if ($dFree -lt 4GB) { throw "D: free space below 4 GiB threshold: $dFree" }
$admission.optimization_disabled = $true
$admissionPath = Join-Path $results 'BCI02-REPLAY-ADMISSION-A003.json'
if (Test-Path -LiteralPath $admissionPath) { throw "Refusing to overwrite $admissionPath" }
[IO.File]::WriteAllText($admissionPath, (($admission | ConvertTo-Json -Depth 12) + [Environment]::NewLine), [Text.UTF8Encoding]::new($false))

$job = [ReplayJob]::new($memoryLimit, [Int64]($cpuLimitSeconds * 10000000))
$records = [Collections.Generic.List[object]]::new()
$campaignWall = [Diagnostics.Stopwatch]::StartNew()
$campaignCpu = 0.0
$failed = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
$guardFailure = $null
try {
  foreach ($step in $steps) {
    if (@($step.depends | Where-Object { $failed.Contains($_) }).Count -gt 0) {
      $records.Add([ordered]@{name=$step.name;status='SKIPPED_DEPENDENCY_FAILURE';dependencies=$step.depends})
      $failed.Add($step.name) | Out-Null
      continue
    }
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $freeRam = [UInt64]$os.FreePhysicalMemory * 1KB
    $dFree = [UInt64]([IO.DriveInfo]::new('D:\').AvailableFreeSpace)
    if ($freeRam -lt $memoryFloor) { $guardFailure = "RAM_FLOOR_BREACH_BEFORE_$($step.name)"; break }
    if ($dFree -lt 4GB) { $guardFailure = "D_DRIVE_FLOOR_BREACH_BEFORE_$($step.name)"; break }

    $scriptPath = Join-Path $run $step.file
    $stdoutPath = Join-Path $logs "$($step.name).stdout.txt"
    $stderrPath = Join-Path $logs "$($step.name).stderr.txt"
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $python
    $pyCode = "import sys; assert sys.flags.optimize == 0; p=sys.argv[1]; sys.argv=[p]; exec(compile(open(p, 'rb').read(),p,'exec'),{'__name__':'__main__','__file__':p})"
    $psi.Arguments = '-B -S -c "' + $pyCode + '" "' + $scriptPath + '"'
    $psi.WorkingDirectory = $run
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables.Remove('PYTHONOPTIMIZE')
    $psi.EnvironmentVariables.Remove('PYTHONPATH')
    $psi.EnvironmentVariables.Remove('PYTHONHOME')
    $psi.EnvironmentVariables['PYTHONDONTWRITEBYTECODE'] = '1'
    $psi.EnvironmentVariables['PYTHONNOUSERSITE'] = '1'
    $proc = [Diagnostics.Process]::Start($psi)
    try { $job.Assign($proc.Handle) } catch { $proc.Kill(); throw }
    $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
    $stderrTask = $proc.StandardError.ReadToEndAsync()
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $peakWorkingSet = [Int64]0
    $peakThreads = 0
    $maxFreeRam = $freeRam
    $maxSingleCpu = 0.0
    $violation = $null
    while (-not $proc.HasExited) {
      $proc.Refresh()
      $ws = [Int64]$proc.WorkingSet64
      if ($ws -gt $peakWorkingSet) { $peakWorkingSet = $ws }
      $threadCount = $proc.Threads.Count
      if ($threadCount -gt $peakThreads) { $peakThreads = $threadCount }
      $cpu = $proc.TotalProcessorTime.TotalSeconds
      if ($cpu -gt $maxSingleCpu) { $maxSingleCpu = $cpu }
      if ($peakWorkingSet -gt $memoryLimit) { $violation = 'WORKING_SET_LIMIT'; break }
      if ($threadCount -gt 2) { $violation = 'THREAD_LIMIT'; break }
      if (($campaignCpu + $cpu) -gt $cpuLimitSeconds) { $violation = 'AGGREGATE_CPU_LIMIT'; break }
      if ($campaignWall.Elapsed.TotalSeconds -gt $wallLimitSeconds) { $violation = 'AGGREGATE_WALL_LIMIT'; break }
      $os = Get-CimInstance -ClassName Win32_OperatingSystem
      $freeNow = [UInt64]$os.FreePhysicalMemory * 1KB
      if ($freeNow -lt $memoryFloor) { $violation = 'RAM_FLOOR_BREACH'; break }
      if ($freeNow -lt $maxFreeRam) { $maxFreeRam = $freeNow }
      Start-Sleep -Milliseconds 100
    }
    if ($violation) {
      try { $proc.Kill() } catch {}
      $guardFailure = "$($step.name):$violation"
    }
    $proc.WaitForExit()
    $watch.Stop()
    $proc.Refresh()
    $finalCpu = $proc.TotalProcessorTime.TotalSeconds
    if ($finalCpu -gt $maxSingleCpu) { $maxSingleCpu = $finalCpu }
    $campaignCpu += $finalCpu
    $stdout = $stdoutTask.GetAwaiter().GetResult()
    $stderr = $stderrTask.GetAwaiter().GetResult()
    [IO.File]::WriteAllText($stdoutPath, $stdout, [Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText($stderrPath, $stderr, [Text.UTF8Encoding]::new($false))
    $exitCode = $proc.ExitCode
    $status = if ($guardFailure) { 'STOPPED_RESOURCE_GUARD' } elseif ($exitCode -eq 0) { 'PASS' } else { 'FAILED' }
    $record = [ordered]@{name=$step.name;status=$status;exit_code=$exitCode;assertions_enabled=$true;wall_seconds=[Math]::Round($watch.Elapsed.TotalSeconds,6);process_cpu_seconds=[Math]::Round($finalCpu,6);peak_working_set_bytes=$peakWorkingSet;peak_thread_count=$peakThreads;minimum_observed_free_ram_bytes=$maxFreeRam;stdout=$stdoutPath;stderr=$stderrPath;generated_result=(Join-Path $run $step.result)}
    $records.Add($record)
    if ($exitCode -ne 0 -or $guardFailure) { $failed.Add($step.name) | Out-Null }
    $proc.Dispose()
    if ($guardFailure) { break }
  }
} finally {
  $campaignWall.Stop()
  $job.Dispose()
}
$receipt = [ordered]@{
  status=if ($guardFailure) {'STOPPED_RESOURCE_GUARD'} elseif ($failed.Count -eq 0) {'ALL_REPLAYS_COMPLETED'} else {'REPLAY_FAILURE_RECORDED'}
  archive_sha256=$archiveSha
  archive_bytes=$archiveBytes
  admission_receipt=$admissionPath
  manifest_entry_count=$entries.Count
  verified_member_count=$verifiedMembers.Count
  execution_order=@($steps | ForEach-Object name)
  assertion_mode='Python optimization level 0 asserted in launcher; source assertions executed'
  resource_ceiling=@{job_process_and_job_commit_bytes=$memoryLimit;monitored_process_working_set_bytes=$memoryLimit;active_process_limit=2;thread_limit=2;aggregate_user_cpu_seconds=$cpuLimitSeconds;aggregate_wall_seconds=$wallLimitSeconds;minimum_free_ram_bytes=$memoryFloor}
  aggregate_process_cpu_seconds=[Math]::Round($campaignCpu,6)
  aggregate_wall_seconds=[Math]::Round($campaignWall.Elapsed.TotalSeconds,6)
  guard_failure=$guardFailure
  results=@($records)
  pass_i_disposition='PASS_I_EXECUTABLE_REPLAY_DEFERRED__ORIGINAL_EVIDENCE_UNAVAILABLE'
  timestamp_utc=[DateTime]::UtcNow.ToString('o')
}
$receiptPath = Join-Path $results 'BCI02-II-V-REPLAY-EXECUTION-A003.json'
if (Test-Path -LiteralPath $receiptPath) { throw "Refusing to overwrite $receiptPath" }
[IO.File]::WriteAllText($receiptPath, (($receipt | ConvertTo-Json -Depth 20) + [Environment]::NewLine), [Text.UTF8Encoding]::new($false))
$receipt | ConvertTo-Json -Depth 20
