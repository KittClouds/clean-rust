$ErrorActionPreference = 'Stop'
$repo    = 'C:\code land\clean-rust'
$pkg     = Join-Path $repo 'Orraea-Odin\mallabor-a002'
$src     = Join-Path $pkg 'src'
$cli     = Join-Path $pkg 'cli_a002'
$att     = Join-Path $pkg 'attempts\a002'
$kitsune = Join-Path $repo 'Orraea-Odin\kitsune-fst\src'
$target  = if (Test-Path 'G:\') { 'G:\mallabor-a002-target' } else { 'D:\mallabor-a002-target' }
$exe     = Join-Path $target 'mallabor_a002_cli.exe'
$cold    = Join-Path $target 'cold-h-a002'
$coldBad = Join-Path $target 'cold-h-a002-corrupt'
$r1      = Join-Path $target 'run-01'
$r2      = Join-Path $target 'run-02'

New-Item -ItemType Directory -Force -Path $target, $att, $r1, $r2 | Out-Null
Write-Host "TARGET_DIR=$target"

Write-Host '=== [1/5] odin test (bounds checks ON, -o:speed -microarch:native -vet) ==='
& odin test $src "-collection:kitsune=$kitsune" -o:speed -microarch:native -vet -vet-packages:mallabor_a002 "-out:$target\ml2_test.exe"
if ($LASTEXITCODE -ne 0) { throw "odin test failed: $LASTEXITCODE" }

Write-Host '=== [2/5] odin build cli_a002 ==='
& odin build $cli "-collection:kitsune=$kitsune" -o:speed -microarch:native -vet "-out:$exe"
if ($LASTEXITCODE -ne 0) { throw "odin build failed: $LASTEXITCODE" }

Write-Host '=== [3/5] Dual-pass determinism (RUN-01 == RUN-02) ==='
& $exe --out-dir $r1
if ($LASTEXITCODE -ne 0) { throw "RUN-01 failed: $LASTEXITCODE" }
& $exe --out-dir $r2
if ($LASTEXITCODE -ne 0) { throw "RUN-02 failed: $LASTEXITCODE" }

$detFiles = @(
  'GATE-RECEIPT.json',
  'MALLABOR-A002-ETHOGRAM.json',
  'MALLABOR-A002-ETHOGRAM.md',
  'MALLABOR-A002-EXPLORATION-LOG.json',
  'MALLABOR-A002-LEDGER.json',
  'MALLABOR-A002-HILLCLIMB-LOG.json',
  'MALLABOR-A002-HILLCLIMB-JOURNAL.jsonl'
)
foreach ($fn in $detFiles) {
  $h1 = (Get-FileHash -Algorithm SHA256 (Join-Path $r1 $fn)).Hash.ToLower()
  $h2 = (Get-FileHash -Algorithm SHA256 (Join-Path $r2 $fn)).Hash.ToLower()
  Write-Host "$fn  RUN-01=$h1  RUN-02=$h2"
  if ($h1 -ne $h2) { throw "Determinism mismatch for ${fn}: $h1 != $h2" }
  Copy-Item -Force (Join-Path $r1 $fn) (Join-Path $att $fn)
}
Copy-Item -Force (Join-Path $r1 'MALLABOR-A002-TIMING-SIDECAR.json') (Join-Path $att 'MALLABOR-A002-TIMING-SIDECAR.json')

Write-Host '=== [4/5] Child-Process Cold-H Write / Verify / Corrupt (censored life) ==='
$cw = & $exe --cold-dir $cold --cold-write
Write-Host $cw
if ($LASTEXITCODE -ne 0) { throw "cold-write failed: $LASTEXITCODE" }

$cv = & $exe --cold-dir $cold --cold-verify
Write-Host $cv
if ($LASTEXITCODE -ne 0) { throw "cold-verify failed: $LASTEXITCODE" }

if (Test-Path $coldBad) { Remove-Item -Recurse -Force $coldBad }
Copy-Item -Recurse -Force $cold $coldBad
$binPath = Join-Path $coldBad 'gen_0000.cold_H.bin'
$bytes = [System.IO.File]::ReadAllBytes($binPath)
$mid = [Math]::Floor($bytes.Length / 2)
$bytes[$mid] = $bytes[$mid] -bxor 0x55
[System.IO.File]::WriteAllBytes($binPath, $bytes)
$cc = & $exe --cold-dir $coldBad --cold-corrupt-verify
Write-Host $cc
if ($LASTEXITCODE -ne 0) { throw "cold-corrupt-verify failed: $LASTEXITCODE" }

Write-Host '=== [5/5] Write Cold-H JSON ==='
$exeHash = (Get-FileHash -Algorithm SHA256 $exe).Hash.ToLower()
$exeSize = (Get-Item $exe).Length
$recH = (Get-FileHash -Algorithm SHA256 (Join-Path $att 'GATE-RECEIPT.json')).Hash.ToLower()
$ethH = (Get-FileHash -Algorithm SHA256 (Join-Path $att 'MALLABOR-A002-ETHOGRAM.json')).Hash.ToLower()
$expH = (Get-FileHash -Algorithm SHA256 (Join-Path $att 'MALLABOR-A002-EXPLORATION-LOG.json')).Hash.ToLower()
$ledH = (Get-FileHash -Algorithm SHA256 (Join-Path $att 'MALLABOR-A002-LEDGER.json')).Hash.ToLower()
$coldLog = @(
  '{'
  '  "schema": "mallabor-a002-cold-h-v1",'
  "  `"binary_path`": `"$($exe -replace '\\','/')`","
  "  `"binary_bytes`": $exeSize,"
  "  `"binary_sha256`": `"$exeHash`","
  "  `"gate_receipt_sha256`": `"$recH`","
  "  `"ethogram_sha256`": `"$ethH`","
  "  `"exploration_log_sha256`": `"$expH`","
  "  `"ledger_sha256`": `"$ledH`","
  "  `"deterministic_match`": true,"
  "  `"cold_write_stdout`": `"$($cw -replace '"','\"')`","
  "  `"cold_verify_stdout`": `"$($cv -replace '"','\"')`","
  "  `"cold_corrupt_stdout`": `"$($cc -replace '"','\"')`""
  '}'
) -join "`n"
[System.IO.File]::WriteAllText((Join-Path $att 'MALLABOR-A002-COLD-H.json'), $coldLog + "`n", (New-Object System.Text.UTF8Encoding($false)))
Write-Host "BUILD_AND_VERIFY_OK exe_sha256=$exeHash exe_bytes=$exeSize"
