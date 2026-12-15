$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$start=[Diagnostics.Stopwatch]::GetTimestamp()
$root=$PSScriptRoot
$run=Join-Path $root 'verification-run-r2'
if(Test-Path $run){throw 'Verification attempt already exists'}
[IO.Directory]::CreateDirectory($run)|Out-Null
function Hash($p){(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
$res=@{schema='BCI02-FREEZE-VERIFICATION-ADMISSION';cpu_limit_seconds=8;wall_limit_seconds=45;source_sha256=(Hash (Join-Path $root 'Verify-Freeze-R1.ps1'));runner_sha256=(Hash $PSCommandPath);native_sha256=(Hash (Join-Path $root 'RecoveryNative-ExitRace.cs'))}
[IO.File]::WriteAllText((Join-Path $run 'reservation.json'),($res|ConvertTo-Json))
Add-Type -Path (Join-Path $root 'RecoveryNative-ExitRace.cs')
$j=[RecoveryJournal]::new((Join-Path $run 'journal.jsonl'))
try{
 $j.Write('prelaunch_identity',($res|ConvertTo-Json -Compress))
 for($i=0;$i -lt 5;$i++){
  $a=[RecoveryNative]::AvailableMemory();$d=(Get-PSDrive D).Free
  $j.Write('preflight_sample',(@{sample=$i;available_ram_bytes=$a;d_free_bytes=$d}|ConvertTo-Json -Compress))
  if($a -lt (8GB+256MB) -or $d -lt 4GB){throw 'Resource admission refused'}
  Start-Sleep -Milliseconds 200
 }
 $j.Write('resource_admitted','{"logical_processors":2,"rss_limit_bytes":2147483648,"ram_floor_bytes":6442450944}')
 $pwsh='C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
 $r=[RecoveryNative]::Run($j,$pwsh,[string[]]@('-NoProfile','-File',(Join-Path $root 'Verify-Freeze-R1.ps1')),$root,(Join-Path $run 'stdout.log'),(Join-Path $run 'stderr.log'),8,45,$start,0,6GB,2GB,0)
 if($r.ExitCode -ne 0 -or $r.Guard -or $r.CpuSeconds -gt 8 -or $r.WallSeconds -gt 45){throw 'Verification failed or exceeded limits'}
 $j.Write('verification_completed',(@{receipt_sha256=(Hash (Join-Path $root 'FREEZE-VERIFICATION-V04.json'));cpu_seconds=$r.CpuSeconds;wall_seconds=$r.WallSeconds}|ConvertTo-Json -Compress))
}catch{$j.Write('verification_failed',(@{message=$_.Exception.Message}|ConvertTo-Json -Compress));throw}finally{$j.Dispose()}
Write-Output 'Freeze verification complete'
