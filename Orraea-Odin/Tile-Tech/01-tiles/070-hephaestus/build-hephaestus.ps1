param(
    [string]$TargetRoot = 'C:\orraea-odin-target\hephaestus\a001'
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$HephDir = $PSScriptRoot
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$OrraeaDir = Split-Path -Parent $HephDir
$kitsuneCol = "-collection:kitsune=$(Join-Path $OrraeaDir 'kitsune-fst\src')"
New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null

# Strict hygiene: zero-do everywhere; zero-float in integer computational core & ALL GLSL shaders!
$doHits = 0; $floatHits = 0
foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $HephDir 'src'), (Join-Path $HephDir 'cli') -Filter '*.odin' -File)) {
    $lines = Get-Content -LiteralPath $f.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $raw = ($lines[$i] -replace '//.*$', '')
        $noStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
        if ($noStr -match '\bdo\b') { Write-Host "DO_HIT $($f.Name):$($i+1): $raw"; $doHits++ }
        if ($f.Name -eq 'h_cpu_ref.odin' -and $noStr -match '\b(f16|f32|f64|complex64|complex128)\b') { Write-Host "FLOAT_HIT $($f.Name):$($i+1): $raw"; $floatHits++ }
    }
}
foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $HephDir 'shaders') -Filter '*.comp' -File)) {
    $lines = Get-Content -LiteralPath $f.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $raw = ($lines[$i] -replace '//.*$', '')
        if ($raw -match '\b(float|double|vec2|vec3|vec4|dvec2|dvec3|dvec4|mat2|mat3|mat4|float16_t)\b') { Write-Host "GLSL_FLOAT_HIT $($f.Name):$($i+1): $raw"; $floatHits++ }
    }
}
Write-Output "HEPHAESTUS_HYGIENE float_hits=$floatHits do_hits=$doHits"
if ($doHits -ne 0 -or $floatHits -ne 0) { throw "Hygiene failed: do=$doHits float=$floatHits" }

$exe = Join-Path $TargetRoot 'hephaestus_a001.exe'
$args = @('build', (Join-Path $HephDir 'cli'), "-out:$exe", '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors', '-vet-packages:main,hephaestus', $kitsuneCol)
& $OdinExe @args
if ($LASTEXITCODE -ne 0) { throw "HEPHAESTUS build failed ($LASTEXITCODE)" }
Write-Output "BUILD_HEPHAESTUS_OK bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"
