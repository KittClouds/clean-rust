param([string]$Out = 'C:\orraea-odin-target\napkin\a001', [string]$Shaders = (Join-Path $PSScriptRoot 'shaders'))
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path (Join-Path $Out 'spv') | Out-Null
foreach ($f in Get-ChildItem -LiteralPath $Shaders -Filter '*.comp' -File) {
    $spv = Join-Path $Out "spv\$($f.BaseName).spv"
    & glslc --target-env=vulkan1.3 -O $f.FullName -o $spv
    if ($LASTEXITCODE -ne 0) { throw "glslc failed on $($f.Name)" }
    & spirv-val --target-env vulkan1.3 $spv
    if ($LASTEXITCODE -ne 0) { throw "spirv-val failed on $($f.Name)" }
}
$exe = Join-Path $Out 'napkin.exe'
& 'C:\Tools\Odin\dev-2026-12\odin.exe' build (Join-Path $PSScriptRoot 'cli') "-out:$exe" -o:speed -microarch:native -vet -warnings-as-errors '-vet-packages:main,napkin' "-collection:kitsune=$(Join-Path (Split-Path -Parent $PSScriptRoot) 'kitsune-fst\src')"
if ($LASTEXITCODE -ne 0) { throw 'odin build failed' }
Write-Output "BUILD_OK $((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"
