param([string]$OutDir = 'D:\\orraenix-r08-live\\odin-library-mirror\\bin')
$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$Odin = 'C:\\Tools\\Odin\\dev-2026-12\\odin.exe'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
& $Odin build (Join-Path $PSScriptRoot 'src') `
  "-out:$OutDir\orraenix-mirror.exe" `
  "-collection:orraea_memory=$Repo\Orraea-Odin\orraea-memory\src" `
  '-extra-linker-flags:/LIBPATH:C:\orraea-odin-target' `
  -o:speed -microarch:native -vet -vet-packages:orraenix_mirror
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
