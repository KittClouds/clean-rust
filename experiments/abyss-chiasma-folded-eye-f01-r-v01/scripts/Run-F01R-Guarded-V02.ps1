param(
 [Parameter(Mandatory=$true)][string]$StepName,
 [Parameter(Mandatory=$true)][string]$Executable,
 [Parameter(Mandatory=$true)][string[]]$Arguments,
 [Parameter(Mandatory=$true)][string]$WorkingDir,
 [Parameter(Mandatory=$true)][double]$ForecastCpu,
 [Parameter(Mandatory=$true)][double]$ForecastWall,
 [int]$MaxProcesses=1
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=Split-Path -Parent $PSScriptRoot
$ledgerPath=Join-Path $root 'resource\RESOURCE-LEDGER-V01.json'
$ledger=Get-Content -Raw -LiteralPath $ledgerPath | ConvertFrom-Json
if($ledger.remaining_cpu_seconds -lt $ForecastCpu){throw "campaign CPU reservation refused"}
if($ledger.remaining_wall_seconds -lt $ForecastWall){throw "campaign wall reservation refused"}
Add-Type -Path (Join-Path $PSScriptRoot 'F01R-ResourceGuard.cs')
$ram=[Bci02Guard]::AvailableMemory()
$dFree=[uint64](Get-Volume -DriveLetter D).SizeRemaining
if($ram -lt [uint64]$ledger.host_floor_bytes){throw "host memory floor refused: $ram"}
if($dFree -lt [uint64]$ledger.target_free_floor_bytes){throw "target-volume floor refused: $dFree"}
$runId=$StepName+'-'+[DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8)
$runDir=Join-Path $root ('resource\runs\'+$runId)
[IO.Directory]::CreateDirectory($runDir)|Out-Null
$journal=$null
$res=$null
$err=$null
$start=[DateTime]::UtcNow
try{
 $journal=[Bci02Journal]::new((Join-Path $runDir 'journal.jsonl'))
 $journal.Write('prelaunch_identity',(@{step=$StepName;executable=$Executable;arguments=$Arguments;working_dir=$WorkingDir;target_dir=$ledger.target_directory;utc=$start.ToString('o')}|ConvertTo-Json -Compress))
 $journal.Write('resource_admission',(@{available_memory_bytes=$ram;host_floor_bytes=$ledger.host_floor_bytes;target_free_bytes=$dFree;target_free_floor_bytes=$ledger.target_free_floor_bytes;rss_limit_bytes=$ledger.aggregate_rss_ceiling_bytes;forecast_cpu=$ForecastCpu;forecast_wall=$ForecastWall;remaining_cpu_before=$ledger.remaining_cpu_seconds;remaining_wall_before=$ledger.remaining_wall_seconds}|ConvertTo-Json -Compress))
 $res=[Bci02Guard]::Run($journal,$Executable,$Arguments,$WorkingDir,(Join-Path $runDir 'stdout.log'),(Join-Path $runDir 'stderr.log'),$ForecastCpu,$ForecastWall,[uint64]$ledger.host_floor_bytes,[uint64]$ledger.aggregate_rss_ceiling_bytes,[uint32]$MaxProcesses,[int]0,"")
} catch { $err=$_.Exception.ToString() }
finally { if($journal){$journal.Dispose()} }
$cpu=0.0;$wall=([DateTime]::UtcNow-$start).TotalSeconds;$exit=$null;$guard=$null;$rss=0L;$procs=0
if($res){$cpu=[Math]::Max(0.0,$res.CpuSeconds);$wall=[Math]::Max($wall,$res.WallSeconds);$exit=$res.ExitCode;$guard=$res.Guard;$rss=$res.PeakWorkingSet;$procs=$res.JobTotalProcesses}
$debitCpu=[Math]::Ceiling(($cpu+0.1)*1000)/1000
$debitWall=[Math]::Ceiling(($wall+0.1)*1000)/1000
$row=[ordered]@{schema='CHIASMA-F01R-RESOURCE-DEBIT-V01';run_id=$runId;step=$StepName;started_utc=$start.ToString('o');finished_utc=[DateTime]::UtcNow.ToString('o');executable=$Executable;arguments=$Arguments;target_dir=$ledger.target_directory;exit_code=$exit;guard=$guard;error=$err;measured_cpu_seconds=$cpu;measured_wall_seconds=$wall;conservative_cpu_debit_seconds=$debitCpu;conservative_wall_debit_seconds=$debitWall;peak_rss_bytes=$rss;job_process_count=$procs}
$json=$row|ConvertTo-Json -Compress -Depth 8
$usage=Join-Path $root 'resource\USAGE-LEDGER-V01.jsonl'
$fs=[IO.File]::Open($usage,[IO.FileMode]::Append,[IO.FileAccess]::Write,[IO.FileShare]::Read)
try{$bytes=[Text.UTF8Encoding]::new($false).GetBytes($json+[Environment]::NewLine);$fs.Write($bytes,0,$bytes.Length);$fs.Flush($true)}finally{$fs.Dispose()}
$ledger.cumulative_cpu_upper_seconds=[Math]::Round($ledger.cumulative_cpu_upper_seconds+$debitCpu,3)
$ledger.cumulative_wall_upper_seconds=[Math]::Round($ledger.cumulative_wall_upper_seconds+$debitWall,3)
$ledger.remaining_cpu_seconds=[Math]::Round($ledger.cpu_ceiling_seconds-$ledger.cumulative_cpu_upper_seconds,3)
$ledger.remaining_wall_seconds=[Math]::Round($ledger.wall_ceiling_seconds-$ledger.cumulative_wall_upper_seconds,3)
$ledger | Add-Member -NotePropertyName last_run -NotePropertyValue $row -Force
$tmp=$ledgerPath+'.tmp'
$ledger|ConvertTo-Json -Depth 8|Set-Content -LiteralPath $tmp -Encoding utf8
Move-Item -LiteralPath $tmp -Destination $ledgerPath -Force
if($err){throw "guarded execution failed: $err"}
if($res -and ($res.ExitCode -ne 0 -or $res.Guard)){throw "guarded execution failed: exit=$($res.ExitCode) guard=$($res.Guard)"}
Write-Output ($row|ConvertTo-Json -Compress -Depth 8)
