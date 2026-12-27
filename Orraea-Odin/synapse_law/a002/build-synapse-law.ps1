param([string]$Attempt='r1',[int]$Pairs=5,[int]$Limit=14)
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$base='C:\orraea-odin-target\synapse_law'
if($Attempt -notmatch '^r[0-9]+$'){throw 'bad attempt'}
$target="$base\a002\$Attempt"
if(Test-Path $target){throw 'use fresh attempt'}
function Test-Original {
 $m="$base\SYNAPSE-LAW-A001-MANIFEST.sha256"
 if((Get-FileHash $m).Hash -ne '808F72FAF5DC0213A0F906EE153FDA8425F9088BEB5EE982C9F4328DD483EDE6'){throw 'original manifest'}
 foreach($line in Get-Content $m){if((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)){throw 'original hash'}}
}
Test-Original
$timer=[Diagnostics.Stopwatch]::StartNew()
$rows=@()
$spentCPU=0
$spentWall=0
foreach($old in Get-ChildItem "$base\a002" -Filter usage.json -Recurse){
 $usage=Get-Content $old.FullName -Raw|ConvertFrom-Json
 $spentCPU+=$usage.cpu_s
 $spentWall+=$usage.wall_s
}
$prior=$spentCPU
$compiler=(Get-Command odin).Source
$python=(Get-Command python).Source
$null=New-Item -ItemType Directory -Force -Path "$target\run1","$target\run2"
function Invoke-Measured($name,$exe,$arguments,$dir,$file,$expected=0){
 $info=[Diagnostics.ProcessStartInfo]::new()
 $info.FileName=$exe
 $info.WorkingDirectory=$dir
 $info.Arguments=$arguments
 $info.UseShellExecute=$false
 $info.RedirectStandardOutput=$true
 $info.RedirectStandardError=$true
 $info.CreateNoWindow=$true
 $p=[Diagnostics.Process]::Start($info)
 $out=$p.StandardOutput.ReadToEndAsync()
 $err=$p.StandardError.ReadToEndAsync()
 $peak=0
 $cpu=0
 while(!$p.HasExited){
  $p.Refresh()
  $peak=[math]::Max([long]$peak,[long]$p.PeakWorkingSet64)
  $cpu=$p.TotalProcessorTime.TotalSeconds
  if($timer.Elapsed.TotalSeconds+$spentWall -gt 590 -or $peak -gt 512MB -or ($cpu+$script:spentCPU) -gt 295){$p.Kill($true);throw 'budget'}
  $null=$p.WaitForExit(50)
 }
 $p.WaitForExit()
 [IO.File]::WriteAllText($file,$out.Result)
 [IO.File]::WriteAllText("$target\$name.log",$err.Result)
 $script:spentCPU+=$p.TotalProcessorTime.TotalSeconds
 $script:rows+=@{name=$name;exit=$p.ExitCode;peak_ws=$peak;cpu_s=$p.TotalProcessorTime.TotalSeconds}
 @{cpu_s=$script:spentCPU-$prior;wall_s=$timer.Elapsed.TotalSeconds;rows=$script:rows}|ConvertTo-Json -Depth 5|Set-Content "$target\usage.json"
 Write-Host "$name $($p.ExitCode) $peak $($err.Result.Substring(0,[math]::Min(600,$err.Result.Length)))"
 if($p.ExitCode -ne $expected){throw "$name failed"}
}
$hits=Get-ChildItem "$root\src","$root\cold","$root\cli" -Filter *.odin | ForEach-Object {
 $s=(Get-Content -Raw $_.FullName) -replace '"[^"]*"',''
 if($s -match '\b(f16|f32|f64|float|do)\b|\d+\.\d+' -or ($_.Directory.Name -eq 'src' -and $s -match '[/%]')){$_.Name}
}
if($hits){throw "hygiene $hits"}
$bin="$target\law.exe"
Invoke-Measured build $compiler "build cli -out:$bin -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -thread-count:2" $root "$target\build.txt"
Invoke-Measured fixtures $python "-B oracles/verify_synapse_law.py $target --fixtures" $root "$target/fixtures.log"
foreach($run in 'run1','run2'){
 Invoke-Measured $run $bin '' "$target\$run" "$target\$run\synapse_law_run_raw.json"
}
foreach($f in 'inputs.bin','synapse_law_run_raw.json','synapse_law_snapshot.bin'){
 if((Get-FileHash "$target\run1\$f").Hash -ne (Get-FileHash "$base\run1\$f").Hash){throw 'A001 disagreement'}
 if((Get-FileHash "$target\run1\$f").Hash -ne (Get-FileHash "$target\run2\$f").Hash){throw 'determinism'}
}
Invoke-Measured oracle $python "-B oracles/verify_synapse_law.py $target/run1" $root "$target\oracle.json"
$verified=Get-Content "$target\oracle.json" -Raw | ConvertFrom-Json
if(!$verified -or $verified.records -ne 549 -or $verified.mismatches -ne 0){throw 'oracle receipt'}
Invoke-Measured flip $bin '--byte-flip' "$target\run1" "$target\flip.txt" 4
Invoke-Measured sweep $bin '--tamper-sweep' "$target\run1" "$target\sweep.txt"
$compare="$target\compare.exe"
Invoke-Measured compare_build $compiler "build compare -out:$compare -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -thread-count:2" $root "$target\compare_build.txt"
$races=@()
$clean=0
$ref=(Get-FileHash "$base\run1\synapse_law_run_raw.json").Hash
for($round=0;$round -lt $Limit -and $clean -lt $Pairs;$round++){
 $name="paired-$round"
 $arg=if($clean%2){'reverse'}else{''}
 Invoke-Measured $name $compare $arg "$target\run1" "$target\$name.txt"
 $head=Get-Content "$target\$name.txt" -TotalCount 1
 Write-Host $head
 if($head.StartsWith('PASS ')){$clean++}
 if($timer.Elapsed.TotalSeconds+$spentWall -gt 490){break}
}
$inProcess=$clean
$clean=0
for($round=0;$round -lt 4 -and $clean -lt 2;$round++){
 $order=if($clean%2){'new','old'}else{'old','new'}
 $valid=$true
 foreach($arm in $order){
  $exe=if($arm -eq 'new'){$bin}else{"$base\law.exe"}
  $name="timing-$round-$arm"
  Invoke-Measured $name $exe '--timing' "$target\run1" "$target\$name.txt"
  if((Get-FileHash "$target\$name.txt").Hash -ne $ref){throw 'timing parity'}
  $log=Get-Content "$target\$name.log"
  if(($log -match 'QUIET_HOST_BLOCKED') -or @($log -match 'p50_ns').Count -ne 6){$valid=$false}
 }
 $races+=@{round=$round;valid=$valid;order=$order}
 if($valid){$clean++}else{Start-Sleep -Seconds 2}
}
Test-Original
$races|ConvertTo-Json -AsArray|Set-Content "$target\pairs.json"
Copy-Item "$root\src" -Destination $target -Recurse
$usage=($rows | ForEach-Object {$_.cpu_s} | Measure-Object -Sum).Sum
if($usage -gt 300 -or $timer.Elapsed.TotalSeconds -gt 600){throw 'budget'}
@{status='proposed';warm_calls_per_kernel=10000;warm_allocations=0;run_diagnostics=(Get-Content "$target\run1.log");qualification='HOLD';deterministic=$true;hygiene_hits=0;wall_s=$timer.Elapsed.TotalSeconds;cpu_s=$usage;processes=$rows;oracle=(Get-Content "$target\oracle.json" -Raw|ConvertFrom-Json);timing=$races;in_process=$inProcess;clean_pairs=$clean;cumulative_cpu=$spentCPU;cumulative_wall=$spentWall+$timer.Elapsed.TotalSeconds;tamper=(Get-Content "$target\sweep.log");raw_sha256=(Get-FileHash "$target\run1\synapse_law_run_raw.json").Hash} | ConvertTo-Json -Depth 6 | Set-Content "$target\SYNAPSE-LAW-A002-RECEIPT.json"
$manifest="$target\SYNAPSE-LAW-A002-MANIFEST.sha256"
Get-ChildItem $root,$target -Recurse -File | Where-Object FullName -ne $manifest | Sort-Object FullName | ForEach-Object {"$((Get-FileHash -LiteralPath $_.FullName).Hash)  $($_.FullName)"} | Set-Content $manifest
foreach($line in Get-Content $manifest){if((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)){throw 'hash'}}







