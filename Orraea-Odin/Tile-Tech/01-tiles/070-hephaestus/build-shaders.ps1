param(
    [string]$OutDir = 'C:\orraea-odin-target\hephaestus\a001\spv'
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$ShaderDir = Join-Path $PSScriptRoot 'shaders'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$glslc = (Get-Command glslc -ErrorAction Stop).Source
$sval  = (Get-Command spirv-val -ErrorAction Stop).Source

$files = Get-ChildItem -LiteralPath $ShaderDir -Filter '*.comp' -File | Sort-Object Name
$count = 0
foreach ($f in $files) {
    $spv = Join-Path $OutDir ($f.BaseName + '.spv')
    & $glslc --target-env=vulkan1.3 -O $f.FullName -o $spv
    if ($LASTEXITCODE -ne 0) { throw "glslc failed on $($f.Name)" }
    & $sval --target-env vulkan1.3 $spv
    if ($LASTEXITCODE -ne 0) { throw "spirv-val failed on $($f.Name)" }
    $count++
    $sz = (Get-Item -LiteralPath $spv).Length
    $h  = (Get-FileHash -Algorithm SHA256 -LiteralPath $spv).Hash.ToLower()
    Write-Output "SPV_OK $($f.BaseName).spv bytes=$sz sha256=$h"
}
Write-Output "ALL_SHADERS_OK count=$count"
