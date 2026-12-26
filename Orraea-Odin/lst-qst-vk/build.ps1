$ErrorActionPreference = 'Stop'
$pkg    = $PSScriptRoot
$target = 'C:\orraea-odin-target\lst-qst-vk'
$spvDir = Join-Path $target 'spv'
$exe    = Join-Path $target 'lst_qst_vk.exe'
New-Item -ItemType Directory -Force -Path $target, $spvDir | Out-Null

$glslc = (Get-Command glslc -ErrorAction Stop).Source
$sval  = (Get-Command spirv-val -ErrorAction Stop).Source

Write-Host '=== [1/4] Static Hygiene Scan (src/*.odin: 0 float, 0 do, 0 div/mod) ==='
$floatHits = 0; $doHits = 0; $divHits = 0; $modHits = 0
$floatRx = '\b(f16|f32|f64|float|complex32|complex64|complex128)\b'
$doRx = '\bdo\b'
Get-ChildItem -Path (Join-Path $pkg 'src') -Filter '*.odin' | ForEach-Object {
  $lines = Get-Content $_.FullName
  for ($i = 0; $i -lt $lines.Count; $i++) {
    $raw = ($lines[$i] -replace '//.*$', '')
    $ns  = ($raw -replace '"([^"\\]|\\.)*"', '""')
    if ($ns -match $floatRx) { Write-Host "FLOAT_HIT $($_.Name):$($i+1): $raw"; $floatHits++ }
    if ($ns -match $doRx)    { Write-Host "DO_HIT $($_.Name):$($i+1): $raw"; $doHits++ }
    if ($ns -match '/')      { Write-Host "DIV_HIT $($_.Name):$($i+1): $raw"; $divHits++ }
    if ($ns -match '%')      { Write-Host "MOD_HIT $($_.Name):$($i+1): $raw"; $modHits++ }
  }
}
Write-Host "STATIC_SCAN float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $modHits -ne 0) { throw "Static hygiene scan failed" }

Write-Host '=== [2/4] Compile & Validate Vulkan 1.3 SPIR-V Shaders ==='
Get-ChildItem -Path (Join-Path $pkg 'shaders') -Filter '*.comp' | Sort-Object Name | ForEach-Object {
  $spv = Join-Path $spvDir ($_.BaseName + '.spv')
  & $glslc --target-env=vulkan1.3 -O $_.FullName -o $spv
  if ($LASTEXITCODE -ne 0) { throw "glslc failed on $($_.Name)" }
  & $sval --target-env vulkan1.3 $spv
  if ($LASTEXITCODE -ne 0) { throw "spirv-val failed on $($_.Name)" }
  $sz = (Get-Item $spv).Length
  $h  = (Get-FileHash -Algorithm SHA256 $spv).Hash.ToLower()
  Write-Host "SPV_OK $($_.BaseName).spv bytes=$sz sha256=$h"
}

Write-Host '=== [3/4] Build CLI (bounds ON, strict vet, warnings-as-errors) ==='
$lab = Split-Path -Parent $pkg
& odin build (Join-Path $pkg 'cli') -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors "-collection:kitsune=$lab\kitsune-fst\src" "-out:$exe"
if ($LASTEXITCODE -ne 0) { throw "odin build lst-qst-vk failed: $LASTEXITCODE" }

Write-Host '=== [4/4] Run Bit-Exact Parity Audit & Crossover Benchmark ==='
& $exe --spv-dir $spvDir --out (Join-Path $target 'parity_and_bench.json')
if ($LASTEXITCODE -ne 0) { throw "lst_qst_vk run failed: $LASTEXITCODE" }
Write-Host "LST_QST_VK_OK exe=$exe"