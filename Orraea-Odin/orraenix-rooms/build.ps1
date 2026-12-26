# Builds the Odin side of the two notebook rooms. The definition it embeds is in program-infrastructure\orraenix-rooms-v01.
param([string]$Out = "C:\orraea-odin-target\orraenix-rooms", [string]$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe")
$ErrorActionPreference = "Stop"
New-Item -ItemType Directory -Force $Out | Out-Null
& $Odin build "$PSScriptRoot\src" "-out:$Out\orraenix-rooms-odin.exe" -o:speed -microarch:native -vet -vet-packages:orraenix_rooms "-extra-linker-flags:/LIBPATH:C:\orraea-odin-target"
exit $LASTEXITCODE
