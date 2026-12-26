$ErrorActionPreference = 'Stop'
$repo    = 'C:\code land\clean-rust'
$pkg     = Join-Path $repo 'Orraea-Odin\chronospindle'
$src     = Join-Path $pkg 'src'
$bridge  = Join-Path $pkg 'ocellus_bridge'
$cli     = Join-Path $pkg 'cli_a001'
$att     = Join-Path $pkg 'attempts\a001'
$oracle  = Join-Path $pkg 'oracles\verify_cs.py'
$cbwa    = Join-Path $repo 'Orraea-Odin\cbwa-v2\src'
$mn      = Join-Path $repo 'Orraea-Odin\mnemosyne-bc01\src'
$kitsune = Join-Path $repo 'Orraea-Odin\kitsune-fst\src'
$gw      = Join-Path $repo 'Orraea-Odin\glasswing-tempest\src'
$ocv2    = Join-Path $repo 'Orraea-Odin\orraea-eyes\ocellus_abi_v2'
$target  = 'C:\orraea-odin-target\chronospindle\a001'
$exe     = Join-Path $target 'chronospindle_a001.exe'
$cold    = Join-Path $target 'cold-h-a001'
$coldBad = Join-Path $target 'cold-h-a001-corrupt'
$r1      = Join-Path $target 'run-01'
$r2      = Join-Path $target 'run-02'

New-Item -ItemType Directory -Force -Path $target, $att, $r1, $r2 | Out-Null
Write-Host "TARGET_DIR=$target"

Write-Host '=== [1/8] Frozen Predecessor Custody Check ==='
$a001Src = (Get-FileHash -Algorithm SHA256 (Join-Path $repo 'Orraea-Odin\glasswing-tempest\attempts\a001\GLASSWING-TEMPEST-A001-SOURCE-MANIFEST.json')).Hash.ToLower()
$a001Art = (Get-FileHash -Algorithm SHA256 (Join-Path $repo 'Orraea-Odin\glasswing-tempest\attempts\a001\GLASSWING-TEMPEST-A001-ARTIFACT-MANIFEST.json')).Hash.ToLower()
$a002Src = (Get-FileHash -Algorithm SHA256 (Join-Path $repo 'Orraea-Odin\glasswing-tempest-a002\attempts\a002\GLASSWING-TEMPEST-A002-SOURCE-MANIFEST.json')).Hash.ToLower()
$a002Art = (Get-FileHash -Algorithm SHA256 (Join-Path $repo 'Orraea-Odin\glasswing-tempest-a002\attempts\a002\GLASSWING-TEMPEST-A002-ARTIFACT-MANIFEST.json')).Hash.ToLower()
$ml2Art  = (Get-FileHash -Algorithm SHA256 (Join-Path $repo 'Orraea-Odin\mallabor-a002\attempts\a002\MALLABOR-A002-ARTIFACT-MANIFEST.json')).Hash.ToLower()
$fovMan  = (Get-FileHash -Algorithm SHA256 (Join-Path $repo 'Orraea-Odin\fang-of-victory\FANG-OF-VICTORY-MANIFEST.json')).Hash.ToLower()
$ocv2Sha = (Get-FileHash -Algorithm SHA256 (Join-Path $ocv2 'ocellus_abi_v2.odin')).Hash.ToLower()
$walSha  = (Get-FileHash -Algorithm SHA256 (Join-Path $mn 'wal_frontier.odin')).Hash.ToLower()
if ($a001Src -ne '1b5bf7ec60febf9ef67c81bccb029fdd7a3ade93bbc2550f1045e46d66b9a819') { throw "gw a001 src mismatch: $a001Src" }
if ($a001Art -ne '3ee304f43b9d6c25a4b6901a5810828a922d2ee8d060236a52d330beaaf6ef2d') { throw "gw a001 art mismatch: $a001Art" }
if ($a002Src -ne '213e8635476c988874a3bd3c21f7bc037ec2a0d70fad48c419bf2b00608189f5') { throw "gw a002 src mismatch: $a002Src" }
if ($a002Art -ne '09218705140b37bda667cbe97aa852ba6e044fc662b33f6eab94d868f201c16d') { throw "gw a002 art mismatch: $a002Art" }
if ($ml2Art  -ne '5addc58656a20942029a45cd66479fa4d3d6a2f02722a1a47d21c320be07a110') { throw "mallabor-a002 art mismatch: $ml2Art" }
if ($fovMan  -ne '5a9b988d11d1d0b8f313452a3148d41a3e0a1721eb1efa0b2e7c7ba61f8f976a') { throw "fang-of-victory mismatch: $fovMan" }
if ($ocv2Sha -ne 'fee121b877d7f5dea735858fe8303313a1f6251904c1ca7935792c421ec2da89') { throw "ocellus_abi_v2 mismatch: $ocv2Sha" }
if ($walSha  -ne 'afadc2eeb2ebf902e845fa2fccb0b2534f241bf97072db3225a13abce1f1423d') { throw "wal_frontier mismatch: $walSha" }
Write-Host 'CUSTODY_OK=true (8 pinned frozen anchors verified)'

