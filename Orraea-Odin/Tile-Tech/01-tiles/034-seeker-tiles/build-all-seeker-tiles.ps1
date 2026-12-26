$ErrorActionPreference = 'Stop'; Set-StrictMode -Version Latest
$Root = $PSScriptRoot
$tiles = @(
    'sk_00_jester_echo',
    'sk_01_jesternomics',
    'sk_02_broodmother',
    'sk_03_abyss',
    'sk_04_aeon_c1',
    'sk_05_aeon_forge',
    'sk_06_arachne',
    'sk_07_exuvia',
    'sk_08_crown_dialectic',
    'sk_09_praxis',
    'sk_10_warper_lab',
    'sk_11_nullarbor'
)
foreach ($t in $tiles) {
    Write-Output "=== BUILDING $t ==="
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root "$t\build-a001.ps1")
    if ($LASTEXITCODE -ne 0) { throw "Tile $t failed with exit=$LASTEXITCODE" }
}
Write-Output "ALL_12_SEEKER_TILES_OK"
