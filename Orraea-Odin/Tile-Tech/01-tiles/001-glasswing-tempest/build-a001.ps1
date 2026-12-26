$ErrorActionPreference = 'Stop'
$repo    = 'C:\code land\clean-rust'
$pkg     = Join-Path $repo 'Orraea-Odin\glasswing-tempest'
$src     = Join-Path $pkg 'src'
$bridge  = Join-Path $pkg 'ocellus_bridge'
$cli     = Join-Path $pkg 'cli_a001'
$att     = Join-Path $pkg 'attempts\a001'
$cbwa    = Join-Path $repo 'Orraea-Odin\cbwa-v2\src'
$mn      = Join-Path $repo 'Orraea-Odin\mnemosyne-bc01\src'
$kitsune = Join-Path $repo 'Orraea-Odin\kitsune-fst\src'
$ocv2    = Join-Path $repo 'Orraea-Odin\orraea-eyes\ocellus_abi_v2'
$target  = if (Test-Path 'G:\') { 'G:\glasswing-tempest-target' } else { 'D:\glasswing-tempest-target' }
$exe     = Join-Path $target 'glasswing_tempest_a001.exe'
$cold    = Join-Path $target 'cold-h-a001'
$coldBad = Join-Path $target 'cold-h-a001-corrupt'
$r1      = Join-Path $target 'run-01'
$r2      = Join-Path $target 'run-02'

New-Item -ItemType Directory -Force -Path $target, $att, $r1, $r2 | Out-Null
Write-Host "TARGET_DIR=$target"

Write-Host '=== [1/6] Static hygiene scan (float_hits=0, bright_eye_hits=0, do_hits=0 in glasswing-tempest src/) ==='
$floatHits = 0
$brightHits = 0
$doHits = 0
$floatRx = '\b(f16|f32|f64|f16le|f32le|f64le|f16be|f32be|f64be|complex32|complex64|complex128|quaternion64|quaternion128|quaternion256|math\.sqrt|math\.sin|math\.cos|math\.log|math\.exp|math\.pow)\b'
$brightRx = '^\s*import\b.*\b(horizon_ocellus|folded_ocellus|wavefront_ocellus|bionic_chronos|bionic_penumbra|bionic_metasurface)\b'
$doRx = '\bdo\b'
Get-ChildItem -Path $src -Filter '*.odin' | ForEach-Object {
  $lines = Get-Content $_.FullName
  for ($idx = 0; $idx -lt $lines.Count; $idx++) {
    $raw = ($lines[$idx] -replace '//.*$', '')
    $codeNoStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
    if ($codeNoStr -match $floatRx) {
      Write-Host "FLOAT_HIT $($_.Name):$($idx+1): $raw"
      $floatHits++
    }
    if ($raw -match $brightRx) {
      Write-Host "BRIGHT_EYE_HIT $($_.Name):$($idx+1): $raw"
      $brightHits++
    }
    if ($codeNoStr -match $doRx) {
      Write-Host "DO_HIT $($_.Name):$($idx+1): $raw"
      $doHits++
    }
  }
}
Write-Host "STATIC_SCAN float_hits=$floatHits bright_eye_hits=$brightHits do_hits=$doHits"
if ($floatHits -ne 0 -or $brightHits -ne 0 -or $doHits -ne 0) { throw "Static hygiene scan failed" }

Write-Host '=== [2/6] odin test glasswing_tempest (bounds ON, strict vet, warnings-as-errors) ==='
& odin test $src "-collection:kitsune=$kitsune" "-collection:cbwa=$cbwa" "-collection:mn=$mn" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -warnings-as-errors -vet-packages:glasswing_tempest "-out:$target\gw_test.exe"
if ($LASTEXITCODE -ne 0) { throw "odin test glasswing_tempest failed: $LASTEXITCODE" }

Write-Host '=== [3/6] odin test ocellus_bridge (exact #assert vs frozen ocellus_abi_v2) ==='
& odin test $bridge "-collection:kitsune=$kitsune" "-collection:gw=$src" "-collection:cbwa=$cbwa" "-collection:mn=$mn" "-collection:ocellus_abi_v2=$ocv2" -o:speed -microarch:native -vet -warnings-as-errors -vet-packages:gw_ocellus_bridge "-out:$target\gw_bridge_test.exe"
if ($LASTEXITCODE -ne 0) { throw "odin test ocellus_bridge failed: $LASTEXITCODE" }

Write-Host '=== [4/6] odin build cli_a001 ==='
& odin build $cli "-collection:kitsune=$kitsune" "-collection:gw=$src" "-collection:cbwa=$cbwa" "-collection:mn=$mn" -o:speed -microarch:native -vet -warnings-as-errors "-out:$exe"
if ($LASTEXITCODE -ne 0) { throw "odin build cli_a001 failed: $LASTEXITCODE" }

Write-Host '=== [5/6] Dual-pass determinism (RUN-01 == RUN-02) ==='
& $exe --out-dir $r1
if ($LASTEXITCODE -ne 0) { throw "RUN-01 failed: $LASTEXITCODE" }
& $exe --out-dir $r2
if ($LASTEXITCODE -ne 0) { throw "RUN-02 failed: $LASTEXITCODE" }

$detFiles = @(
  'GATE-RECEIPT.json',
  'GLASSWING-TEMPEST-A001-V3.csv',
  'GLASSWING-TEMPEST-A001-V4.csv',
  'GLASSWING-TEMPEST-A001-OCELLUS.json',
  'GLASSWING-TEMPEST-A001-ETHOGRAM.json'
)
foreach ($fn in $detFiles) {
  $h1 = (Get-FileHash -Algorithm SHA256 (Join-Path $r1 $fn)).Hash.ToLower()
  $h2 = (Get-FileHash -Algorithm SHA256 (Join-Path $r2 $fn)).Hash.ToLower()
  Write-Host "$fn  RUN-01=$h1  RUN-02=$h2"
  if ($h1 -ne $h2) { throw "Determinism mismatch for ${fn}: $h1 != $h2" }
  Copy-Item -Force (Join-Path $r1 $fn) (Join-Path $att $fn)
}
Copy-Item -Force (Join-Path $r1 'GLASSWING-TEMPEST-A001-TIMING-SIDECAR.json') (Join-Path $att 'GLASSWING-TEMPEST-A001-TIMING-SIDECAR.json')

Write-Host '=== [6/6] Child-Process Cold-H Write / Verify / Corrupt (0x00020500) ==='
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

$exeHash = (Get-FileHash -Algorithm SHA256 $exe).Hash.ToLower()
$exeSize = (Get-Item $exe).Length
$recH = (Get-FileHash -Algorithm SHA256 (Join-Path $att 'GATE-RECEIPT.json')).Hash.ToLower()
$v3H  = (Get-FileHash -Algorithm SHA256 (Join-Path $att 'GLASSWING-TEMPEST-A001-V3.csv')).Hash.ToLower()
$v4H  = (Get-FileHash -Algorithm SHA256 (Join-Path $att 'GLASSWING-TEMPEST-A001-V4.csv')).Hash.ToLower()
$ocH  = (Get-FileHash -Algorithm SHA256 (Join-Path $att 'GLASSWING-TEMPEST-A001-OCELLUS.json')).Hash.ToLower()
$etH  = (Get-FileHash -Algorithm SHA256 (Join-Path $att 'GLASSWING-TEMPEST-A001-ETHOGRAM.json')).Hash.ToLower()
$coldLog = @(
  '{'
  '  "schema": "glasswing-tempest-a001-cold-h-v1",'
  "  `"binary_path`": `"$($exe -replace '\\','/')`","
  "  `"binary_bytes`": $exeSize,"
  "  `"binary_sha256`": `"$exeHash`","
  "  `"gate_receipt_sha256`": `"$recH`","
  "  `"v3_csv_sha256`": `"$v3H`","
  "  `"v4_csv_sha256`": `"$v4H`","
  "  `"ocellus_json_sha256`": `"$ocH`","
  "  `"ethogram_json_sha256`": `"$etH`","
  "  `"static_float_hits`": $floatHits,"
  "  `"static_bright_eye_hits`": $brightHits,"
  "  `"static_do_hits`": $doHits,"
  "  `"deterministic_match`": true,"
  "  `"cold_write_stdout`": `"$($cw -replace '"','\"')`","
  "  `"cold_verify_stdout`": `"$($cv -replace '"','\"')`","
  "  `"cold_corrupt_stdout`": `"$($cc -replace '"','\"')`""
  '}'
) -join "`n"
[System.IO.File]::WriteAllText((Join-Path $att 'GLASSWING-TEMPEST-A001-COLD-H.json'), $coldLog + "`n", (New-Object System.Text.UTF8Encoding($false)))
Write-Host "BUILD_AND_VERIFY_OK exe_sha256=$exeHash exe_bytes=$exeSize"
