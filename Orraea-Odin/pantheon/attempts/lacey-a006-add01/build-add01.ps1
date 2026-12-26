$ErrorActionPreference = "Stop"
$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$Root = "C:\code land\clean-rust\Orraea-Odin\pantheon\attempts\lacey-a006-add01"
$SrcDir = Join-Path $Root "src"
$TestDir = Join-Path $Root "tests"
$CliDir = Join-Path $Root "cli"
$OutDir = "C:\orraea-odin-target\pantheon\runs\lacey-a006-add01"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# Strict hygiene scan on src/*.odin
$floatHits = 0; $doHits = 0; $divHits = 0
Get-ChildItem -Path $SrcDir -Filter "*.odin" | ForEach-Object {
    $raw = Get-Content $_.FullName -Raw
    $code = [regex]::Replace($raw, "//.*", "")
    $code = [regex]::Replace($code, '"[^"]*"', '""')
    $floatHits += ([regex]::Matches($code, "\b(f16|f32|f64|complex64|complex128)\b")).Count
    $doHits += ([regex]::Matches($code, "\bdo\b")).Count
    $divHits += ([regex]::Matches($code, "[/%]")).Count
}
Write-Host ("ADD01 HYGIENE src/*.odin: float_hits={0} do_hits={1} src_div_hits={2}" -f $floatHits, $doHits, $divHits)
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0) { throw "Hygiene failed" }

$TestExe = Join-Path $OutDir "add01_test.exe"
& $Odin test $TestDir -out:$TestExe -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -disallow-do -warnings-as-errors -vet-packages:zeta_tile_a002,lacey_a006_add01,lacey_a006_add01_tests
if ($LASTEXITCODE -ne 0) { throw "odin test failed" }

$Exe = Join-Path $OutDir "lacey_a006_add01.exe"
& $Odin build $CliDir -out:$Exe -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -disallow-do -warnings-as-errors -vet-packages:zeta_tile_a002,lacey_a006_add01,lacey_a006_add01_cli
if ($LASTEXITCODE -ne 0) { throw "odin build failed" }

# Dual deterministic transition replay check (RUN01 == RUN02)
$T1 = Join-Path $OutDir "TRANS-RUN01.json"
$T2 = Join-Path $OutDir "TRANS-RUN02.json"
& $Exe --trans $T1; if ($LASTEXITCODE -ne 0) { throw "trans1 failed" }
& $Exe --trans $T2; if ($LASTEXITCODE -ne 0) { throw "trans2 failed" }
$H1 = (Get-FileHash $T1 -Algorithm SHA256).Hash.ToLower()
$H2 = (Get-FileHash $T2 -Algorithm SHA256).Hash.ToLower()
Write-Host ("DET_TRANS RUN01={0} RUN02={1} EQ={2}" -f $H1, $H2, ($H1 -eq $H2))
if ($H1 -ne $H2) { throw "Non-deterministic transitions" }
Copy-Item -Force $T1 (Join-Path $OutDir "TRANSITIONS-ODIN.json")
Remove-Item -Force $T1, $T2

& $Exe --m02 (Join-Path $OutDir "M02-HIER-ODIN.json")
if ($LASTEXITCODE -ne 0) { throw "m02 failed" }
Write-Host "ADD01 BUILD+TEST+DET+M02+TRANS OK"
