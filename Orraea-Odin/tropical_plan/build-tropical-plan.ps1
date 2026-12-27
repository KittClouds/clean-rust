param([string]$Attempt='a001')
$ErrorActionPreference='Stop'
if ($Attempt -notmatch '^a[0-9]+$') {throw 'Invalid attempt'}
$base="C:\orraea-odin-target\tropical_plan\$Attempt"
New-Item -ItemType Directory -Path $base | Out-Null
Set-Location $PSScriptRoot
$odin='C:\Tools\Odin\dev-2026-12\odin.exe'
& $odin version | Set-Content "$base\compiler.txt"
& $odin build cli "-out:$base\plan.exe" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -thread-count:1 2>&1 | Tee-Object "$base\build.log"
if ($LASTEXITCODE) {throw 'Build failed'}
foreach ($name in 'run1','run2') {
 $dir=New-Item -ItemType Directory -Path "$base\$name"
 Push-Location $dir.FullName
 try {
  $proc=Start-Process "$base\plan.exe" -WindowStyle Hidden -PassThru -RedirectStandardOutput "$dir\tropical_plan_run_raw.json" -RedirectStandardError "$dir\stderr.txt"
  $peak=0
  while (!$proc.HasExited) {
   $proc.Refresh()
   $peak=[Math]::Max([long]$peak,[long]$proc.PeakWorkingSet64)
   if ($peak -gt 512MB -or $proc.CPU -gt 30) {$proc.Kill(); throw 'Resource limit'}
   Start-Sleep -Milliseconds 5
  }
  $proc.WaitForExit()
  "$peak $($proc.CPU) $($proc.ExitCode)" | Set-Content stats.txt
  Get-Content stderr.txt
  if ($proc.ExitCode) {throw 'Execution failed'}
 } finally {Pop-Location}
}
if (Test-Path oracles/verify_tropical_plan.py) {
 python -B oracles/verify_tropical_plan.py $base
 if ($LASTEXITCODE) {throw 'Verification failed'}
}
