[CmdletBinding()]
param(
 [Parameter(Mandatory=$true)][string]$StepName,
 [Parameter(Mandatory=$true)][string]$Executable,
 [Parameter(Mandatory=$true)][string[]]$Arguments,
 [Parameter(Mandatory=$true)][string]$WorkingDir,
 [Parameter(Mandatory=$true)][double]$ForecastCpu,
 [Parameter(Mandatory=$true)][double]$ForecastWall,
 [int]$MaxProcesses=1,
 [switch]$RequireQuietHost
)
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
$attemptRoot=Split-Path -Parent $PSScriptRoot;$root=Split-Path -Parent $attemptRoot
$globalPath=Join-Path $root 'resource\RESOURCE-LEDGER-V02.json'
$globalUsage=Join-Path $root 'resource\USAGE-LEDGER-V02.jsonl'
$localPath=Join-Path $attemptRoot 'results\A003-RESOURCE-LEDGER-V01.json'
$localUsage=Join-Path $attemptRoot 'results\A003-USAGE-LEDGER-V01.jsonl'
$global=Get-Content -Raw -LiteralPath $globalPath|ConvertFrom-Json
$local=Get-Content -Raw -LiteralPath $localPath|ConvertFrom-Json
$inheritedCpu=[double]$local.inherited_campaign_cpu_seconds;$inheritedWall=[double]$local.inherited_campaign_wall_seconds
if($global.target_directory -ne 'D:\abyss-chiasma-folded-eye-f01-r-target'){throw 'Target binding mismatch'}
if([math]::Round($global.cumulative_cpu_upper_seconds,3) -ne [math]::Round($local.global_campaign_cpu_upper_seconds,3) -or [math]::Round($global.cumulative_wall_upper_seconds,3) -ne [math]::Round($local.global_campaign_wall_upper_seconds,3)){throw 'Global and A003 cumulative ledgers diverged'}
if($ForecastCpu -le 0 -or $ForecastWall -le 0){throw 'Forecast must be positive'}
if($local.remaining_attempt_cpu_seconds -lt ($ForecastCpu+0.101) -or $local.remaining_attempt_wall_seconds -lt ($ForecastWall+4.101)){throw 'A003 hard-cap reservation refused'}
if($global.remaining_cpu_seconds -lt ($ForecastCpu+0.101) -or $global.remaining_wall_seconds -lt ($ForecastWall+4.101)){throw 'campaign budget reservation refused'}
$runId=$StepName+'-'+[DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8)
$runDir=Join-Path $root ('resource\runs\'+$runId);[IO.Directory]::CreateDirectory($runDir)|Out-Null
$start=[DateTime]::UtcNow;$proc=[Diagnostics.Process]::GetCurrentProcess();$cpuStart=$proc.TotalProcessorTime.TotalSeconds
$ram=0L;$dFree=0L;$samples=@();$res=$null;$err=$null;$guard=$null;$exit=$null;$rss=0L;$procs=0;$samplePass=$false;$status='FAILED'
try{
 Add-Type -Path (Join-Path $PSScriptRoot 'F01R-ResourceGuard-A003-V02.cs')
 $ram=[Bci02Guard]::AvailableMemory();$dFree=[uint64](Get-Volume -DriveLetter D).SizeRemaining
 if($ram -lt [uint64]$global.host_floor_bytes){throw "host RAM floor: $ram"}
 if($dFree -lt [uint64]$global.target_free_floor_bytes){throw "D free-space floor: $dFree"}
 try{$samples=@(Get-Counter '\Processor(_Total)\% Processor Time' -SampleInterval 1 -MaxSamples 3|ForEach-Object{[math]::Round($_.CounterSamples[0].CookedValue,2)})}catch{$samples=@()}
 if($samples.Count -ne 3 -and $RequireQuietHost){$guard='QUIET_HOST_METROLOGY_UNAVAILABLE';throw 'Quiet-host telemetry unavailable for timing block'}
 $samplePass=($samples.Count -eq 3 -and (($samples|Measure-Object -Maximum).Maximum -le 15))
 if($RequireQuietHost -and -not $samplePass){$guard='HOST_BACKGROUND_CPU_PREFLIGHT';throw 'Quiet-host preflight exceeded 15 percent'}
 $env:CARGO_BUILD_JOBS='1'
 $journal=[Bci02Journal]::new((Join-Path $runDir 'journal.jsonl'))
 try{
  $journal.Write('prelaunch_identity',(@{step=$StepName;executable=$Executable;arguments=$Arguments;working_dir=$WorkingDir;target_dir=$global.target_directory;timing_block=[bool]$RequireQuietHost;runner='Run-A003-Guarded-V02.ps1';utc=$start.ToString('o')}|ConvertTo-Json -Compress))
  $journal.Write('resource_admission',(@{available_memory_bytes=$ram;host_floor_bytes=$global.host_floor_bytes;d_free_bytes=$dFree;d_free_floor_bytes=$global.target_free_floor_bytes;forecast_cpu=$ForecastCpu;forecast_wall=$ForecastWall;a003_cpu_remaining=$local.remaining_attempt_cpu_seconds;a003_wall_remaining=$local.remaining_attempt_wall_seconds;quiet_host_samples=$samples;quiet_host_required=[bool]$RequireQuietHost;quiet_host_pass=$samplePass;required_affinity_logical_processors=1}|ConvertTo-Json -Compress))
  $res=[Bci02Guard]::Run($journal,$Executable,$Arguments,$WorkingDir,(Join-Path $runDir 'stdout.log'),(Join-Path $runDir 'stderr.log'),$ForecastCpu,$ForecastWall,[uint64]$global.host_floor_bytes,[uint64]$global.aggregate_rss_ceiling_bytes,[uint32]$MaxProcesses,[int]0,"",[bool]$RequireQuietHost)
 }finally{$journal.Dispose()}
 $exit=$res.ExitCode;$guard=$res.Guard;$rss=$res.PeakWorkingSet;$procs=$res.JobTotalProcesses
 $duringPass=($res.HostCpuSamples -ge 1 -and $res.MaxBackgroundCpuPercent -le 15)
 if($exit -eq 0 -and -not $guard -and (-not $RequireQuietHost -or $duringPass)){$status='SUCCEEDED'}elseif($RequireQuietHost -and $res.HostCpuSamples -lt 1){$guard='QUIET_HOST_DURING_RUN_UNVERIFIED';$status='ABORTED_QUIET_HOST'}elseif($RequireQuietHost -and $res.MaxBackgroundCpuPercent -gt 15){$guard='HOST_BACKGROUND_CPU';$status='ABORTED_QUIET_HOST'}else{$status='FAILED'}
}catch{$err=$_.Exception.ToString();if($RequireQuietHost -and $status -eq 'FAILED' -and $guard -eq 'HOST_BACKGROUND_CPU_PREFLIGHT'){$status='ABORTED_QUIET_HOST'}elseif($RequireQuietHost -and $guard -eq 'QUIET_HOST_METROLOGY_UNAVAILABLE'){$status='ABORTED_QUIET_HOST'}}
$proc.Refresh();$measuredCpu=[math]::Max($proc.TotalProcessorTime.TotalSeconds-$cpuStart,($(if($res){$res.CpuSeconds}else{0.0})))
$measuredWall=([DateTime]::UtcNow-$start).TotalSeconds
$debitCpu=[math]::Ceiling(($measuredCpu+0.1)*1000)/1000
$debitWall=[math]::Ceiling(($measuredWall+0.1)*1000)/1000
if(-not $res -and $err){$debitCpu=[math]::Max($debitCpu,[math]::Ceiling(($ForecastCpu+0.1)*1000)/1000);$debitWall=[math]::Max($debitWall,[math]::Ceiling(($ForecastWall+0.1)*1000)/1000)}
$row=[ordered]@{schema='CHIASMA-F01R-A003-A003-RESOURCE-DEBIT-V02';run_id=$runId;step=$StepName;runner='Run-A003-Guarded-V02.ps1';timing_block=[bool]$RequireQuietHost;status=$status;started_utc=$start.ToString('o');finished_utc=[DateTime]::UtcNow.ToString('o');executable=$Executable;arguments=$Arguments;target_dir=$global.target_directory;exit_code=$exit;guard=$guard;error=$err;measured_cpu_seconds=$measuredCpu;measured_wall_seconds=$measuredWall;conservative_cpu_debit_seconds=$debitCpu;conservative_wall_debit_seconds=$debitWall;peak_rss_bytes=$rss;job_process_count=$procs;available_memory_bytes=$ram;d_free_bytes=$dFree;quiet_host_samples=$samples;quiet_host_preflight_pass=$samplePass;quiet_host_required=[bool]$RequireQuietHost;host_cpu_samples=($(if($res){$res.HostCpuSamples}else{0}));max_background_cpu_percent=($(if($res){$res.MaxBackgroundCpuPercent}else{$null}));affinity_logical_processors=1}
$line=$row|ConvertTo-Json -Compress -Depth 10
$fs=[IO.File]::Open($localUsage,[IO.FileMode]::Append,[IO.FileAccess]::Write,[IO.FileShare]::Read);try{$b=[Text.UTF8Encoding]::new($false).GetBytes($line+[Environment]::NewLine);$fs.Write($b,0,$b.Length);$fs.Flush($true)}finally{$fs.Dispose()}
$local.attempt_cpu_upper_seconds=[math]::Round($local.attempt_cpu_upper_seconds+$debitCpu,3);$local.attempt_wall_upper_seconds=[math]::Round($local.attempt_wall_upper_seconds+$debitWall,3);$local.remaining_attempt_cpu_seconds=[math]::Round($local.cpu_cap_seconds-$local.attempt_cpu_upper_seconds,3);$local.remaining_attempt_wall_seconds=[math]::Round($local.wall_cap_seconds-$local.attempt_wall_upper_seconds,3);$local|Add-Member -NotePropertyName last_run -NotePropertyValue $row -Force
$local.global_campaign_cpu_upper_seconds=[math]::Round($local.global_campaign_cpu_upper_seconds+$debitCpu,3);$local.global_campaign_wall_upper_seconds=[math]::Round($local.global_campaign_wall_upper_seconds+$debitWall,3);$local.global_campaign_cpu_remaining_seconds=[math]::Round($global.cpu_ceiling_seconds-$local.global_campaign_cpu_upper_seconds,3);$local.global_campaign_wall_remaining_seconds=[math]::Round($global.wall_ceiling_seconds-$local.global_campaign_wall_upper_seconds,3)
[IO.File]::WriteAllText($localPath,($local|ConvertTo-Json -Depth 14),[Text.UTF8Encoding]::new($false))
$campaignRow=[ordered]@{schema='CHIASMA-F01R-A003-RESOURCE-DEBIT-V02';run_id=$runId;step=$StepName;runner='Run-A003-Guarded-V02.ps1';timing_block=[bool]$RequireQuietHost;started_utc=$row.started_utc;finished_utc=$row.finished_utc;executable=$Executable;arguments=$Arguments;target_dir=$global.target_directory;exit_code=$exit;guard=$guard;error=$err;measured_cpu_seconds=$measuredCpu;measured_wall_seconds=$measuredWall;conservative_cpu_debit_seconds=$debitCpu;conservative_wall_debit_seconds=$debitWall;peak_rss_bytes=$rss;job_process_count=$procs}
$gline=$campaignRow|ConvertTo-Json -Compress -Depth 8;$fs=[IO.File]::Open($globalUsage,[IO.FileMode]::Append,[IO.FileAccess]::Write,[IO.FileShare]::Read);try{$b=[Text.UTF8Encoding]::new($false).GetBytes($gline+[Environment]::NewLine);$fs.Write($b,0,$b.Length);$fs.Flush($true)}finally{$fs.Dispose()}
$global.cumulative_cpu_upper_seconds=[math]::Round($global.cumulative_cpu_upper_seconds+$debitCpu,3);$global.cumulative_wall_upper_seconds=[math]::Round($global.cumulative_wall_upper_seconds+$debitWall,3);$global.remaining_cpu_seconds=[math]::Round($global.cpu_ceiling_seconds-$global.cumulative_cpu_upper_seconds,3);$global.remaining_wall_seconds=[math]::Round($global.wall_ceiling_seconds-$global.cumulative_wall_upper_seconds,3);$global|Add-Member -NotePropertyName last_run -NotePropertyValue $campaignRow -Force
[IO.File]::WriteAllText($globalPath,($global|ConvertTo-Json -Depth 14),[Text.UTF8Encoding]::new($false))
Write-Output ($row|ConvertTo-Json -Compress -Depth 10)
if($status -ne 'SUCCEEDED'){exit 1}
