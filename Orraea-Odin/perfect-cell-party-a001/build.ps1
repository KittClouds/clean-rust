$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$out  = "C:\orraea-odin-target\perfect-cell-party-a001"
New-Item -ItemType Directory -Force -Path $out | Out-Null
$src = Get-ChildItem "$root\src\*.odin" | Get-Content -Raw
$hits = @{ float = ([regex]::Matches($src, '\b(f16|f32|f64)\b')).Count; do = ([regex]::Matches($src, '\bdo\b')).Count }
"STATIC_SCAN float_hits=$($hits.float) do_hits=$($hits.do)"
& odin build "$root\cli" -out:"$out\party.exe" -o:speed -disallow-do
if ($LASTEXITCODE -ne 0) { exit 1 }
& "$out\party.exe" | Tee-Object "$out\run1.txt"
& "$out\party.exe" | Out-File "$out\run2.txt"
$a = (Get-FileHash "$out\run1.txt").Hash; $b = (Get-FileHash "$out\run2.txt").Hash
"DUAL_RUN_IDENTICAL=$($a -eq $b) sha256=$a"
