# Runs measurement cells, one process per cell, and records each cell's peak working set.
#
# Example:
#   powershell -NoProfile -File scripts\run-cells.ps1 -RunId pu02-baseline -Policies P0 `
#     -Passes timing,verify -Extra @('--dels','0.3')
#
# Outputs (under ..\receipts\raw\):
#   <RunId>-records.jsonl   one JSON line per cell pass, written by the harness
#   <RunId>-peak.jsonl      one line per process: exit code and peak working set in bytes

param(
    [Parameter(Mandatory = $true)][string]$RunId,
    [string[]]$Policies = @('P0'),
    [string[]]$Workloads = @('W0', 'W1', 'W2', 'W3', 'W4', 'W5'),
    [int[]]$Bases = @(50000, 200000),
    [int[]]$Seeds = @(1, 2, 3),
    [string[]]$Passes = @('timing', 'verify'),
    [string[]]$Extra = @(),
    [string]$LifecycleOut = ''
)

# With powershell -File, a comma list arrives as one string. Split every list parameter.
$Policies = @($Policies | ForEach-Object { $_ -split ',' } | Where-Object { $_ -ne '' })
$Workloads = @($Workloads | ForEach-Object { $_ -split ',' } | Where-Object { $_ -ne '' })
$Bases = @($Bases | ForEach-Object { "$_" -split ',' } | Where-Object { $_ -ne '' } | ForEach-Object { [int]$_ })
$Seeds = @($Seeds | ForEach-Object { "$_" -split ',' } | Where-Object { $_ -ne '' } | ForEach-Object { [int]$_ })
$Passes = @($Passes | ForEach-Object { $_ -split ',' } | Where-Object { $_ -ne '' })
$Extra = @($Extra | ForEach-Object { $_ -split ',' } | Where-Object { $_ -ne '' })

$ErrorActionPreference = 'Stop'
$harness = Resolve-Path (Join-Path $PSScriptRoot '..')
$exe = Join-Path $harness 'target\release\pulse-harness.exe'
$rawDir = Join-Path $harness '..\receipts\raw'
New-Item -ItemType Directory -Force -Path $rawDir | Out-Null
$records = Join-Path $rawDir "$RunId-records.jsonl"
$peakFile = Join-Path $rawDir "$RunId-peak.jsonl"
if (Test-Path $records) { Remove-Item $records }
if (Test-Path $peakFile) { Remove-Item $peakFile }
if ($LifecycleOut -ne '' -and (Test-Path $LifecycleOut)) { Remove-Item $LifecycleOut }

$count = 0
foreach ($policy in $Policies) {
  foreach ($workload in $Workloads) {
    foreach ($base in $Bases) {
      foreach ($seed in $Seeds) {
        foreach ($pass in $Passes) {
          $argList = @('cell', '--policy', $policy, '--workload', $workload,
                       '--base', "$base", '--seed', "$seed", '--pass', $pass,
                       '--out', ('"' + $records + '"')) + $Extra
          # Start-Process -Wait does not leave PeakWorkingSet64 readable after exit. Reading it
          # on a refreshed Process object while the cell runs does: the value is the kernel's
          # peak-so-far at the last sample, and the post-exit read returns the same number.
          if ($pass -eq 'verify' -and $LifecycleOut -ne '') {
            $argList = $argList + @('--lifecycle-out', ('"' + $LifecycleOut + '"'))
          }
          $psi = New-Object System.Diagnostics.ProcessStartInfo
          $psi.FileName = $exe
          $psi.Arguments = ($argList -join ' ')
          $psi.UseShellExecute = $false
          $proc = [System.Diagnostics.Process]::Start($psi)
          # Peak is the maximum of the kernel peak-so-far read at each 10 ms sample.
          $peak = [long]0
          while (-not $proc.HasExited) {
            try {
              $proc.Refresh()
              $sample = [long]$proc.PeakWorkingSet64
              if ($sample -gt $peak) { $peak = $sample }
            } catch { }
            Start-Sleep -Milliseconds 10
          }
          $proc.WaitForExit()
          $line = '{"run":"' + $RunId + '","policy":"' + $policy + '","workload":"' + $workload +
                  '","base":' + $base + ',"seed":' + $seed + ',"pass":"' + $pass +
                  '","exit_code":' + $proc.ExitCode + ',"peak_working_set_bytes":' + $peak + '}'
          Add-Content -Path $peakFile -Value $line -Encoding utf8
          if ($proc.ExitCode -ne 0) { throw "cell failed: $policy $workload $base $seed $pass (exit $($proc.ExitCode))" }
          $count++
        }
      }
    }
  }
}
Write-Output "cells run: $count -> $records"
