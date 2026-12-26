$ErrorActionPreference = 'Stop'; Set-StrictMode -Version Latest
$Root = $PSScriptRoot
$tiles = @(
    'eye_00_folded_motion',
    'eye_01_horizon_scale',
    'eye_02_wavefront_art',
    'eye_03_blind_scout',
    'eye_04_dialectic',
    'eye_05_fiber_time',
    'eye_06_physical_page',
    'eye_07_bionic_chronos',
    'eye_08_bionic_penumbra',
    'eye_09_bionic_metasurface',
    'eye_10_quantum_mind'
)
foreach ($t in $tiles) {
    Write-Output "=== BUILDING $t ==="
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root "$t\build-a001.ps1")
    if ($LASTEXITCODE -ne 0) { throw "Tile $t failed with exit=$LASTEXITCODE" }
}
Write-Output "ALL_11_EYE_TILES_OK"
