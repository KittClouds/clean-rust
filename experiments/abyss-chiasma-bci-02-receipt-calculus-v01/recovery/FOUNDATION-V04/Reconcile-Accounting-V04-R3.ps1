$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot)
$session=Get-ChildItem 'C:\Users\shuga\.codex\sessions\2026' -Recurse -File -Filter '*01a264b0-db66-7f41-8d18-072c36b276d3*.jsonl'|Sort-Object LastWriteTimeUtc -Descending|Select-Object -First 1
if(!$session){throw 'Current session accounting log missing'}
$failed=@{
 'exec-0aa71dd8-54c6-4371-a4c9-911f4a1e58d5'='R0'
 'exec-4c234524-f7ad-48ff-aa0f-8bedf5417bae'='R1'
 'exec-eb4339d1-6ab5-4b46-8c16-7e10bd61d2db'='R2'
 'exec-5a2565de-9261-4b0e-92fe-afb3b46ce9b8'='R3'
}
$success=@{
 'exec-6265e39d-9299-490e-83d2-7adba81d9214'='control-success'
 'exec-2c76de6d-b74c-47f1-95f0-9601f72bf103'='control-child-failure'
 'exec-135ae54f-6b65-4874-a79e-132af6069285'='control-guard'
 'exec-5b085db9-677b-4dc7-88fb-7c601ecfbc64'='control-finalization-failure'
 'exec-bd2de4a8-f8d2-4bf9-9b93-1f06f3ee0e47'='evidence_memory'
 'exec-96e70c81-fc28-4c90-9c17-dfda81da2f3c'='receipt_algebra'
 'exec-9eeb7921-29fc-4bc1-9f5c-89660691878f'='geometric_restoration'
 'exec-f9b500b0-75b0-4e92-9638-dd3de4049130'='numerical_bloodstream'
 'exec-4c8f83b5-3318-4b6c-ab19-fd6b3f41bb79'='continuity_ledger'
}
$failedShort=@{};foreach($k in $failed.Keys){$failedShort[$k.Substring(0,13)]=$failed[$k]};$successShort=@{};foreach($k in $success.Keys){$successShort[$k.Substring(0,13)]=$success[$k]};$rows=@()
Select-String -LiteralPath $session.FullName -Pattern 'exec-(0aa71dd8|4c234524|eb4339d1|5a2565de|6265e39d|2c76de6d|135ae54f|5b085db9|bd2de4a8|96e70c81|9eeb7921|f9b500b0|4c8f83b5)'|ForEach-Object{
 $line=$_.Line
 try{$j=$line|ConvertFrom-Json -Depth 30 -DateKind String} catch{return}
 $i=$j.payload.item
 if($j.type -ne 'event_msg' -or $j.payload.type -ne 'item_completed' -or $i.type -ne 'CommandExecution'){return}
 $short=$i.id.Substring(0,13);if(!$failedShort.ContainsKey($short) -and !$successShort.ContainsKey($short)){return}
 $duration=[double]$i.duration.secs+[double]$i.duration.nanos/1e9
 $measured=0.0;$internalWall=0.0;$name=$null
 if($successShort.ContainsKey($short)){
   $name=$successShort[$short]
   $v=Get-Content -Raw (Join-Path $PSScriptRoot "runs-r4/$name/verification.json")|ConvertFrom-Json
   if(!$v.verified){throw 'Unverified run'}
   $measured=[double]$v.cpu_seconds;$internalWall=[double]$v.wall_seconds
   if($duration -lt $internalWall){throw 'External command shorter than measured run'}
 } else {$name=$failedShort[$short]}
 $upper=[math]::Ceiling(1000*($measured+16*($duration-$internalWall+0.1)))/1000
 $sha=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($line))).ToLowerInvariant()
 $rows+=@{name=$name;command_event_id=$i.id;event_timestamp=$j.timestamp;event_sha256=$sha;command_wall_seconds=$duration;metered_cpu_seconds=$measured;metered_wall_seconds=$internalWall;cpu_upper_seconds=$upper;wall_upper_seconds=($duration+0.1)}
}
if($rows.Count -ne 13){throw "Expected 13 command events, found $($rows.Count)"}
$cpu=1280+($rows|Measure-Object cpu_upper_seconds -Sum).Sum
$wall=80+($rows|Measure-Object wall_upper_seconds -Sum).Sum
$result=[ordered]@{schema='CHIASMA-BCI02-EXTERNAL-ACCOUNTING-V04';prior_receipt_sha256=(Get-FileHash (Join-Path $PSScriptRoot 'EXPENDITURE-V04.json')).Hash.ToLowerInvariant();session_log_source='Current Codex session command-completion events';method='Prior 1280 CPU-second bound plus metered runner CPU and 16 logical processors times the unmetered command-wall remainder. Failed prelaunch attempts charged their entire command duration. A 0.1-second margin is added per command. Outer orchestration during supervised execution is excluded as controller infrastructure.';assumptions=@('Command duration encloses the supervised process lifetime','Host has 16 logical processors throughout','Prior V04 expenditure assumptions remain applicable','Read-only evidence inspection and development excluded consistently');commands=$rows;cpu_upper_seconds=$cpu;wall_upper_seconds=$wall;remaining_cpu_seconds=(1800-$cpu);remaining_wall_seconds=(3600-$wall);budget_reset=$false}
$f=Join-Path $PSScriptRoot 'EXTERNAL-ACCOUNTING-V04.json'
$b=[Text.UTF8Encoding]::new($false).GetBytes(($result|ConvertTo-Json -Depth 10)+"`n")
$s=[IO.FileStream]::new($f,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read,4096,[IO.FileOptions]::WriteThrough)
try{$s.Write($b,0,$b.Length);$s.Flush($true)}finally{$s.Dispose()}
$result|Select-Object cpu_upper_seconds,wall_upper_seconds,remaining_cpu_seconds,remaining_wall_seconds|Format-List
