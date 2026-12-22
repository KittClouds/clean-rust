$ErrorActionPreference = 'Stop'
$repo    = 'C:\code land\clean-rust'
$v2      = Join-Path $repo 'Orraea-Odin\chronospindle\v2'
$att     = Join-Path $repo 'Orraea-Odin\chronospindle\attempts\v2'
$kitsune = Join-Path $repo 'Orraea-Odin\kitsune-fst\src'
$target  = 'C:\orraea-odin-target\chronospindle\v2'
$exe     = Join-Path $target 'chronospindle_v2.exe'
$r1      = Join-Path $target 'run-01'
$r2      = Join-Path $target 'run-02'

New-Item -ItemType Directory -Force -Path $target, $att, $r1, $r2 | Out-Null

# Static hygiene scan on v2/*.odin (float_hits=0, do_hits=0)
$floatHits = 0; $doHits = 0
$floatRx = '\b(f16|f32|f64|complex32|complex64|complex128|math\.sqrt|math\.sin|math\.cos|math\.log|math\.exp|math\.pow)\b'
$doRx = '\bdo\b'
Get-ChildItem -Path $v2 -Filter '*.odin' | ForEach-Object {
  $lines = Get-Content $_.FullName
  for ($i = 0; $i -lt $lines.Count; $i++) {
    $raw = ($lines[$i] -replace '//.*$', '')
    $ns = ($raw -replace '"([^"\\]|\\.)*"', '""')
    if ($ns -match $floatRx) { Write-Host "FLOAT_HIT $($_.Name):$($i+1)"; $floatHits++ }
    if ($ns -match $doRx) { Write-Host "DO_HIT $($_.Name):$($i+1)"; $doHits++ }
  }
}
Write-Host "V2_STATIC_SCAN float_hits=$floatHits do_hits=$doHits"
if ($floatHits -ne 0 -or $doHits -ne 0) { throw "v2 static scan failed" }

& odin build $v2 "-collection:kitsune=$kitsune" -o:speed -microarch:native -vet -warnings-as-errors "-out:$exe"
if ($LASTEXITCODE -ne 0) { throw "odin build v2 failed: $LASTEXITCODE" }

& $exe --out-dir $r1
if ($LASTEXITCODE -ne 0) { throw "v2 run-01 failed" }
& $exe --out-dir $r2
if ($LASTEXITCODE -ne 0) { throw "v2 run-02 failed" }

foreach ($fn in @('CHRONOSPINDLE-V2-RESULTS.csv', 'CHRONOSPINDLE-V2-RECEIPT.json')) {
  $h1 = (Get-FileHash -Algorithm SHA256 (Join-Path $r1 $fn)).Hash.ToLower()
  $h2 = (Get-FileHash -Algorithm SHA256 (Join-Path $r2 $fn)).Hash.ToLower()
  Write-Host "$fn  RUN-01=$h1  RUN-02=$h2"
  if ($h1 -ne $h2) { throw "v2 determinism mismatch: $fn" }
  Copy-Item -Force (Join-Path $r1 $fn) (Join-Path $att $fn)
}
Write-Host "V2_BUILD_AND_VERIFY_OK"
