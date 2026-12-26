$ErrorActionPreference = "Stop"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\cap-hildi-ex-nihilo-a001\src"
$outDir = "C:\orraea-odin-target\cap-hildi-ex-nihilo-a001"
$kitsune = "C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"

if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
$outExe = Join-Path $outDir "cap_ex_nihilo_a001.exe"

Write-Host "[BUILD] Compiling CAP-HILDI-EX-NIHILO-a001 -> $outExe"
& $odin build $srcDir `
    -out:$outExe `
    "-collection:kitsune=$kitsune" `
    -o:speed `
    -microarch:native `
    -vet `
    -vet-nil-deref `
    -vet-uninitialized `
    -warnings-as-errors

if ($LASTEXITCODE -ne 0) {
    throw "Odin compilation failed with exit code $LASTEXITCODE"
}
$hash = (Get-FileHash -Algorithm SHA256 $outExe).Hash.ToLower()
$size = (Get-Item $outExe).Length
Write-Host "[BUILD] PASS: $outExe ($size B, SHA-256 $hash)"
