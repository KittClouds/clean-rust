$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$target='C:\orraea-odin-target\temporal-reader-a002'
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
  $null=$p.WaitForExit(5)
 }
 $p.WaitForExit()
 [IO.File]::WriteAllText($file,$out.Result)
 [IO.File]::WriteAllText("$target\$name.log",$err.Result)
 $script:spentCPU+=$p.TotalProcessorTime.TotalSeconds
 $script:rows+=@{name=$name;exit=$p.ExitCode;peak_ws=$peak;cpu_s=$p.TotalProcessorTime.TotalSeconds}
 Write-Host "$name $($p.ExitCode) $peak $($err.Result.Substring(0,[math]::Min(600,$err.Result.Length)))"
 if($p.ExitCode -ne $expected){throw "$name failed"}
}


$bin="$target/structural.exe"
if((Get-FileHash "$target/streams.bin").Hash -ne '5a1f036c2e561707ff8b99fa01d517f7156baef5d7718526f16a56a42c93103d'){throw 'source'}
if((Get-FileHash "$target/challenge/streams.bin").Hash -ne '8f20f67c07284a80afe313f46b4e21d19bbfe0c9ebbc7da7472c299c7018ef6f'){throw 'challenge'}
Invoke-Measured compileBlind $compiler "build . -define:BLIND=true -out:$bin -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -thread-count:2" $root "$target/build-blind.txt"
foreach($phase in 'original','challenge'){
 $dir=if($phase -eq 'original'){$target}else{"$target/challenge"}
 foreach($i in 2,5,3,4,1,10,11){
  $name="blind-$phase-$i"
  Invoke-Measured $name $bin "$i $phase" $dir "$target/$name.csv"
  $rows|ConvertTo-Json|Set-Content "$target/usage-blind.json"
 }
}

