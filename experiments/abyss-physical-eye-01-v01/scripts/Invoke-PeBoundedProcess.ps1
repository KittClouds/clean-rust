param(
 [Parameter(Mandatory=$true)][string]$Executable,
 [Parameter(Mandatory=$true)][AllowEmptyCollection()][string[]]$Arguments,
 [Parameter(Mandatory=$true)][string]$Attempt,
 [int]$LimitMiB=1536,
 [int]$SampleMilliseconds=250
)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$out=Join-Path $root ("results\"+$Attempt+".stdout.txt")
$err=Join-Path $root ("results\"+$Attempt+".stderr.txt")
$receipt=Join-Path $root ("results\"+$Attempt+".resource.json")
$start=[DateTimeOffset]::Now
$p=Start-Process -FilePath $Executable -ArgumentList $Arguments -PassThru -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err
$peak=0L;$samples=0;$killed=$false;$limit=[int64]$LimitMiB*1MB
while($true){
 $p.Refresh()
 if($p.HasExited){break}
 $all=Get-CimInstance Win32_Process
 $ids=@{};$ids[[int]$p.Id]=$true;$changed=$true
 while($changed){$changed=$false;foreach($q in $all){if($ids.ContainsKey([int]$q.ParentProcessId)-and -not $ids.ContainsKey([int]$q.ProcessId)){$ids[[int]$q.ProcessId]=$true;$changed=$true}}}
 $tree=@($all|Where-Object{$ids.ContainsKey([int]$_.ProcessId)})
 $rss=($tree|Measure-Object -Property WorkingSetSize -Sum).Sum
 if($null -eq $rss){$rss=0};$samples++;if([int64]$rss -gt $peak){$peak=[int64]$rss}
 if([int64]$rss -gt $limit){$killed=$true;foreach($q in $tree|Where-Object{$_.ProcessId -ne $p.Id}){Stop-Process -Id $q.ProcessId -Force -ErrorAction SilentlyContinue};Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue;break}
 Start-Sleep -Milliseconds $SampleMilliseconds
}
$p.Refresh();$code=if($p.HasExited){$p.ExitCode}else{997}
$r=[ordered]@{schema='abyss.physical_eye.resource_sample.v1';attempt=$Attempt;executable=$Executable;arguments=$Arguments;started_at=$start.ToString('o');finished_at=[DateTimeOffset]::Now.ToString('o');sample_interval_ms=$SampleMilliseconds;peak_sampled_process_tree_working_set_bytes=$peak;limit_bytes=$limit;sample_count=$samples;sampled_kill_gate_triggered=$killed;root_exit_code=$code;hard_os_memory_cap=$false;stdout=$out;stderr=$err}
$r|ConvertTo-Json -Depth 5|Set-Content -LiteralPath $receipt -Encoding utf8
$r|ConvertTo-Json -Depth 5
if($killed){exit 97};exit $code

