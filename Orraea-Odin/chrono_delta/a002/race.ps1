$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$target='C:\orraea-odin-target\chrono_delta\a002'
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
  $null=$p.WaitForExit(15)
 }
 $p.WaitForExit()
 [IO.File]::WriteAllText($file,$out.Result)
 [IO.File]::WriteAllText("$target\$name.log",$err.Result)
 $script:spentCPU+=$p.TotalProcessorTime.TotalSeconds
 $script:rows+=@{name=$name;exit=$p.ExitCode;peak_ws=$peak;cpu_s=$p.TotalProcessorTime.TotalSeconds}
 Write-Host "$name $($p.ExitCode) $peak $($err.Result.Substring(0,[math]::Min(600,$err.Result.Length)))"
 if($p.ExitCode -ne $expected){throw "$name failed"}
}

$base=Split-Path $target
$dir="$target/pilot"
$good=0
for($j=0;$j -lt 15 -and $good -lt 4;$j++){
 $ok=$true
 $order=if($good%2){@($target,$base)}else{@($base,$target)}
 foreach($path in $order){
  $id=if($path -eq $base){'orig'}else{'opt'}
  $name="pair-$j-$id"
  Invoke-Measured $name "$path/law.exe" '--timing' $dir "$target/$name.txt"
  if((Get-FileHash "$target/$name.txt").Hash -ne (Get-FileHash "$base/run1/chrono_delta_run_raw.json").Hash){throw 'digest'}
  if((Get-Content "$target/$name.log") -match 'QUIET_HOST_BLOCKED'){$ok=$false;break}
 }
 if($ok){$good++}
}
$rows|ConvertTo-Json|Set-Content "$target/pairs.json"