Write-Host '=== [2/8] Static hygiene scan (float_hits=0, bright_eye_hits=0, do_hits=0 in src/) ==='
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
    if ($codeNoStr -match $floatRx) { Write-Host "FLOAT_HIT $($_.Name):$($idx+1): $raw"; $floatHits++ }
    if ($raw -match $brightRx) { Write-Host "BRIGHT_EYE_HIT $($_.Name):$($idx+1): $raw"; $brightHits++ }
    if ($codeNoStr -match $doRx) { Write-Host "DO_HIT $($_.Name):$($idx+1): $raw"; $doHits++ }
  }
}
Write-Host "STATIC_SCAN float_hits=$floatHits bright_eye_hits=$brightHits do_hits=$doHits"
if ($floatHits -ne 0 -or $brightHits -ne 0 -or $doHits -ne 0) { throw "Static hygiene scan failed" }

Write-Host '=== [3/8] odin test chronospindle (bounds ON, strict vet, warnings-as-errors) ==='
& odin test $src "-collection:kitsune=$kitsune" -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -warnings-as-errors -vet-packages:chronospindle "-out:$target\cs_test.exe"
if ($LASTEXITCODE -ne 0) { throw "odin test chronospindle failed: $LASTEXITCODE" }

Write-Host '=== [4/8] odin test ocellus_bridge (exact #assert vs frozen ocellus_abi_v2) ==='
& odin test $bridge "-collection:kitsune=$kitsune" -o:speed -microarch:native -vet -warnings-as-errors -vet-packages:cs_ocellus_bridge "-out:$target\cs_bridge_test.exe"
if ($LASTEXITCODE -ne 0) { throw "odin test ocellus_bridge failed: $LASTEXITCODE" }

Write-Host '=== [5/8] odin build cli_a001 ==='
& odin build $cli "-collection:kitsune=$kitsune" -o:speed -microarch:native -vet -warnings-as-errors "-out:$exe"
if ($LASTEXITCODE -ne 0) { throw "odin build cli_a001 failed: $LASTEXITCODE" }

Write-Host '=== [6/8] Dual-pass determinism (RUN-01 == RUN-02) ==='
& $exe --out-dir $r1
if ($LASTEXITCODE -ne 0) { throw "RUN-01 failed: $LASTEXITCODE" }
& $exe --out-dir $r2
if ($LASTEXITCODE -ne 0) { throw "RUN-02 failed: $LASTEXITCODE" }

$detFiles = @(
  'GATE-RECEIPT.json',
  'CHRONOSPINDLE-A001-RESULTS.csv',
  'CHRONOSPINDLE-A001-VERNALIS-Q16.csv',
  'CHRONOSPINDLE-A001-OCELLUS.json',
  'CHRONOSPINDLE-A001-ETHOGRAM.json'
)
foreach ($fn in $detFiles) {
  $h1 = (Get-FileHash -Algorithm SHA256 (Join-Path $r1 $fn)).Hash.ToLower()
  $h2 = (Get-FileHash -Algorithm SHA256 (Join-Path $r2 $fn)).Hash.ToLower()
  Write-Host "$fn  RUN-01=$h1  RUN-02=$h2"
  if ($h1 -ne $h2) { throw "Determinism mismatch for ${fn}: $h1 != $h2" }
  Copy-Item -Force (Join-Path $r1 $fn) (Join-Path $att $fn)
}
Copy-Item -Force (Join-Path $r1 'CHRONOSPINDLE-A001-TIMING-SIDECAR.json') (Join-Path $att 'CHRONOSPINDLE-A001-TIMING-SIDECAR.json')

Write-Host '=== [7/8] Child-Process Cold-H Write / Verify / Corrupt (0x00020500) ==='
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

Write-Host '=== [8/8] Clean-room Python Fraction Oracle Verifier ==='
python -I -B $oracle $att
if ($LASTEXITCODE -ne 0) { throw "verify_cs.py failed: $LASTEXITCODE" }

$exeHash = (Get-FileHash -Algorithm SHA256 $exe).Hash.ToLower()
$exeSize = (Get-Item $exe).Length
$coldLog = @(
  '{'
  '  "schema": "chronospindle-a001-cold-h-v1",'
  "  `"binary_path`": `"$($exe -replace '\\','/')`","
  "  `"binary_bytes`": $exeSize,"
  "  `"binary_sha256`": `"$exeHash`","
  "  `"static_float_hits`": $floatHits,"
  "  `"static_bright_eye_hits`": $brightHits,"
  "  `"static_do_hits`": $doHits,"
  "  `"deterministic_match`": true,"
  "  `"cold_write_stdout`": `"$($cw -replace '"','\"')`","
  "  `"cold_verify_stdout`": `"$($cv -replace '"','\"')`","
  "  `"cold_corrupt_stdout`": `"$($cc -replace '"','\"')`""
  '}'
) -join "`n"
[System.IO.File]::WriteAllText((Join-Path $att 'CHRONOSPINDLE-A001-COLD-H.json'), $coldLog + "`n", (New-Object System.Text.UTF8Encoding($false)))
Write-Host "BUILD_AND_VERIFY_OK exe_sha256=$exeHash exe_bytes=$exeSize"
