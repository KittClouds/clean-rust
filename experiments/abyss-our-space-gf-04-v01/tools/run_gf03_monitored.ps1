param(
 [Parameter(Mandatory=$true)][string]$Root,
 [Parameter(Mandatory=$true)][string]$Executable,
 [Parameter(Mandatory=$true)][string]$Output,
 [int]$MemoryCeilingMiB=256
)
$ErrorActionPreference='Stop'
$rootFull=[IO.Path]::GetFullPath($Root);$exeFull=[IO.Path]::GetFullPath($Executable);$outFull=[IO.Path]::GetFullPath($Output)
if(!(Test-Path -LiteralPath $exeFull -PathType Leaf)){throw "Executable missing: $exeFull"}
New-Item -ItemType Directory -Path $outFull -Force|Out-Null
$ceiling=[int64]$MemoryCeilingMiB*1MB
$psi=[Diagnostics.ProcessStartInfo]::new();$psi.FileName=$exeFull;$psi.UseShellExecute=$false;$psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true
[void]$psi.ArgumentList.Add($rootFull);[void]$psi.ArgumentList.Add($outFull)
$p=[Diagnostics.Process]::Start($psi);$stdoutTask=$p.StandardOutput.ReadToEndAsync();$stderrTask=$p.StandardError.ReadToEndAsync();$peak=0L;$refused=$false
while(!$p.WaitForExit(50)){$p.Refresh();$ws=$p.WorkingSet64;if($ws -gt $peak){$peak=$ws};if($ws -gt $ceiling){$refused=$true;$p.Kill($true);break}}
$p.WaitForExit();$p.Refresh();if($p.WorkingSet64 -gt $peak){$peak=$p.WorkingSet64}
$stdout=$stdoutTask.GetAwaiter().GetResult();$stderr=$stderrTask.GetAwaiter().GetResult()
[IO.File]::WriteAllText((Join-Path $outFull 'stdout.txt'),$stdout,[Text.UTF8Encoding]::new($false));[IO.File]::WriteAllText((Join-Path $outFull 'stderr.txt'),$stderr,[Text.UTF8Encoding]::new($false))
$receipt=[ordered]@{schema='abyss.gf03.resource-monitor.v1';memory_ceiling_bytes=$ceiling;sample_interval_ms=50;peak_sampled_working_set_bytes=$peak;peak_limit_exceeded=$refused;exit_code=$p.ExitCode;target_drive=[IO.Path]::GetPathRoot($exeFull);runtime_status=if($refused){'resource_refused'}elseif($p.ExitCode -eq 0){'completed'}else{'failed'}}
$receipt|ConvertTo-Json -Depth 5|Set-Content -LiteralPath (Join-Path $outFull 'RESOURCE-MONITOR.json') -Encoding utf8
if($refused){throw "Run stopped by 256 MiB working-set guard; failure receipt saved."};if($p.ExitCode -ne 0){throw "Runner failed with exit code $($p.ExitCode)."};Write-Output $stdout
