param(
    [string]$TargetRoot = 'C:\orraea-odin-target\orraea-eyes\copy-wheel-ocellus\a001'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PkgRoot    = $PSScriptRoot
$EyesRoot   = Split-Path -Parent $PkgRoot
$OrraeaRoot = Split-Path -Parent $EyesRoot
$OdinExe    = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe  = (Get-Command python).Source
$LogDir     = Join-Path $TargetRoot 'build-logs'
New-Item -ItemType Directory -Force -Path $TargetRoot, $LogDir | Out-Null

function Get-Sha256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

# CW-G0: Verify ABI v2 + 70/70 wave2_bedrock + fang-of-victory frozen manifest!
if ((Get-Sha256 (Join-Path $EyesRoot 'ocellus_abi_v2\ocellus_abi_v2.odin')) -ne 'fee121b877d7f5dea735858fe8303313a1f6251904c1ca7935792c421ec2da89') {
    throw 'Predecessor mismatch: ocellus_abi_v2.odin'
}
if ((Get-Sha256 'C:\orraea-odin-target\orraea-eyes\ocellus-abi\a002\OCELLUS-ABI-A002-RECEIPT.json') -ne '1de71ad1fa6b70363fd8d216e3c52611304463d2553da0d9617faada6800e432') {
    throw 'Predecessor mismatch: OCELLUS-ABI-A002-RECEIPT.json'
}
if ((Get-Sha256 (Join-Path $OrraeaRoot 'fang-of-victory\FANG-OF-VICTORY-MANIFEST.json')) -ne '5a9b988d11d1d0b8f313452a3148d41a3e0a1721eb1efa0b2e7c7ba61f8f976a') {
    throw 'Predecessor mismatch: FANG-OF-VICTORY-MANIFEST.json'
}
$bedRels = @('cbwa-v2\src', 'mnemosyne-bc01\src', 'dragonfly-spanner\src', 'kitsune-trace\src', 'kitsune-fst\src')
$bedChecked = 0
foreach ($rel in $bedRels) {
    $origDir = Join-Path $OrraeaRoot $rel
    $liftDir = Join-Path $EyesRoot (Join-Path 'wave2_bedrock' $rel)
    $origFiles = Get-ChildItem -LiteralPath $origDir -File | Sort-Object Name
    $liftFiles = Get-ChildItem -LiteralPath $liftDir -File | Sort-Object Name
    if ($origFiles.Count -ne $liftFiles.Count) { throw "Bedrock count mismatch in $rel" }
    for ($i = 0; $i -lt $origFiles.Count; $i++) {
        if ((Get-Sha256 $origFiles[$i].FullName) -ne (Get-Sha256 $liftFiles[$i].FullName)) {
            throw "Bedrock SHA-256 mismatch: $rel\$($origFiles[$i].Name)"
        }
        $bedChecked++
    }
}

# Zero-`do` check across copy_wheel_ocellus src/ and cli/
$doHits = @()
foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $PkgRoot 'src'), (Join-Path $PkgRoot 'cli') -Filter '*.odin' -File)) {
    $matches = Select-String -LiteralPath $f.FullName -Pattern '(^|[\s;])do(\s|$)' | Where-Object { $_.Line -notmatch '^\s*//' }
    if ($matches) { $doHits += $matches }
}
if ($doHits.Count -gt 0) { throw "Zero-do violation: $($doHits | Out-String)" }
Write-Output "CW-G0 custody verified: ABI v2 + fang-of-victory + $bedChecked/70 bedrock identical + zero do"

$kitsuneCol = "-collection:kitsune=$(Join-Path $EyesRoot 'wave2_bedrock\kitsune-fst\src')"
$flags = @(
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access',
    '-warnings-as-errors', '-vet-packages:copy_wheel_ocellus', $kitsuneCol
)
$cliFlags = @(
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access',
    '-warnings-as-errors', '-vet-packages:main', $kitsuneCol
)

