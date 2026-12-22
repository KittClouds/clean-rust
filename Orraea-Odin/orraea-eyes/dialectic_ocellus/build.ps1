param(
    [string]$TargetRoot = 'C:\orraea-odin-target\orraea-eyes\dialectic-ocellus\a001'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PkgRoot = $PSScriptRoot
$EyesRoot = Split-Path -Parent $PkgRoot
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe = (Get-Command python).Source
$LogDir = Join-Path $TargetRoot 'build-logs'
New-Item -ItemType Directory -Force -Path $TargetRoot, $LogDir | Out-Null

function Get-Sha256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToUpperInvariant()
}

# DO-G0: Verify pinned predecessor custody read-only
if ((Get-Sha256 (Join-Path $EyesRoot 'ocellus_abi\ocellus_abi.odin')) -ne '7B82D1728C725AD6E62CEDCD62208454F14D751A07AF3CC8766099A192A492C7') {
    throw 'Predecessor mismatch: ocellus_abi.odin'
}
if ((Get-Sha256 (Join-Path $EyesRoot 'ocellus_abi\OCELLUS-ABI-A001-RECEIPT.json')) -ne '8D754B00837EFA4722730293DC641B7E59E864083490ACF0FD3F62589B41BDEC') {
    throw 'Predecessor mismatch: OCELLUS-ABI-A001-RECEIPT.json'
}

$flags = @(
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access', '-disallow-do',
    '-warnings-as-errors', '-vet-packages:dialectic_ocellus'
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

$srcDir = Join-Path $PkgRoot 'src'
$cliDir = Join-Path $PkgRoot 'cli'
$testExe = Join-Path $TargetRoot 'dialectic_ocellus_tests.exe'
Invoke-Tracked 'test-dialectic-ocellus' $OdinExe (@('test', $srcDir) + $flags + @("-out:$testExe", '-keep-executable'))
$testLog = (Get-Content -Raw -LiteralPath (Join-Path $LogDir 'test-dialectic-ocellus.stdout.txt')) +
           (Get-Content -Raw -LiteralPath (Join-Path $LogDir 'test-dialectic-ocellus.stderr.txt'))
if ($testLog -notmatch 'All tests were successful') { throw "Tests failed:`n$testLog" }

$cliExe = Join-Path $TargetRoot 'dialectic_ocellus.exe'
Invoke-Tracked 'build-dialectic-ocellus-cli' $OdinExe (@('build', $cliDir, "-out:$cliExe") + $flags)

$runA = Join-Path $TargetRoot 'DIALECTIC-OCELLUS-A001-FUNCTIONAL-run-a.json'
$runB = Join-Path $TargetRoot 'DIALECTIC-OCELLUS-A001-FUNCTIONAL-RECEIPT.json'
Invoke-Tracked 'functional-run-a' $cliExe @('--functional', $runA)
Invoke-Tracked 'functional-run-b' $cliExe @('--functional', $runB)
$hashA = Get-Sha256 $runA
$hashB = Get-Sha256 $runB
if ($hashA -ne $hashB) { throw "Determinism failure: $hashA != $hashB" }
[System.IO.File]::WriteAllText("$runB.sha256", "$($hashB.ToLowerInvariant())  DIALECTIC-OCELLUS-A001-FUNCTIONAL-RECEIPT.json`n", [System.Text.UTF8Encoding]::new($false))

$oracleScript = Join-Path $PkgRoot 'oracles\verify_dialectic.py'
$oracleOut = Join-Path $TargetRoot 'DIALECTIC-OCELLUS-A001-ORACLE-VERIFY.json'
Invoke-Tracked 'oracle-verify-dialectic' $PythonExe @('-I', '-B', $oracleScript, '--candidate', $runB, '--out', $oracleOut)

$totCpu = 0.0; $totWall = 0.0; $maxRss = 0L
foreach ($st in $RunStats) {
    $totCpu += [double]$st['cpu_seconds']
    $totWall += [double]$st['wall_seconds']
    if ([long]$st['peak_rss_bytes_sampled'] -gt $maxRss) { $maxRss = [long]$st['peak_rss_bytes_sampled'] }
}
$ledgerJson = ConvertTo-Json -InputObject ([ordered]@{
    schema = 'DIALECTIC-OCELLUS-A001-RESOURCE-LEDGER-V01'
    steps = @($RunStats)
    total_cpu_seconds = [Math]::Round($totCpu, 6)
    total_wall_seconds = [Math]::Round($totWall, 6)
    peak_rss_bytes_sampled = $maxRss
}) -Depth 6
[System.IO.File]::WriteAllText((Join-Path $TargetRoot 'DIALECTIC-OCELLUS-A001-RESOURCE-LEDGER.json'), "$ledgerJson`n", [System.Text.UTF8Encoding]::new($false))

Write-Output "DO-G0..DO-G5 PASS | functional_sha256=$hashB"
Write-Output $testLog
Get-Content -Raw -LiteralPath $oracleOut
