param([string]$TargetRoot = 'C:\orraea-odin-target\phase-warper-tile\a001')
$ErrorActionPreference = 'Stop'; Set-StrictMode -Version Latest
$Root = $PSScriptRoot; $Orraea = Split-Path -Parent $Root
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$cbwaSrc = Join-Path $Orraea 'cbwa-v2\src'; $mnSrc = Join-Path $Orraea 'mnemosyne-bc01\src'; $kitSrc = Join-Path $Orraea 'kitsune-fst\src'
$Attempts = Join-Path $Root 'attempts\a001'
New-Item -ItemType Directory -Force -Path $TargetRoot, $Attempts | Out-Null

# 1. Verify zero floats, zero `do`, zero bright-eye!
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
Write-Output "PWT_HYGIENE float_hits=$f do_hits=$d bright_eye_hits=$b"
if ($f -ne 0 -or $d -ne 0 -or $b -ne 0) { throw "Hygiene failed!" }

$tExe = Join-Path $TargetRoot 'pwt_test.exe'
$pt = Start-Process -FilePath $OdinExe -ArgumentList @('test',"`"$(Join-Path $Root 'src')`"", "-out:`"$tExe`"", '-keep-executable', "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"", '-o:speed','-microarch:native','-vet','-vet-nil-deref','-vet-uninitialized','-vet-atomic-access','-warnings-as-errors','-vet-packages:phase_warper_tile') -WorkingDirectory $Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'test.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'test.err.txt')
if ($pt.ExitCode -ne 0) { throw "odin test failed:`n$(Get-Content -Raw (Join-Path $TargetRoot 'test.err.txt'))" }
Write-Output (Get-Content -Raw (Join-Path $TargetRoot 'test.err.txt'))

$exe = Join-Path $TargetRoot 'phase_warper_tile_a001.exe'
$pb = Start-Process -FilePath $OdinExe -ArgumentList @('build',"`"$(Join-Path $Root 'cli_a001')`"", "-out:`"$exe`"", "-collection:kitsune=`"$kitSrc`"", "-collection:cbwa=`"$cbwaSrc`"", "-collection:mn=`"$mnSrc`"", '-o:speed','-microarch:native','-vet','-vet-nil-deref','-vet-uninitialized','-vet-atomic-access','-warnings-as-errors','-vet-packages:main') -WorkingDirectory $Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $TargetRoot 'build.out.txt') -RedirectStandardError (Join-Path $TargetRoot 'build.err.txt')
if ($pb.ExitCode -ne 0) { throw "build failed:`n$(Get-Content -Raw (Join-Path $TargetRoot 'build.err.txt'))" }
Write-Output "PWT_BUILD_OK bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"

$r1 = Join-Path $TargetRoot 'run1'; $r2 = Join-Path $TargetRoot 'run2'
New-Item -ItemType Directory -Force -Path $r1,$r2 | Out-Null
& $exe $r1; if ($LASTEXITCODE -ne 0) { throw "RUN-01 failed" }
& $exe $r2; if ($LASTEXITCODE -ne 0) { throw "RUN-02 failed" }
$h1 = (Get-FileHash -Algorithm SHA256 (Join-Path $r1 'PWT-A001-RECEIPT.json')).Hash.ToLower()
$h2 = (Get-FileHash -Algorithm SHA256 (Join-Path $r2 'PWT-A001-RECEIPT.json')).Hash.ToLower()
if ($h1 -ne $h2) { throw "DET MISMATCH" }
Copy-Item -Force (Join-Path $r1 'PWT-A001-RECEIPT.json') (Join-Path $Attempts 'PWT-A001-RECEIPT.json')
Copy-Item -Force (Join-Path $r1 'PWT-A001-BENCH.csv') (Join-Path $Attempts 'PWT-A001-BENCH.csv')
Write-Output "PWT_DET_OK PWT-A001-RECEIPT.json sha256=$h1"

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
Write-Output "PWT_COLD_BYTEFLIP_REFUSED exit=$($pc.ExitCode)"

# Verify Seeker's phase-warper/src hashes UNCHANGED!
$want = @{
    'pw_boxes.odin'    = 'bd5ff87d0b8947f7b0e46a36334abc737e294e6f6e5a408b4408b0163fe4010b'
    'pw_crucible.odin' = '4793c22a39d33ecbdd022294e0980bf6a362b7b503dbeb14fd2cc85d70bc5af1'
    'pw_ettin.odin'    = '3f1f44593314da1e244a7753a2e1dc67b60aa33e6a18b58affad311b61ba8acc'
    'pw_mirror.odin'   = 'a876f65b90dd8cfa323d60401b048285470abfbd74d87a0564b7477dd310b868'
    'pw_staging.odin'  = 'ab219dede79c4d4989251a525775f196f177b41a8b02a75af288a3b1aefde019'
    'pw_test.odin'     = '8082632736d74e0adba33d65db328900044dfe27fbd23daec45cf9f93e30b9ea'
    'pw_warper.odin'   = '8c41de5202ac08fa3f999297c6f4c38ec3f5323b8b41eb7485a596ef46123cbf'
}
$pwOk = $true
foreach ($k in $want.Keys) {
    $got = (Get-FileHash -Algorithm SHA256 (Join-Path $Orraea "phase-warper\src\$k")).Hash.ToLower()
    if ($got -ne $want[$k]) { Write-Output "SEEKER_CHANGED:$k"; $pwOk = $false }
}
Write-Output "SEEKER_PHASE_WARPER_UNTOUCHED=$pwOk"
if (-not $pwOk) { throw "Seeker organ modified!" }
Get-Content -Raw (Join-Path $Attempts 'PWT-A001-RECEIPT.json')
Get-Content -Raw (Join-Path $Attempts 'PWT-A001-BENCH.csv')