$RunStats = [System.Collections.Generic.List[object]]::new()
function Invoke-Tracked([string]$Name, [string]$Exe, [string[]]$Arguments) {
    $outFile = Join-Path $LogDir "$Name.stdout.txt"
    $errFile = Join-Path $LogDir "$Name.stderr.txt"
    $argStr = ($Arguments | ForEach-Object { '"' + $_.Replace('"', '\"') + '"' }) -join ' '
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $proc = Start-Process -FilePath $Exe -ArgumentList $argStr -WorkingDirectory $EyesRoot `
        -NoNewWindow -PassThru -RedirectStandardOutput $outFile -RedirectStandardError $errFile
    $null = $proc.Handle
    $peakRss = 0L
    while (-not $proc.HasExited) {
        try {
            $s = Get-Process -Id $proc.Id -ErrorAction Stop
            if ($s.WorkingSet64 -gt $peakRss) { $peakRss = [long]$s.WorkingSet64 }
        } catch { }
        Start-Sleep -Milliseconds 10
        $proc.Refresh()
    }
    $proc.WaitForExit(); $sw.Stop(); $proc.Refresh()
    $cpuSec = 0.0
    try { if ($null -ne $proc.TotalProcessorTime) { $cpuSec = [double]$proc.TotalProcessorTime.TotalSeconds } } catch { }
    $entry = [ordered]@{
        name = $Name; exit_code = $proc.ExitCode
        cpu_seconds = [Math]::Round($cpuSec, 6)
        wall_seconds = [Math]::Round($sw.Elapsed.TotalSeconds, 6)
        peak_rss_bytes_sampled = $peakRss
    }
    $RunStats.Add($entry)
    if ($proc.ExitCode -ne 0) {
        $o = if (Test-Path -LiteralPath $outFile) { Get-Content -Raw -LiteralPath $outFile } else { '' }
        $e = if (Test-Path -LiteralPath $errFile) { Get-Content -Raw -LiteralPath $errFile } else { '' }
        throw "Step '$Name' failed ($($proc.ExitCode)):`n$o`n$e"
    }
}

$srcDir  = Join-Path $PkgRoot 'src'
$cliDir  = Join-Path $PkgRoot 'cli'
$testExe = Join-Path $TargetRoot 'copy_wheel_ocellus_tests.exe'
Invoke-Tracked 'test-copy-wheel' $OdinExe (@('test', $srcDir) + $flags + @("-out:$testExe", '-keep-executable'))
$testLog = (Get-Content -Raw -LiteralPath (Join-Path $LogDir 'test-copy-wheel.stdout.txt')) +
           (Get-Content -Raw -LiteralPath (Join-Path $LogDir 'test-copy-wheel.stderr.txt'))
if ($testLog -notmatch 'All tests were successful') { throw "Tests failed:`n$testLog" }

$cliExe = Join-Path $TargetRoot 'copy_wheel_ocellus.exe'
Invoke-Tracked 'build-copy-wheel-cli' $OdinExe (@('build', $cliDir, "-out:$cliExe") + $cliFlags)

$runA = Join-Path $TargetRoot 'COPY-WHEEL-OCELLUS-A001-FUNCTIONAL-run-a.json'
$runB = Join-Path $TargetRoot 'COPY-WHEEL-OCELLUS-A001-FUNCTIONAL-RECEIPT.json'
Invoke-Tracked 'functional-run-a' $cliExe @('--functional', $runA)
Invoke-Tracked 'functional-run-b' $cliExe @('--functional', $runB)
$hashA = Get-Sha256 $runA
$hashB = Get-Sha256 $runB
if ($hashA -ne $hashB) { throw "Determinism failure: $hashA != $hashB" }
[System.IO.File]::WriteAllText("$runB.sha256", "$hashB  COPY-WHEEL-OCELLUS-A001-FUNCTIONAL-RECEIPT.json`n", [System.Text.UTF8Encoding]::new($false))

$oracleScript = Join-Path $PkgRoot 'oracles\verify_copy_wheel.py'
$oracleOut    = Join-Path $TargetRoot 'COPY-WHEEL-OCELLUS-A001-ORACLE-VERIFY.json'
Invoke-Tracked 'oracle-verify-copy-wheel' $PythonExe @('-I', '-B', $oracleScript, '--candidate', $runB, '--out', $oracleOut)

$totCpu = 0.0; $totWall = 0.0; $maxRss = 0L
foreach ($st in $RunStats) {
    $totCpu += [double]$st['cpu_seconds']
    $totWall += [double]$st['wall_seconds']
    if ([long]$st['peak_rss_bytes_sampled'] -gt $maxRss) { $maxRss = [long]$st['peak_rss_bytes_sampled'] }
}
$ledgerJson = ConvertTo-Json -InputObject ([ordered]@{
    schema = 'COPY-WHEEL-OCELLUS-A001-RESOURCE-LEDGER-V01'
    steps = @($RunStats)
    total_cpu_seconds = [Math]::Round($totCpu, 6)
    total_wall_seconds = [Math]::Round($totWall, 6)
    peak_rss_bytes_sampled = $maxRss
}) -Depth 6
[System.IO.File]::WriteAllText((Join-Path $TargetRoot 'COPY-WHEEL-OCELLUS-A001-RESOURCE-LEDGER.json'), "$ledgerJson`n", [System.Text.UTF8Encoding]::new($false))

Write-Output "CW-G0..CW-G5 PASS | functional_sha256=$hashB | cpu=${totCpu}s | wall=${totWall}s | peak_rss=${maxRss}B"
Write-Output $testLog
Get-Content -Raw -LiteralPath $oracleOut
