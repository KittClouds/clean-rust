param(
    [string]$TargetRoot = 'C:\orraea-odin-target\reality-sigma\a001'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PkgRoot  = $PSScriptRoot
$SrcDir   = Join-Path $PkgRoot 'src'
$CliDir   = Join-Path $PkgRoot 'cli'
$OdinExe  = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$Target   = $TargetRoot
New-Item -ItemType Directory -Force -Path $Target | Out-Null

function Run-Step([string]$Name, [string]$Exe, [string[]]$ArgsList, [string]$WorkDir) {
    $outLog = Join-Path $Target "$Name.stdout.txt"
    $errLog = Join-Path $Target "$Name.stderr.txt"
    $argStr = ($ArgsList | ForEach-Object { '"' + $_.Replace('"', '\"') + '"' }) -join ' '
    $t0 = [System.Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process -FilePath $Exe -ArgumentList $argStr -WorkingDirectory $WorkDir -NoNewWindow -Wait -PassThru -RedirectStandardOutput $outLog -RedirectStandardError $errLog
    $t0.Stop()
    $o = if (Test-Path -LiteralPath $outLog) { Get-Content -Raw -LiteralPath $outLog } else { '' }
    $e = if (Test-Path -LiteralPath $errLog) { Get-Content -Raw -LiteralPath $errLog } else { '' }
    if ($p.ExitCode -ne 0) {
        throw "Step '$Name' failed ($($p.ExitCode)):`n$o`n$e"
    }
    Write-Host "STEP $Name OK ($([math]::Round($t0.Elapsed.TotalSeconds, 3))s)"
    return "$o`n$e"
}

Write-Output '=== [1/4] Static zero-float & zero-do hygiene scan (src/) ==='
$floatHits = 0
$doHits = 0
$floatRx = '\b(f16|f32|f64|f16le|f32le|f64le|f16be|f32be|f64be|complex32|complex64|complex128|quaternion64|quaternion128|quaternion256|math\.sqrt|math\.sin|math\.cos|math\.log|math\.exp|math\.pow)\b'
$doRx = '\bdo\b'
Get-ChildItem -LiteralPath $SrcDir -Filter '*.odin' -File | ForEach-Object {
    $lines = Get-Content -LiteralPath $_.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $raw = ($lines[$i] -replace '//.*$', '')
        $noStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
        if ($noStr -match $floatRx) { Write-Output "FLOAT_HIT $($_.Name):$($i+1): $raw"; $floatHits++ }
        if ($noStr -match $doRx)    { Write-Output "DO_HIT $($_.Name):$($i+1): $raw"; $doHits++ }
    }
}
Write-Output "HYGIENE float_hits=$floatHits do_hits=$doHits"
if ($floatHits -ne 0 -or $doHits -ne 0) { throw 'Static hygiene scan failed' }

Write-Output '=== [2/4] odin test reality_sigma (bounds ON, strict vet, warnings-as-errors) ==='
$testExe = Join-Path $Target 'reality_sigma_test.exe'
$tOut = Run-Step 'test-reality-sigma' $OdinExe @(
    'test', $SrcDir, "-out:$testExe", '-keep-executable',
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access', '-disallow-do',
    '-warnings-as-errors', '-vet-packages:reality_sigma'
) $PkgRoot
if ($tOut -notmatch 'All tests were successful') { throw "Tests did not report success:`n$tOut" }
Write-Output $tOut.Trim()

Write-Output '=== [3/4] odin build reality_sigma CLI ==='
$cliExe = Join-Path $Target 'reality_sigma.exe'
$null = Run-Step 'build-reality-sigma-cli' $OdinExe @(
    'build', $CliDir, "-out:$cliExe",
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access', '-disallow-do',
    '-warnings-as-errors'
) $PkgRoot

Write-Output '=== [4/4] Golden-trace parity + experiments (G3..G10) ==='
$exeHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $cliExe).Hash.ToLower()
$exeBytes = (Get-Item -LiteralPath $cliExe).Length
Write-Output "CLI_READY bytes=$exeBytes sha256=$exeHash"
