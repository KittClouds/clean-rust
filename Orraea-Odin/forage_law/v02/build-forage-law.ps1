$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$base='C:\orraea-odin-target\forage_law'
$target="$base\v02"
function Test-FrozenEvidence {
 $pin="$base\FORAGE-LAW-A001-MANIFEST.sha256"
 if((Get-FileHash $pin).Hash -ne 'B445A27369CC0437C68A359C9520CD4A602873846249B9D4A5D0420B8F8839FB'){throw 'pin'}
 foreach($line in Get-Content $pin){if((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)){throw 'original changed'}}
}
Test-FrozenEvidence
$timer=[Diagnostics.Stopwatch]::StartNew()
$rows=@()
$spentCPU=0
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
  if($timer.Elapsed.TotalSeconds -gt 590 -or $peak -gt 512MB -or ($cpu+$script:spentCPU) -gt 295){$p.Kill($true);throw 'budget'}
  Start-Sleep -Milliseconds 5
 }
 $p.WaitForExit()
 [IO.File]::WriteAllText($file,$out.Result)
 [IO.File]::WriteAllText("$target\$name.log",$err.Result)
 $script:spentCPU+=$p.TotalProcessorTime.TotalSeconds
 $script:rows+=@{name=$name;exit=$p.ExitCode;peak_ws=$peak;cpu_s=$p.TotalProcessorTime.TotalSeconds}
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
Invoke-Measured fixtures $python '-B oracles/verify_forage_law.py C:/orraea-odin-target/forage_law/v02 --fixtures' $root "$target/fixtures.log"
foreach($run in 'run1','run2'){
 Invoke-Measured $run $bin '' "$target\$run" "$target\$run\forage_law_run_raw.json"
}
foreach($f in 'forage_law_run_raw.json','forage_law_snapshot.bin'){
 if((Get-FileHash "$target\run1\$f").Hash -ne (Get-FileHash "$target\run2\$f").Hash){throw 'determinism'}
}
Invoke-Measured oracle $python '-B oracles/verify_forage_law.py C:/orraea-odin-target/forage_law/v02/run1' $root "$target\oracle.json"
$verified=Get-Content "$target\oracle.json" -Raw | ConvertFrom-Json
if(!$verified -or $verified.records -ne 341 -or $verified.fr_g6 -ne 'PASS_EXPANDED_V02' -or $verified.mismatches -ne 0){throw 'oracle receipt'}
Invoke-Measured flip $bin '--byte-flip' "$target\run1" "$target\flip.txt" 4
Invoke-Measured sweep $bin '--tamper-sweep' "$target\run1" "$target\sweep.txt"
$clean=0
$races=@()
foreach($round in 0..5){
 $order=if($round%2){'new','old'}else{'old','new'}
 $valid=$true
 foreach($arm in $order){
  $exe=if($arm -eq 'new'){$bin}else{"$base\law.exe"}
  $name="timing-$round-$arm"
  Invoke-Measured $name $exe '--timing' "$target\run1" "$target\$name.txt"
  if((Get-FileHash "$target\$name.txt").Hash -ne (Get-FileHash "$target\run1\forage_law_run_raw.json").Hash){throw 'timing output mismatch'}
  $log=Get-Content "$target\$name.log"
  if(($log -match 'QUIET_HOST_BLOCKED') -or @($log -match 'p50_ns').Count -ne 6){$valid=$false}
 }
 $races+=@{round=$round;valid=$valid;order=$order}
 if($valid){$clean++}else{Start-Sleep -Seconds 3}
 if($clean -ge 3){break}
}
Test-FrozenEvidence
$usage=($rows | ForEach-Object {$_.cpu_s} | Measure-Object -Sum).Sum
if($usage -gt 300 -or $timer.Elapsed.TotalSeconds -gt 600){throw 'budget'}
@{status='proposed';warm_calls_per_kernel=10000;warm_allocations=0;run_diagnostics=(Get-Content "$target\run1.log");qualification='HOLD';deterministic=$true;hygiene_hits=0;wall_s=$timer.Elapsed.TotalSeconds;cpu_s=$usage;processes=$rows;oracle=(Get-Content "$target\oracle.json" -Raw|ConvertFrom-Json);timing=$races;clean_pairs=$clean;tamper=(Get-Content "$target\sweep.log");raw_sha256=(Get-FileHash "$target\run1\forage_law_run_raw.json").Hash} | ConvertTo-Json -Depth 6 | Set-Content "$target\FORAGE-LAW-A001-V02-RECEIPT.json"
$manifest="$target\FORAGE-LAW-A001-V02-MANIFEST.sha256"
Get-ChildItem $root,$target -Recurse -File | Where-Object FullName -ne $manifest | Sort-Object FullName | ForEach-Object {"$((Get-FileHash -LiteralPath $_.FullName).Hash)  $($_.FullName)"} | Set-Content $manifest
foreach($line in Get-Content $manifest){if((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)){throw 'hash'}}




