param(
    [string]$TargetRoot = 'C:\orraea-odin-target\orraea-eyes\folded-ocellus\a001',
    [switch]$SkipEconomics
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PkgRoot = $PSScriptRoot
$EyesRoot = Split-Path -Parent $PkgRoot
$RepoRoot = Split-Path -Parent (Split-Path -Parent $EyesRoot)
$FixtureDir = Join-Path $RepoRoot 'experiments\abyss-chiasma-folded-eye-f01-r-v01\data'
$FixtureManifest = Join-Path $RepoRoot 'experiments\abyss-chiasma-folded-eye-f01-r-v01\POPULATION-MANIFEST-V01.json'
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe = (Get-Command python).Source
$LogDir = Join-Path $TargetRoot 'build-logs'
New-Item -ItemType Directory -Force -Path $TargetRoot, $LogDir | Out-Null

function Get-Sha256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToUpperInvariant()
}

# FO-G0: Verify pinned predecessor custody read-only before any build/test
$abiOdin = Join-Path $EyesRoot 'ocellus_abi\ocellus_abi.odin'
$abiRec  = Join-Path $EyesRoot 'ocellus_abi\OCELLUS-ABI-A001-RECEIPT.json'
if ((Get-Sha256 $abiOdin) -ne '7B82D1728C725AD6E62CEDCD62208454F14D751A07AF3CC8766099A192A492C7') {
    throw 'Predecessor mismatch: ocellus_abi.odin'
}
if ((Get-Sha256 $abiRec) -ne '8D754B00837EFA4722730293DC641B7E59E864083490ACF0FD3F62589B41BDEC') {
    throw 'Predecessor mismatch: OCELLUS-ABI-A001-RECEIPT.json'
}

$flags = @(
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access', '-disallow-do',
    '-warnings-as-errors', '-vet-packages:folded_ocellus'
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
        name = $Name
        exit_code = $proc.ExitCode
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
    return $entry
}

# FO-G0: Strict Odin unit/adversarial/NB2-G1/0-alloc tests
$srcDir = Join-Path $PkgRoot 'src'
$cliDir = Join-Path $PkgRoot 'cli'
$testExe = Join-Path $TargetRoot 'folded_ocellus_tests.exe'
Invoke-Tracked 'test-folded-ocellus' $OdinExe (@('test', $srcDir) + $flags + @("-out:$testExe", '-keep-executable')) | Out-Null
$testLog = (Get-Content -Raw -LiteralPath (Join-Path $LogDir 'test-folded-ocellus.stdout.txt')) +
           (Get-Content -Raw -LiteralPath (Join-Path $LogDir 'test-folded-ocellus.stderr.txt'))
if ($testLog -notmatch 'All tests were successful') {
    throw "Test suite did not report success:`n$testLog"
}

# Build CLI executable
$cliExe = Join-Path $TargetRoot 'folded_ocellus.exe'
Invoke-Tracked 'build-folded-ocellus-cli' $OdinExe (@('build', $cliDir, "-out:$cliExe") + $flags) | Out-Null

# Double-run byte-identical determinism check
$runA = Join-Path $TargetRoot 'FOLDED-OCELLUS-A001-FUNCTIONAL-run-a.json'
$runB = Join-Path $TargetRoot 'FOLDED-OCELLUS-A001-FUNCTIONAL-RECEIPT.json'
Invoke-Tracked 'functional-run-a' $cliExe @('--functional', $FixtureDir, $runA) | Out-Null
Invoke-Tracked 'functional-run-b' $cliExe @('--functional', $FixtureDir, $runB) | Out-Null
$hashA = Get-Sha256 $runA
$hashB = Get-Sha256 $runB
if ($hashA -ne $hashB) {
    throw "Determinism failure: run-a=$hashA != run-b=$hashB"
}
[System.IO.File]::WriteAllText("$runB.sha256", "$($hashB.ToLowerInvariant())  FOLDED-OCELLUS-A001-FUNCTIONAL-RECEIPT.json`n", [System.Text.UTF8Encoding]::new($false))

# FO-G5: Clean-room Python exact Fraction/RN32 oracle verification
$oracleScript = Join-Path $PkgRoot 'oracles\verify_folded.py'
$oracleOut = Join-Path $TargetRoot 'FOLDED-OCELLUS-A001-ORACLE-VERIFY.json'
Invoke-Tracked 'oracle-verify-folded' $PythonExe @('-I', '-B', $oracleScript, '--fixture-dir', $FixtureDir, '--manifest', $FixtureManifest, '--candidate', $runB, '--out', $oracleOut) | Out-Null

# Save resource ledger for functional build/test
$totCpu = 0.0; $totWall = 0.0; $maxRss = 0L
foreach ($st in $RunStats) {
    $totCpu += [double]$st['cpu_seconds']
    $totWall += [double]$st['wall_seconds']
    if ([long]$st['peak_rss_bytes_sampled'] -gt $maxRss) { $maxRss = [long]$st['peak_rss_bytes_sampled'] }
}
$ledgerJson = ConvertTo-Json -InputObject ([ordered]@{
    schema = 'FOLDED-OCELLUS-A001-RESOURCE-LEDGER-V01'
    steps = @($RunStats)
    total_cpu_seconds = [Math]::Round($totCpu, 6)
    total_wall_seconds = [Math]::Round($totWall, 6)
    peak_rss_bytes_sampled = $maxRss
}) -Depth 6
[System.IO.File]::WriteAllText((Join-Path $TargetRoot 'FOLDED-OCELLUS-A001-RESOURCE-LEDGER.json'), "$ledgerJson`n", [System.Text.UTF8Encoding]::new($false))

Write-Output "FO-G0..FO-G5 PASS | functional_sha256=$hashB"
Write-Output $testLog
Get-Content -Raw -LiteralPath $oracleOut
