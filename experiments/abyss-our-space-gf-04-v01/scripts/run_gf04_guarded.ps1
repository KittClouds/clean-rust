param(
    [string]$Workspace = (Split-Path -Parent $PSScriptRoot),
    [string]$TargetDir = 'D:\abyss-gf04-target-20261212',
    [long]$MemoryGuardBytes = 268435456
)
$ErrorActionPreference = 'Stop'
$Exe = Join-Path $TargetDir 'release\abyss-gf04-lab.exe'
$OutDir = Join-Path $Workspace 'results\gf04-v03'
$ResourcePath = Join-Path $Workspace 'results\GF04-GUARDED-RUN-RESOURCE-V03.json'
if (-not (Test-Path -LiteralPath $Exe)) { throw "Release executable is missing: $Exe" }
if (Test-Path -LiteralPath $OutDir) { throw "Refusing to overwrite existing run output: $OutDir" }
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

$startInfo = [System.Diagnostics.ProcessStartInfo]::new()
$startInfo.FileName = $Exe
$startInfo.UseShellExecute = $false
$startInfo.RedirectStandardOutput = $true
$startInfo.RedirectStandardError = $true
$startInfo.CreateNoWindow = $true
$startInfo.ArgumentList.Add($Workspace)
$startInfo.ArgumentList.Add($OutDir)
$process = [System.Diagnostics.Process]::new()
$process.StartInfo = $startInfo
$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
if (-not $process.Start()) { throw 'GF-04 executable did not start.' }
$stdoutTask = $process.StandardOutput.ReadToEndAsync()
$stderrTask = $process.StandardError.ReadToEndAsync()
$peakObserved = [long]0
$exceeded = $false
while (-not $process.HasExited) {
    $process.Refresh()
    $peakObserved = [Math]::Max($peakObserved, [long]$process.PeakWorkingSet64)
    if ($peakObserved -gt $MemoryGuardBytes) {
        $exceeded = $true
        $process.Kill($true)
        break
    }
    Start-Sleep -Milliseconds 100
}
$process.WaitForExit()
$stopwatch.Stop()
$peakObserved = [Math]::Max($peakObserved, [long]$process.PeakWorkingSet64)
$stdout = $stdoutTask.GetAwaiter().GetResult()
$stderr = $stderrTask.GetAwaiter().GetResult()
[System.IO.File]::WriteAllText((Join-Path $OutDir 'GF04-EXPEDITION-STDOUT-V01.txt'), $stdout, [System.Text.UTF8Encoding]::new($false))
[System.IO.File]::WriteAllText((Join-Path $OutDir 'GF04-EXPEDITION-STDERR-V01.txt'), $stderr, [System.Text.UTF8Encoding]::new($false))
$record = [ordered]@{
    schema = 'abyss.gf04.guarded-resource-receipt.v1'
    executable = $Exe
    target_drive = 'D:'
    G_drive_used = $false
    memory_guard_bytes = $MemoryGuardBytes
    peak_working_set_bytes = $peakObserved
    process_peak_paged_memory_bytes = [long]$process.PeakPagedMemorySize64
    process_peak_virtual_memory_bytes = [long]$process.PeakVirtualMemorySize64
    process_cpu_ms = [long]$process.TotalProcessorTime.TotalMilliseconds
    elapsed_wall_ms = $stopwatch.ElapsedMilliseconds
    exit_code = $process.ExitCode
    guard_exceeded = $exceeded -or $peakObserved -gt $MemoryGuardBytes
    output_bytes = ((Get-ChildItem -LiteralPath $OutDir -File -Recurse | Measure-Object -Property Length -Sum).Sum)
    page_faults_and_physical_mmap_reads = 'not exposed by this process sampler; logical bytes and mapped-page footprint are reported separately'
}
$record | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $ResourcePath -Encoding utf8NoBOM
if ($record.guard_exceeded) { throw "GF-04 process crossed the $MemoryGuardBytes-byte working-set guard; see $ResourcePath" }
if ($process.ExitCode -ne 0) { throw "GF-04 executable failed with exit code $($process.ExitCode); see $ResourcePath" }
Write-Output (Get-Content -LiteralPath $ResourcePath -Raw)
