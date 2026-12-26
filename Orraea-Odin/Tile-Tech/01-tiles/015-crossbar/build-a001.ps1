param([string]$TargetRoot = 'C:\orraea-odin-target\crossbar\a001')
$ErrorActionPreference = 'Stop'; Set-StrictMode -Version Latest
$Root = $PSScriptRoot; $Orraea = Split-Path -Parent $Root
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'; $PythonExe = (Get-Command python).Source
$cbwaSrc = Join-Path $Orraea 'cbwa-v2\src'; $mnSrc = Join-Path $Orraea 'mnemosyne-bc01\src'; $kitSrc = Join-Path $Orraea 'kitsune-fst\src'
$Attempts = Join-Path $Root 'attempts\a001'
New-Item -ItemType Directory -Force -Path $TargetRoot, $Attempts | Out-Null

$f=0; $d=0; $b=0
foreach ($sub in @('src','cli_a001')) {
    Get-ChildItem -LiteralPath (Join-Path $Root $sub) -Filter '*.odin' | ForEach-Object {
        $lines = Get-Content -LiteralPath $_.FullName
        for ($i=0; $i -lt $lines.Count; $i++) {
            $raw = ($lines[$i] -replace '//.*$','') -replace '"([^"\\]|\\.)*"','""'
            if ($raw -match '\b(f16|f32|f64|float|complex32|complex64|complex128)\b') { Write-Output "FLOAT:$($_.Name):$($i+1)"; $f++ }
            if ($raw -match '\bdo\b') { Write-Output "DO:$($_.Name):$($i+1)"; $d++ }
            if ($raw -match '\b(bright_eye|alpha_eye|physical_eye|dynamic_eye)\b') { Write-Output "BRIGHT:$($_.Name):$($i+1)"; $b++ }
        }
    }
}
Write-Output "CB_HYGIENE float_hits=$f do_hits=$d bright_eye_hits=$b"
if ($f -ne 0 -or $d -ne 0 -or $b -ne 0) { throw "Hygiene failed!" }

$tExe = Join-Path $TargetRoot 'cb_test.exe'
$pt = Start-Process -FilePath $OdinExe -ArgumentList @('test',"`"$(Join-Path $Root 'src')`"", "-out:`"$tExe`"", '-keep-executable', "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"", '-o:speed','-microarch:native','-vet','-vet-nil-deref','-vet-uninitialized','-vet-atomic-access','-warnings-as-errors','-vet-packages:crossbar') -WorkingDirectory $Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'test.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'test.err.txt')
if ($pt.ExitCode -ne 0) { throw "odin test failed:`n$(Get-Content -Raw (Join-Path $TargetRoot 'test.err.txt'))" }
Write-Output (Get-Content -Raw (Join-Path $TargetRoot 'test.err.txt'))

$exe = Join-Path $TargetRoot 'crossbar_a001.exe'
$pb = Start-Process -FilePath $OdinExe -ArgumentList @('build',"`"$(Join-Path $Root 'cli_a001')`"", "-out:`"$exe`"", "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"", '-o:speed','-microarch:native','-vet','-vet-nil-deref','-vet-uninitialized','-vet-atomic-access','-warnings-as-errors','-vet-packages:main') -WorkingDirectory $Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'build.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'build.err.txt')
if ($pb.ExitCode -ne 0) { throw "build failed:`n$(Get-Content -Raw (Join-Path $TargetRoot 'build.err.txt'))" }
Write-Output "CB_BUILD_OK bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"

$r1 = Join-Path $TargetRoot 'run1'; $r2 = Join-Path $TargetRoot 'run2'
New-Item -ItemType Directory -Force -Path $r1,$r2 | Out-Null
& $exe $r1; if ($LASTEXITCODE -ne 0) { throw "RUN-01 failed" }
& $exe $r2; if ($LASTEXITCODE -ne 0) { throw "RUN-02 failed" }
foreach ($fn in @('CB-A001-RECEIPT.json','CB-A001-ROUTER.csv')) {
    $h1 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $r1 $fn)).Hash.ToLower()
    $h2 = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $r2 $fn)).Hash.ToLower()
    if ($h1 -ne $h2) { throw "DET MISMATCH $fn" }
    Copy-Item -Force (Join-Path $r1 $fn) (Join-Path $TargetRoot $fn)
    Copy-Item -Force (Join-Path $r1 $fn) (Join-Path $Attempts $fn)
    Write-Output "CB_DET_OK $fn sha256=$h1"
}
Copy-Item -Force (Join-Path $r1 'CB-A001-BENCH.csv') (Join-Path $Attempts 'CB-A001-BENCH.csv')

foreach ($hz in @(0,1,32)) {
    $cd = Join-Path $TargetRoot "cold_h_$hz"
    Write-Output (& $exe --cold-write $cd $hz)
    Write-Output (& $exe --cold-verify $cd $hz)
    Write-Output (& $exe --cold-tamper $cd $hz)
}
$cdir = Join-Path $TargetRoot 'cold_h_32_corrupt'
if (Test-Path $cdir) { Remove-Item -Recurse -Force $cdir }
Copy-Item -Recurse -Force (Join-Path $TargetRoot 'cold_h_32') $cdir
$bp = Join-Path $cdir 'gen_0000.cold_H.bin'; $by = [System.IO.File]::ReadAllBytes($bp); $by[$by.Length-17] = $by[$by.Length-17] -bxor 0x55; [System.IO.File]::WriteAllBytes($bp,$by)
$pc = Start-Process -FilePath $exe -ArgumentList @('--cold-verify',"`"$cdir`"",'32') -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'cor.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'cor.err.txt')
if ($pc.ExitCode -eq 0) { throw "byteflip not refused" }
Write-Output "CB_COLD_BYTEFLIP_REFUSED exit=$($pc.ExitCode)"

$vo = & $PythonExe @('-B',(Join-Path $Root 'oracles\verify_cb.py'),$TargetRoot); $vc = $LASTEXITCODE
$vt = ($vo -join "`n") + "`n"
[System.IO.File]::WriteAllText((Join-Path $Attempts 'CB-A001-ORACLE-VERIFY.json'),$vt,[System.Text.UTF8Encoding]::new($false))
Write-Output $vt; if ($vc -ne 0) { throw "oracle failed" }
