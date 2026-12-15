$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=$PSScriptRoot
$start=[Diagnostics.Stopwatch]::GetTimestamp()
$account=Get-Content -Raw (Join-Path (Split-Path $root) 'recovery/FOUNDATION-V04/EXTERNAL-ACCOUNTING-V04.json')|ConvertFrom-Json
if((Get-Content -Raw (Join-Path $root 'FREEZE-FAILURE-R0.json')|ConvertFrom-Json).remaining_cpu_seconds -lt 60){throw 'Insufficient campaign CPU headroom'}
if(Test-Path (Join-Path $root 'populations')){throw 'Frozen or partial population already exists'}
$run=Join-Path $root 'freeze-run-r1'
if(Test-Path $run){throw 'Attempt exists'}
[IO.Directory]::CreateDirectory($run)|Out-Null
function Hash($p){(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
$res=[ordered]@{schema='BCI02-FREEZE-ADMISSION-V04';utc=[DateTime]::UtcNow.ToString('o');prior_accounting_sha256=(Hash (Join-Path (Split-Path $root) 'recovery/FOUNDATION-V04/EXTERNAL-ACCOUNTING-V04.json'));prior_cpu_upper=$account.cpu_upper_seconds;cpu_limit_seconds=45;wall_limit_seconds=180;source_sha256=(Hash (Join-Path $root 'freeze.py'));native_sha256=(Hash (Join-Path $root 'RecoveryNative-Affinity2.cs'));runner_sha256=(Hash $PSCommandPath);python_sha256=(Hash 'C:\Users\shuga\AppData\Local\Programs\Python\Python313\python.exe')}
[IO.File]::WriteAllText((Join-Path $run 'reservation.json'),($res|ConvertTo-Json))
Add-Type -Path (Join-Path $root 'RecoveryNative-Affinity2.cs')
$j=[RecoveryJournal]::new((Join-Path $run 'journal.jsonl'))
try {
 $j.Write('prelaunch_identity',($res|ConvertTo-Json -Compress))
 for($i=0;$i -lt 5;$i++){
  $a=[RecoveryNative]::AvailableMemory();$d=(Get-PSDrive D).Free
  $j.Write('preflight_sample',(@{sample=$i;available_ram_bytes=$a;d_free_bytes=$d;required_ram_bytes=(8GB+256MB)}|ConvertTo-Json -Compress))
  if($a -lt (8GB+256MB) -or $d -lt 4GB){throw 'Resource admission refused'}
  Start-Sleep -Milliseconds 200
 }
 $j.Write('resource_admitted','{"threads":2,"processes":1,"rss_limit_bytes":2147483648,"ram_floor_bytes":6442450944}')
 $python='C:\Users\shuga\AppData\Local\Programs\Python\Python313\python.exe'
 $r=[RecoveryNative]::Run($j,$python,[string[]]@('-E','-S','-B',(Join-Path $root 'freeze.py')),$root,(Join-Path $run 'stdout.log'),(Join-Path $run 'stderr.log'),45,180,$start,0,6GB,2GB,0)
 if($r.ExitCode -ne 0 -or $r.Guard -or $r.CpuSeconds -gt 45 -or $r.WallSeconds -gt 180){throw 'Freeze execution failed or exceeded limits'}
 if(!(Test-Path (Join-Path $root 'populations/MANIFEST.json'))){throw 'Population manifest missing'}
 $j.Write('freeze_completed',(@{manifest_sha256=(Hash (Join-Path $root 'populations/MANIFEST.json'));cpu_seconds=$r.CpuSeconds;wall_seconds=$r.WallSeconds}|ConvertTo-Json -Compress))
} catch {
 $j.Write('freeze_failed',(@{message=$_.Exception.Message}|ConvertTo-Json -Compress))
 throw
} finally {$j.Dispose()}
Write-Output 'Confirmation populations frozen'
