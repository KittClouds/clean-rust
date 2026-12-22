param(
    [string]$TargetRoot = 'C:\orraea-odin-target\orraea-eyes\wavefront-ocellus\a001'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PkgRoot = $PSScriptRoot
$EyesRoot = Split-Path -Parent $PkgRoot
$OracleScript = Join-Path $PkgRoot 'oracles\verify_wavefront.py'
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe = (Get-Command python).Source
$LogDir = Join-Path $TargetRoot 'build-logs'
New-Item -ItemType Directory -Force -Path $TargetRoot, $LogDir | Out-Null

function Get-Sha256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToUpperInvariant()
}

# WO-G0: Verify frozen ocellus_abi predecessors read-only.
$abiHash = Get-Sha256 (Join-Path $EyesRoot 'ocellus_abi\ocellus_abi.odin')
if ($abiHash -ne '7B82D1728C725AD6E62CEDCD62208454F14D751A07AF3CC8766099A192A492C7') {
    throw "WO-G0 mismatch: ocellus_abi.odin SHA-256 = $abiHash"
}
$abiRecHash = Get-Sha256 (Join-Path $EyesRoot 'ocellus_abi\OCELLUS-ABI-A001-RECEIPT.json')
if ($abiRecHash -ne '8D754B00837EFA4722730293DC641B7E59E864083490ACF0FD3F62589B41BDEC') {
    throw "WO-G0 mismatch: OCELLUS-ABI-A001-RECEIPT.json SHA-256 = $abiRecHash"
}

$flags = @(
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access', '-disallow-do',
    '-warnings-as-errors', '-vet-packages:wavefront_ocellus'
)

$RunStats = [System.Collections.Generic.List[object]]::new()
function Invoke-Tracked([string]$Name, [string]$Exe, [string[]]$CmdArgs) {
    $outFile = Join-Path $LogDir "$Name.stdout.txt"
    $errFile = Join-Path $LogDir "$Name.stderr.txt"
    $argStr = ($CmdArgs | ForEach-Object { '"' + $_.Replace('"', '\"') + '"' }) -join ' '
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
}

# WO-G1..G2: Build & run unit tests (bounds checks ON).
$srcDir = Join-Path $PkgRoot 'src'
$cliDir = Join-Path $PkgRoot 'cli'
$testExe = Join-Path $TargetRoot 'wavefront_ocellus_tests.exe'
Invoke-Tracked 'test-wavefront-ocellus' $OdinExe (@('test', $srcDir) + $flags + @("-out:$testExe", '-keep-executable'))
$testLog = (Get-Content -Raw -LiteralPath (Join-Path $LogDir 'test-wavefront-ocellus.stdout.txt')) +
           (Get-Content -Raw -LiteralPath (Join-Path $LogDir 'test-wavefront-ocellus.stderr.txt'))
if ($testLog -notmatch 'All tests were successful') {
    throw "Unit tests failed:`n$testLog"
}

# WO-G3: Build CLI.
$cliExe = Join-Path $TargetRoot 'wavefront_ocellus.exe'
Invoke-Tracked 'build-wavefront-ocellus-cli' $OdinExe (@('build', $cliDir, "-out:$cliExe") + $flags)

# WO-G4: Byte-identical double run of --functional.
$runA = Join-Path $TargetRoot 'WAVEFRONT-OCELLUS-A001-FUNCTIONAL-run-a.json'
$runB = Join-Path $TargetRoot 'WAVEFRONT-OCELLUS-A001-FUNCTIONAL-RECEIPT.json'
Invoke-Tracked 'functional-run-a' $cliExe @('--functional', $runA)
Invoke-Tracked 'functional-run-b' $cliExe @('--functional', $runB)
$hashA = Get-Sha256 $runA
$hashB = Get-Sha256 $runB
if ($hashA -ne $hashB) {
    throw "WO-G4 determinism failure: $hashA != $hashB"
}
[System.IO.File]::WriteAllText("$runB.sha256", "$($hashB.ToLowerInvariant())  WAVEFRONT-OCELLUS-A001-FUNCTIONAL-RECEIPT.json`n", [System.Text.UTF8Encoding]::new($false))

# WO-G5: Clean-room Python oracle verification.
$oracleOut = Join-Path $TargetRoot 'WAVEFRONT-OCELLUS-A001-ORACLE-VERIFY.json'
Invoke-Tracked 'oracle-verify-wavefront' $PythonExe @('-I', '-B', $OracleScript, '--candidate', $runB, '--out', $oracleOut)

# Manual resource ledger aggregation (no Measure-Object on [ordered]@{}).
$totCpu = 0.0
$totWall = 0.0
$maxRss = 0L
foreach ($st in $RunStats) {
    $totCpu += [double]$st['cpu_seconds']
    $totWall += [double]$st['wall_seconds']
    if ([long]$st['peak_rss_bytes_sampled'] -gt $maxRss) { $maxRss = [long]$st['peak_rss_bytes_sampled'] }
}
if ($totCpu -gt 350.0) { throw "CPU cap exceeded: $totCpu s > 350 s" }
if ($totWall -gt 700.0) { throw "Wall cap exceeded: $totWall s > 700 s" }
if ($maxRss -gt 1073741824L) { throw "RSS cap exceeded: $maxRss B > 1 GiB" }

$ledgerJson = ConvertTo-Json -InputObject ([ordered]@{
    schema = 'WAVEFRONT-OCELLUS-A001-RESOURCE-LEDGER-V01'
    steps = @($RunStats)
    total_cpu_seconds = [Math]::Round($totCpu, 6)
    total_wall_seconds = [Math]::Round($totWall, 6)
    peak_rss_bytes_sampled = $maxRss
    caps = [ordered]@{ cpu_seconds = 350.0; wall_seconds = 700.0; peak_rss_bytes = 1073741824L }
    predecessors = [ordered]@{
        ocellus_abi_odin_sha256 = $abiHash
        ocellus_abi_receipt_sha256 = $abiRecHash
    }
}) -Depth 6
[System.IO.File]::WriteAllText((Join-Path $TargetRoot 'WAVEFRONT-OCELLUS-A001-RESOURCE-LEDGER.json'), "$ledgerJson`n", [System.Text.UTF8Encoding]::new($false))

Write-Output "WAVEFRONT-OCELLUS A001 WO-G0..WO-G5 PASS | functional_sha256=$hashB | cpu=$([Math]::Round($totCpu,3))s | wall=$([Math]::Round($totWall,3))s | peak_rss=$maxRss B"
Write-Output $testLog
Get-Content -Raw -LiteralPath $oracleOut
