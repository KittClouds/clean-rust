$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$out  = "C:\orraea-odin-target\auto-council-a002"
$kitsune = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
New-Item -ItemType Directory -Force -Path $out | Out-Null
$src = Get-ChildItem "$root\src\*.odin" | Get-Content -Raw
$clean = [regex]::Replace($src, '//[^\r\n]*', '')
$clean = [regex]::Replace($clean, '"(?:\\.|[^"\\])*"', '""')
$f_hits = ([regex]::Matches($clean, '\b(f16|f32|f64)\b')).Count
$d_hits = ([regex]::Matches($clean, '\bdo\b')).Count
"STATIC_SCAN float_hits=$f_hits do_hits=$d_hits"
& odin build "$root\cli" "-collection:kitsune=$kitsune" -out:"$out\ac2.exe" -o:speed
if ($LASTEXITCODE -ne 0) { exit 1 }
& "$out\ac2.exe" | Tee-Object "$out\run1.txt"
& "$out\ac2.exe" | Out-File "$out\run2.txt"
$a = (Get-FileHash "$out\run1.txt").Hash
$b = (Get-FileHash "$out\run2.txt").Hash
"DUAL_RUN_IDENTICAL=$($a -eq $b) sha256=$a"
