param([string]$TargetRoot = 'C:\orraea-odin-target\search-tiles\st_00_kitsune_fst\a001')
$ErrorActionPreference = 'Stop'; Set-StrictMode -Version Latest
$Root = $PSScriptRoot; $Orraea = Split-Path -Parent (Split-Path -Parent $Root)
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$cbwaSrc = Join-Path $Orraea 'cbwa-v2\src'; $mnSrc = Join-Path $Orraea 'mnemosyne-bc01\src'; $kitSrc = Join-Path $Orraea 'kitsune-fst\src'
$Attempts = Join-Path $Root 'attempts\a001'
New-Item -ItemType Directory -Force -Path $TargetRoot, $Attempts | Out-Null

# Hygiene: 0 `do` everywhere, 0 float tokens in every file of this tile.
$doHits = 0; $floatHits = 0
foreach ($sub in @('src','cli_a001')) {
    Get-ChildItem -LiteralPath (Join-Path $Root $sub) -Filter '*.odin' | Sort-Object Name | ForEach-Object {
        $lines = Get-Content -LiteralPath $_.FullName
        $fd = 0; $ff = 0
        for ($i=0; $i -lt $lines.Count; $i++) {
            $raw = ($lines[$i] -replace '"([^"\\]|\\.)*"','""') -replace '//.*$',''
            if ($raw -match '\bdo\b') { Write-Output "DO:$($_.Name):$($i+1)"; $fd++ }
            if ($raw -match '\b(f16|f32|f64|float|complex32|complex64|complex128)\b') { Write-Output "FLOAT:$($_.Name):$($i+1)"; $ff++ }
        }
        Write-Output "SKF_HYGIENE_FILE $sub\$($_.Name) float=$ff do=$fd"
        $doHits += $fd; $floatHits += $ff
    }
}
Write-Output "SKF_HYGIENE float_hits=$floatHits do_hits=$doHits"
if ($floatHits -ne 0 -or $doHits -ne 0) { throw "Hygiene failed!" }

