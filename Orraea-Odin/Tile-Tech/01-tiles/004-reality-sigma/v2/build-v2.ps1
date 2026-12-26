param(
    [string]$TargetRoot = 'C:\orraea-odin-target\reality-sigma\a001\v2'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$V2Root = $PSScriptRoot
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe = (Get-Command python).Source
New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null

$floatHits = 0; $doHits = 0
$floatRx = '\b(f16|f32|f64|complex64|complex128|math\.sqrt|math\.sin|math\.cos|math\.log|math\.exp|math\.pow)\b'
Get-ChildItem -LiteralPath $V2Root -Filter '*.odin' -File | ForEach-Object {
    $lines = Get-Content -LiteralPath $_.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $raw = ($lines[$i] -replace '//.*$', '')
        $noStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
        if ($noStr -match $floatRx) { Write-Output "FLOAT_HIT $($_.Name):$($i+1): $raw"; $floatHits++ }
        if ($noStr -match '\bdo\b') { Write-Output "DO_HIT $($_.Name):$($i+1): $raw"; $doHits++ }
    }
}
Write-Output "V2_HYGIENE float_hits=$floatHits do_hits=$doHits"
if ($floatHits -ne 0 -or $doHits -ne 0) { throw 'V2 hygiene scan failed' }

$testExe = Join-Path $TargetRoot 'sigma_v2_test.exe'
$o1 = Join-Path $TargetRoot 't.out'; $e1 = Join-Path $TargetRoot 't.err'
$p = Start-Process -FilePath $OdinExe -ArgumentList @('test', "`"$V2Root`"", "-out:`"$testExe`"", '-keep-executable', '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized', '-vet-atomic-access', '-disallow-do', '-warnings-as-errors', '-vet-packages:reality_sigma_v2') -WorkingDirectory $V2Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput $o1 -RedirectStandardError $e1
$tLog = (Get-Content -Raw $o1) + "`n" + (Get-Content -Raw $e1)
if ($p.ExitCode -ne 0 -or $tLog -notmatch 'All tests were successful') { throw "V2 tests failed:`n$tLog" }
Write-Output $tLog.Trim()

# Build CLI into separate subdir so main.odin doesn't clash with package reality_sigma_v2 test!
$cliDir = Join-Path $V2Root 'cli'
$cliExe = Join-Path $TargetRoot 'sigma_v2.exe'
$o2 = Join-Path $TargetRoot 'b.out'; $e2 = Join-Path $TargetRoot 'b.err'
$p2 = Start-Process -FilePath $OdinExe -ArgumentList @('build', "`"$cliDir`"", "-out:`"$cliExe`"", '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized', '-vet-atomic-access', '-disallow-do', '-warnings-as-errors') -WorkingDirectory $V2Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput $o2 -RedirectStandardError $e2
if ($p2.ExitCode -ne 0) { throw "V2 CLI build failed:`n$(Get-Content -Raw $o2)`n$(Get-Content -Raw $e2)" }

$resJson = Join-Path $TargetRoot 'REALITY-SIGMA-V2-RESULTS.json'
$t0 = [System.Diagnostics.Stopwatch]::StartNew()
& $cliExe $resJson
if ($LASTEXITCODE -ne 0) { throw "V2 CLI failed ($LASTEXITCODE)" }
$t0.Stop()
Write-Output "V2 CLI DONE ($([math]::Round($t0.Elapsed.TotalSeconds, 3))s)"

$vOut = & $PythonExe @('-B', (Join-Path $V2Root 'verify_v2.py'), $resJson)
[System.IO.File]::WriteAllText((Join-Path $TargetRoot 'REALITY-SIGMA-V2-ORACLE-VERIFY.json'), ($vOut -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))
Write-Output ($vOut -join "`n")
Write-Output (Get-Content -Raw $resJson)
