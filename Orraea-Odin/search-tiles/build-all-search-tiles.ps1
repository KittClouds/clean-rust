$ErrorActionPreference = 'Stop'; Set-StrictMode -Version Latest
$Root = $PSScriptRoot
$tiles = @(
    'st_00_kitsune_fst',
    'st_01_dragonfly_x',
    'st_02_dragonfly_spanner',
    'st_03_syve'
)
foreach ($t in $tiles) {
    Write-Output "=== BUILDING $t ==="
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root "$t\build-a001.ps1")
    if ($LASTEXITCODE -ne 0) { throw "Tile $t failed with exit=$LASTEXITCODE" }
    Write-Output "TILE_OK $t ms=$($sw.ElapsedMilliseconds)"
}
Write-Output "ALL_4_SEARCH_TILES_OK"
