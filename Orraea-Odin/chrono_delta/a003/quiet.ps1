$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$target='C:\orraea-odin-target\chrono_delta\a003'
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

$old="$target/../a002/bench.exe"
if((Get-FileHash $old).Hash -ne '6CAC002C0967B0FF128934156B4D7137B0F9CD66D4A92C5890084E26CC3BF020'){throw 'digest'}
$wins=0
for($j=0;$j -lt 16 -and $timer.Elapsed.TotalSeconds -lt 100 -and $wins -lt 3;$j++){
 $name="retry-$j"
 Invoke-Measured $name $old '' $target "$target/$name.csv"
 if(!(Select-String 'QUIET_HOST_BLOCKED' "$target/$name.log")){
  Invoke-Measured "extend-$j" "$target/dense.exe" '' $target "$target/extend-$j.csv"
  if(!(Select-String 'QUIET_HOST_BLOCKED' "$target/extend-$j.log")){$wins++}
 }
 Start-Sleep -Seconds 4
}
$rows|ConvertTo-Json|Set-Content "$target/quiet-usage.json"
