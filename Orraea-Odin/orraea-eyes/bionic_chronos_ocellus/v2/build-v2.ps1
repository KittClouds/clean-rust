param(
    [string]$TargetRoot = 'C:\orraea-odin-target\orraea-eyes\bionic-chronos-ocellus\a001\v2'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$V2Root    = $PSScriptRoot
$EyesRoot  = Split-Path -Parent (Split-Path -Parent $V2Root)
$OdinExe   = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe = (Get-Command python).Source
New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null

$doHits = 0; $floatHits = 0
$floatRx = '\b(f16|f32|f64|complex64|complex128|math\.sqrt|math\.sin|math\.cos|math\.log|math\.exp|math\.pow)\b'
foreach ($f in (Get-ChildItem -LiteralPath $V2Root -Filter '*.odin' -File)) {
    $lines = Get-Content -LiteralPath $f.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $raw = ($lines[$i] -replace '//.*$', '')
        $noStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
        if ($noStr -match '\bdo\b') { Write-Host "DO_HIT $($f.Name):$($i+1)"; $doHits++ }
        if ($noStr -match $floatRx) { Write-Host "FLOAT_HIT $($f.Name):$($i+1)"; $floatHits++ }
    }
}
if ($doHits -ne 0 -or $floatHits -ne 0) { throw "V2 hygiene failed: do=$doHits float=$floatHits" }
Write-Output "V2_HYGIENE float_hits=0 do_hits=0"

$kitsuneCol = "-collection:kitsune=$(Join-Path $EyesRoot 'wave2_bedrock\kitsune-fst\src')"
$testExe = Join-Path $TargetRoot 'bionic_chronos_v2_tests.exe'
$o1 = Join-Path $TargetRoot 'v2.out'; $e1 = Join-Path $TargetRoot 'v2.err'
$p = Start-Process -FilePath $OdinExe -ArgumentList @('test', "`"$V2Root`"", "-out:`"$testExe`"", '-keep-executable', '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors', '-vet-packages:bionic_chronos_v2', "`"$kitsuneCol`"") -WorkingDirectory $EyesRoot -NoNewWindow -Wait -PassThru -RedirectStandardOutput $o1 -RedirectStandardError $e1
$log = (Get-Content -Raw $o1) + "`n" + (Get-Content -Raw $e1)
if ($p.ExitCode -ne 0 -or $log -notmatch 'All tests were successful') { throw "V2 tests failed:`n$log" }
Write-Output $log.Trim()

$vOut = & $PythonExe @('-B', (Join-Path $V2Root 'verify_v2.py'))
[System.IO.File]::WriteAllText((Join-Path $TargetRoot 'BIONIC-CHRONOS-V2-ORACLE-VERIFY.json'), ($vOut -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))
Write-Output ($vOut -join "`n")
Write-Output 'BIONIC-CHRONOS-V2 PASS'
