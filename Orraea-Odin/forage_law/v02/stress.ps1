$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$target='C:\orraea-odin-target\forage_law\v02'
$timer=[Diagnostics.Stopwatch]::StartNew()
$rows=@()
$spentCPU=0
$dir="$target\stress"
$null=New-Item -ItemType Directory -Force $dir
$python=(Get-Command python).Source
$source=Get-Content "$root\build-forage-law.ps1" -Raw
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


Invoke-Measured stress_inputs $python "-B `"$root\oracles\stress.py`" --fixtures" $dir "$dir\fixtures.txt"
Invoke-Measured stress "$target\law.exe" '' $dir "$dir\forage_law_run_raw.json"
Invoke-Measured stress_check $python "-B `"$root\oracles\stress.py`"" $dir "$dir\summary.json"
@{wall_s=$timer.Elapsed.TotalSeconds;cpu_s=$spentCPU;processes=$rows}|ConvertTo-Json|Set-Content "$dir\resources.json"
Get-Content "$dir\summary.json"