$cols = @("-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"")
$vet = @('-o:speed','-microarch:native','-vet','-vet-nil-deref','-vet-uninitialized','-vet-atomic-access','-warnings-as-errors')

$tExe = Join-Path $TargetRoot 'skf_test.exe'
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$pt = Start-Process -FilePath $OdinExe -ArgumentList (@('test',"`"$(Join-Path $Root 'src')`"", "-out:`"$tExe`"", '-keep-executable') + $cols + $vet + @('-vet-packages:st_kitsune_fst')) -WorkingDirectory $Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'test.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'test.err.txt')
$sw.Stop()
if ($pt.ExitCode -ne 0) { throw "odin test failed:`n$(Get-Content -Raw (Join-Path $TargetRoot 'test.out.txt'))`n$(Get-Content -Raw (Join-Path $TargetRoot 'test.err.txt'))" }
Write-Output "SKF_TEST_MS=$($sw.ElapsedMilliseconds)"
Write-Output (Get-Content -Raw (Join-Path $TargetRoot 'test.err.txt'))

$exe = Join-Path $TargetRoot 'st_00_kitsune_fst_a001.exe'
$pb = Start-Process -FilePath $OdinExe -ArgumentList (@('build',"`"$(Join-Path $Root 'cli_a001')`"", "-out:`"$exe`"") + $cols + $vet + @('-vet-packages:main')) -WorkingDirectory $Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'build.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'build.err.txt')
if ($pb.ExitCode -ne 0) { throw "build failed:`n$(Get-Content -Raw (Join-Path $TargetRoot 'build.out.txt'))`n$(Get-Content -Raw (Join-Path $TargetRoot 'build.err.txt'))" }
Write-Output "SKF_BUILD_OK bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"

$r1 = Join-Path $TargetRoot 'run1'; $r2 = Join-Path $TargetRoot 'run2'
New-Item -ItemType Directory -Force -Path $r1,$r2 | Out-Null
& $exe $r1; if ($LASTEXITCODE -ne 0) { throw "RUN-01 failed" }
& $exe $r2; if ($LASTEXITCODE -ne 0) { throw "RUN-02 failed" }
$h1 = (Get-FileHash -Algorithm SHA256 (Join-Path $r1 'SKF-A001-RECEIPT.json')).Hash.ToLower()
$h2 = (Get-FileHash -Algorithm SHA256 (Join-Path $r2 'SKF-A001-RECEIPT.json')).Hash.ToLower()
if ($h1 -ne $h2) { throw "DET MISMATCH" }
Copy-Item -Force (Join-Path $r1 'SKF-A001-RECEIPT.json') (Join-Path $Attempts 'SKF-A001-RECEIPT.json')
Copy-Item -Force (Join-Path $r1 'SKF-A001-BENCH.csv') (Join-Path $Attempts 'SKF-A001-BENCH.csv')
Write-Output "SKF_DET_OK SKF-A001-RECEIPT.json sha256=$h1"

# Donor defect SKF-D1 kills the process, so it is probed in child processes: 64 atoms (control) and 65.
$probeLines = @()
foreach ($n in @(64,65)) {
    $po = Join-Path $TargetRoot "probe_$n.out.txt"; $pe = Join-Path $TargetRoot "probe_$n.err.txt"
    $pp = Start-Process -FilePath $exe -ArgumentList @('--probe-atoms',"$n") -NoNewWindow -Wait -PassThru -RedirectStandardOutput $po -RedirectStandardError $pe
    $probeLines += "probe_atoms n=$n exit=$($pp.ExitCode)"
    $probeLines += @(Get-Content -LiteralPath $po)
    $probeLines += @(Get-Content -LiteralPath $pe)
    if ($n -eq 64 -and $pp.ExitCode -ne 0) { throw "probe control (64 atoms) failed: exit=$($pp.ExitCode)" }
    if ($n -eq 65 -and $pp.ExitCode -eq 0) { throw "SKF-D1 no longer reproduces; update the tile" }
}
$probeLines | Set-Content -LiteralPath (Join-Path $Attempts 'SKF-A001-PROBE.txt') -Encoding ascii
$probeLines | Write-Output

foreach ($hz in @(0,1,32)) {
    $cd = Join-Path $TargetRoot "cold_h_$hz"
    Write-Output (& $exe --cold-write $cd $hz)
    if ($LASTEXITCODE -ne 0) { throw "cold-write $hz failed" }
    Write-Output (& $exe --cold-verify $cd $hz)
    if ($LASTEXITCODE -ne 0) { throw "cold-verify $hz failed" }
    Write-Output (& $exe --cold-tamper $cd $hz)
    if ($LASTEXITCODE -ne 0) { throw "cold-tamper $hz failed" }
}
$cdir = Join-Path $TargetRoot 'cold_h_32_corrupt'
if (Test-Path $cdir) { Remove-Item -Recurse -Force $cdir }
Copy-Item -Recurse -Force (Join-Path $TargetRoot 'cold_h_32') $cdir
$bp = Join-Path $cdir 'gen_0000.cold_H.bin'; $by = [System.IO.File]::ReadAllBytes($bp); $by[$by.Length-17] = $by[$by.Length-17] -bxor 0x55; [System.IO.File]::WriteAllBytes($bp,$by)
$pc = Start-Process -FilePath $exe -ArgumentList @('--cold-verify',"`"$cdir`"",'32') -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'cor.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'cor.err.txt')
if ($pc.ExitCode -ne 4) { throw "byteflip not refused with exit 4: exit=$($pc.ExitCode)" }
Write-Output "SKF_COLD_BYTEFLIP_REFUSED exit=$($pc.ExitCode)"
Get-Content -Raw (Join-Path $Attempts 'SKF-A001-RECEIPT.json')
Get-Content -Raw (Join-Path $Attempts 'SKF-A001-BENCH.csv')
