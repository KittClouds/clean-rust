param([ValidateSet(5)][int]$Reps=5)
$ErrorActionPreference='Stop'
Push-Location "$PSScriptRoot/.."
try {
  $bin='D:/genesis-odin-syve-span-a021/bin'
  if(Test-Path 'SYVE-SPAN-RECEIPT.json'){throw 'Preserve a021. Use a separate fresh attempt directory.'}
  & 'C:/Tools/Odin/dev-2026-12/odin.exe' build bench/main.odin -file "-out:$bin/main.exe" -o:speed -microarch:native -vet -vet-packages:syve_span
  if($LASTEXITCODE){throw 'Build failed'}
  foreach($stage in 'fuzz','scale','real'){
    $driver=if($stage -eq 'real'){'graded'}else{'run'}
    python -B "scripts/$driver.py" $stage
    if($LASTEXITCODE){throw "$stage failed"}
  }
  python -B scripts/report.py report
  if($LASTEXITCODE){throw 'report failed'}
}finally{Pop-Location}
