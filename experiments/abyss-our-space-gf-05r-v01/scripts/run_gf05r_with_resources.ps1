param(
  [string]$Root = 'C:\code land\clean-rust\experiments\abyss-our-space-gf-05r-v01',
  [string]$Binary = 'D:\abyss-gf05r-target-20261212\release\gf05r-runner.exe',
  [string]$Target = 'D:\abyss-gf05r-target-20261212'
)
$ErrorActionPreference = 'Stop'
$out = Join-Path $Root 'results\GF05R-RUNTIME-RESOURCE-RECEIPT-V01.json'
$stdout = Join-Path $Root 'results\GF05R-RUNNER-STDOUT-V02.log'
$stderr = Join-Path $Root 'results\GF05R-RUNNER-STDERR-V02.log'
$startUtc = [DateTime]::UtcNow
$diskBefore = Get-PSDrive D,G | ForEach-Object { [ordered]@{ drive=$_.Name; free_bytes=[int64]$_.Free; used_bytes=[int64]$_.Used } }
$targetBefore = if(Test-Path -LiteralPath $Target){ (Get-ChildItem -LiteralPath $Target -File -Recurse | Measure-Object Length -Sum).Sum } else { 0 }
$quotedRoot = '"' + $Root + '"'
$p = Start-Process -FilePath $Binary -ArgumentList $quotedRoot -PassThru -WindowStyle Hidden -RedirectStandardOutput $stdout -RedirectStandardError $stderr
$samples = [System.Collections.Generic.List[object]]::new()
while(-not $p.HasExited){
  try {
    $g = Get-Process -Id $p.Id -ErrorAction Stop
    $samples.Add([ordered]@{ elapsed_ms=[int64](([DateTime]::UtcNow-$startUtc).TotalMilliseconds); working_set_bytes=[int64]$g.WorkingSet64; private_bytes=[int64]$g.PrivateMemorySize64; cpu_seconds=[double]$g.CPU })
  } catch {}
  Start-Sleep -Milliseconds 25
  $p.Refresh()
}
$p.WaitForExit()
$p.Refresh()
$endUtc = [DateTime]::UtcNow
$peakWs = 0L; $peakPrivate = 0L
foreach($s in $samples){ if($s.working_set_bytes -gt $peakWs){$peakWs=$s.working_set_bytes};if($s.private_bytes -gt $peakPrivate){$peakPrivate=$s.private_bytes} }
$targetAfter = (Get-ChildItem -LiteralPath $Target -File -Recurse | Measure-Object Length -Sum).Sum
$diskAfter = Get-PSDrive D,G | ForEach-Object { [ordered]@{ drive=$_.Name; free_bytes=[int64]$_.Free; used_bytes=[int64]$_.Used } }
$resource = [ordered]@{
  schema='gf05r.runtime-resource-receipt.v1'; run_id='gf05r-continuity-reckoning-v01-a002';
  process_id=$p.Id; exit_code=$p.ExitCode; start_utc=$startUtc.ToString('o'); end_utc=$endUtc.ToString('o');
  wall_ms=[int64](($endUtc-$startUtc).TotalMilliseconds); sampled_peak_working_set_bytes=$peakWs; sampled_peak_private_bytes=$peakPrivate;
  process_cpu_seconds=$p.CPU; sample_interval_ms=25; samples=$samples.Count;
  target_directory=$Target; target_bytes_before=[int64]$targetBefore; target_bytes_after=[int64]$targetAfter;
  target_compile_location='D:'; untouched_reserved_drive='G:';
  drive_free_before=$diskBefore; drive_free_after=$diskAfter;
  process_tree_note='Runner process only; short-lived lifecycle child processes are not included in sampled peak memory.';
  io_note='PowerShell process counters; no device-level physical IO or cold-cache measurement.'
}
$resource | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $out -Encoding utf8
Get-Content -LiteralPath $stdout
if($p.ExitCode -ne 0){ Get-Content -LiteralPath $stderr; exit $p.ExitCode }
Get-Item -LiteralPath $out | Select-Object FullName,Length
