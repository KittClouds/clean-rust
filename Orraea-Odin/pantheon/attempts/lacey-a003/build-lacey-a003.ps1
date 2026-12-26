param(
    [string]$TargetRoot = 'C:\orraea-odin-target\pantheon\runs\lacey-a003'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$AttemptDir = $PSScriptRoot
$PantheonDir = Split-Path -Parent (Split-Path -Parent $AttemptDir)
$OrraeaDir  = Split-Path -Parent $PantheonDir
$OdinExe    = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$kitsuneCol = "-collection:kitsune=$(Join-Path $OrraeaDir 'kitsune-fst\src')"
New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null

# Strict hygiene: zero-float & zero-do across src/ and cli/, AND zero-div/mod across src/!
$doHits = 0; $floatHits = 0; $divHits = 0
$floatRx = '\b(f16|f32|f64|complex64|complex128|math\.sqrt|math\.sin|math\.cos|math\.log|math\.exp|math\.pow)\b'
foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $AttemptDir 'src'), (Join-Path $AttemptDir 'cli') -Filter '*.odin' -File)) {
    $isSrc = ($f.Directory.Name -eq 'src')
    $lines = Get-Content -LiteralPath $f.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $raw = ($lines[$i] -replace '//.*$', '')
        $noStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
        if ($noStr -match '\bdo\b') { Write-Host "DO_HIT $($f.Name):$($i+1): $raw"; $doHits++ }
        if ($noStr -match $floatRx) { Write-Host "FLOAT_HIT $($f.Name):$($i+1): $raw"; $floatHits++ }
        if ($isSrc -and $noStr -match '(\s/\s|\s%\s|/=|%=)') { Write-Host "DIV_HIT $($f.Name):$($i+1): $raw"; $divHits++ }
    }
}
Write-Output "LACEY_A003_HYGIENE float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits"
if ($doHits -ne 0 -or $floatHits -ne 0 -or $divHits -ne 0) {
    throw "Hygiene failed: do=$doHits float=$floatHits src_div=$divHits"
}

$exe = Join-Path $TargetRoot 'pantheon_lacey_a003.exe'
$bOut = Join-Path $TargetRoot 'build.stdout.txt'
$bErr = Join-Path $TargetRoot 'build.stderr.txt'
$flags = @(
    'build', (Join-Path $AttemptDir 'cli'), "-out:$exe",
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access',
    '-warnings-as-errors', '-vet-packages:main,lacey_a003', $kitsuneCol
)
$argStr = ($flags | ForEach-Object { '"' + $_.Replace('"', '\"') + '"' }) -join ' '
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$p = Start-Process -FilePath $OdinExe -ArgumentList $argStr -WorkingDirectory $AttemptDir -NoNewWindow -Wait -PassThru -RedirectStandardOutput $bOut -RedirectStandardError $bErr
$sw.Stop()
if ($p.ExitCode -ne 0) {
    throw "Build failed ($($p.ExitCode)):`n$(Get-Content -Raw $bOut)`n$(Get-Content -Raw $bErr)"
}
Write-Output "BUILD_OK ($([math]::Round($sw.Elapsed.TotalSeconds, 3))s) bytes=$((Get-Item -LiteralPath $exe).Length) sha256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLower())"

$sw2 = [System.Diagnostics.Stopwatch]::StartNew()
& $exe $TargetRoot
if ($LASTEXITCODE -ne 0) { throw "pantheon_lacey_a003.exe failed ($LASTEXITCODE)" }
$sw2.Stop()
Write-Output "RUN_OK ($([math]::Round($sw2.Elapsed.TotalSeconds, 3))s)"
