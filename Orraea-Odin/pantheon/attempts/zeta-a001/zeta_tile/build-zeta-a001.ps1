$ErrorActionPreference = "Stop"

$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$TileRoot = "C:\code land\clean-rust\Orraea-Odin\pantheon\attempts\zeta-a001\zeta_tile"
$SrcDir = Join-Path $TileRoot "src"
$TestDir = Join-Path $TileRoot "tests"
$CliDir = Join-Path $TileRoot "cli"
$OutDir = "C:\orraea-odin-target\pantheon\runs\zeta-a001"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# 1. Strict source hygiene scan on src/*.odin (strip // comments before operator checks)
$floatHits = 0
$doHits = 0
$divHits = 0
Get-ChildItem -Path $SrcDir -Filter "*.odin" | ForEach-Object {
    $raw = Get-Content $_.FullName -Raw
    $code = [regex]::Replace($raw, "//.*", "")
    $floatHits += ([regex]::Matches($code, "\b(f16|f32|f64|f16le|f32le|f64le|f16be|f32be|f64be)\b")).Count
    $doHits += ([regex]::Matches($code, "\bdo\b")).Count
    $divHits += ([regex]::Matches($code, "[/%]")).Count
}
Write-Host ("HYGIENE src/*.odin: float_hits={0} do_hits={1} src_div_hits={2}" -f $floatHits, $doHits, $divHits)
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0) {
    throw "Hygiene check failed!"
}

# 2. Run Odin unit tests (bounds checks ON, strict vet, warnings-as-errors)
$TestExe = Join-Path $OutDir "zeta_tile_test.exe"
Write-Host "Running odin test..."
& $Odin test $TestDir `
    -out:$TestExe `
    -o:speed -microarch:native `
    -vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -disallow-do -warnings-as-errors `
    -vet-packages:zeta_tile,zeta_tile_tests
if ($LASTEXITCODE -ne 0) { throw "odin test failed ($LASTEXITCODE)" }

# 3. Build CLI binary
$Exe = Join-Path $OutDir "zeta_tile_a001.exe"
Write-Host "Building zeta_tile_a001.exe..."
& $Odin build $CliDir `
    -out:$Exe `
    -o:speed -microarch:native `
    -vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -disallow-do -warnings-as-errors `
    -vet-packages:zeta_tile,zeta_tile_cli
if ($LASTEXITCODE -ne 0) { throw "odin build failed ($LASTEXITCODE)" }

# 4. Dual deterministic parity runs (RUN-01 == RUN-02)
$P1 = Join-Path $OutDir "ZETA-TILE-PARITY-RUN01.json"
$P2 = Join-Path $OutDir "ZETA-TILE-PARITY-RUN02.json"
$PFinal = Join-Path $OutDir "ZETA-TILE-PARITY.json"
& $Exe --parity $P1
if ($LASTEXITCODE -ne 0) { throw "RUN-01 failed" }
& $Exe --parity $P2
if ($LASTEXITCODE -ne 0) { throw "RUN-02 failed" }
$H1 = (Get-FileHash $P1 -Algorithm SHA256).Hash.ToLower()
$H2 = (Get-FileHash $P2 -Algorithm SHA256).Hash.ToLower()
Write-Host ("DET_PARITY RUN01={0} RUN02={1} EQ={2}" -f $H1, $H2, ($H1 -eq $H2))
if ($H1 -ne $H2) { throw "Non-deterministic parity output!" }
Copy-Item -Force $P1 $PFinal
Remove-Item -Force $P1, $P2

# 5. Warm single-thread micro-benchmarks (external telemetry sidecar)
$BenchOut = Join-Path $OutDir "ZETA-TILE-TIMING.json"
& $Exe --bench $BenchOut
if ($LASTEXITCODE -ne 0) { throw "bench failed" }
Write-Host "BUILD+TEST+PARITY+BENCH OK"
