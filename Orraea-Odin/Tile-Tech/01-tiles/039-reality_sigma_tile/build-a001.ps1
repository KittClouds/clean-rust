$ErrorActionPreference = "Stop"
$src = "C:\code land\clean-rust\Orraea-Odin\reality_sigma_tile\src"
$cli = "C:\code land\clean-rust\Orraea-Odin\reality_sigma_tile\cli_a001"
$tgt = "C:\orraea-odin-target\reality-sigma-tile"
$exe = Join-Path $tgt "reality_sigma_tile_a001.exe"
$kit = "-collection:kitsune=C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
New-Item -ItemType Directory -Force -Path $tgt | Out-Null

$f = 0; $d = 0; $b = 0
foreach ($file in (Get-ChildItem $src -Filter "*.odin")) {
    foreach ($ln in (Get-Content $file.FullName)) {
        $c = (($ln -split "//")[0]) -replace '"[^"]*"', '""'
        if ($c -match "\b(f16|f32|f64)\b") { $f++ }
        if ($c -match "\bdo\b") { $d++ }
        if ($c -match "bright_eye|ocellus_abi_v2") { $b++ }
    }
}
Write-Output "RST_HYGIENE float_hits=$f do_hits=$d bright_eye_hits=$b"
if ($f + $d + $b -ne 0) { throw "RST HYGIENE FAILED" }

odin test $src $kit -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:(Join-Path $tgt "rst_test.exe")
if ($LASTEXITCODE -ne 0) { throw "odin test failed" }
odin build $cli $kit -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors -out:$exe
if ($LASTEXITCODE -ne 0) { throw "odin build failed" }
& $exe --out $tgt
if ($LASTEXITCODE -ne 0) { throw "reality_sigma_tile run failed" }

$flip = Join-Path $tgt "cold_flip"
Remove-Item -Recurse -Force $flip -ErrorAction SilentlyContinue
Copy-Item -Recurse (Join-Path $tgt "cold_h0") $flip
$bp = Join-Path $flip "gen_0000.cold_H.bin"
$bytes = [System.IO.File]::ReadAllBytes($bp)
$bytes[200] = $bytes[200] -bxor 0xFF
[System.IO.File]::WriteAllBytes($bp, $bytes)
& $exe --cold-verify $flip --horizon 0
$fc = $LASTEXITCODE
Write-Output "COLD_BYTE_FLIP_EXIT=$fc"
if ($fc -ne 4) { throw "Expected exit=4, got $fc" }
Write-Output ("RST_EXE bytes=" + (Get-Item $exe).Length + " sha256=" + (Get-FileHash -Algorithm SHA256 $exe).Hash.ToLower())
