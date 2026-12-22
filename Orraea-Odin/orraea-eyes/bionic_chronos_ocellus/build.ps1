param(
    [string]$TargetRoot = 'C:\orraea-odin-target\orraea-eyes\bionic-chronos-ocellus\a001'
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

# CR-G0: Frozen custody checks
if ((Get-Sha256 (Join-Path $EyesRoot 'ocellus_abi_v2\ocellus_abi_v2.odin')) -ne 'fee121b877d7f5dea735858fe8303313a1f6251904c1ca7935792c421ec2da89') { throw 'ocellus_abi_v2 mismatch' }
if ((Get-Sha256 'C:\orraea-odin-target\orraea-eyes\ocellus-abi\a002\OCELLUS-ABI-A002-RECEIPT.json') -ne '1de71ad1fa6b70363fd8d216e3c52611304463d2553da0d9617faada6800e432') { throw 'ABI receipt mismatch' }
if ((Get-Sha256 (Join-Path $OrraeaRoot 'fang-of-victory\FANG-OF-VICTORY-MANIFEST.json')) -ne '5a9b988d11d1d0b8f313452a3148d41a3e0a1721eb1efa0b2e7c7ba61f8f976a') { throw 'fang-of-victory mismatch' }
$bedRels = @('cbwa-v2\src', 'mnemosyne-bc01\src', 'dragonfly-spanner\src', 'kitsune-trace\src', 'kitsune-fst\src')
$bedChecked = 0
foreach ($rel in $bedRels) {
    $origFiles = Get-ChildItem -LiteralPath (Join-Path $OrraeaRoot $rel) -File | Sort-Object Name
    $liftFiles = Get-ChildItem -LiteralPath (Join-Path $EyesRoot (Join-Path 'wave2_bedrock' $rel)) -File | Sort-Object Name
    if ($origFiles.Count -ne $liftFiles.Count) { throw "Bedrock count mismatch in $rel" }
    for ($i = 0; $i -lt $origFiles.Count; $i++) {
        if ((Get-Sha256 $origFiles[$i].FullName) -ne (Get-Sha256 $liftFiles[$i].FullName)) { throw "Bedrock mismatch: $rel\$($origFiles[$i].Name)" }
        $bedChecked++
    }
}

# Static zero-do (all pkg src/cli) & zero-float (core organs) scan
$doHits = 0; $floatHits = 0
$coreOrgans = @('dvs_ttfs.odin', 'jeffress_bank.odin', 'microsaccade.odin', 'looming_ttc.odin')
$floatRx = '\b(f16|f32|f64|complex64|complex128|math\.sqrt|math\.sin|math\.cos|math\.log|math\.exp|math\.pow)\b'
foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $PkgRoot 'src'), (Join-Path $PkgRoot 'cli') -Filter '*.odin' -File)) {
    $lines = Get-Content -LiteralPath $f.FullName
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $raw = ($lines[$i] -replace '//.*$', '')
        $noStr = ($raw -replace '"([^"\\]|\\.)*"', '""')
        if ($noStr -match '\bdo\b') { Write-Host "DO_HIT $($f.Name):$($i+1): $raw"; $doHits++ }
        if ($coreOrgans -contains $f.Name -and $noStr -match $floatRx) { Write-Host "FLOAT_HIT $($f.Name):$($i+1): $raw"; $floatHits++ }
    }
}
if ($doHits -ne 0 -or $floatHits -ne 0) { throw "Hygiene failed: do=$doHits float=$floatHits" }
Write-Output "CR-G0 custody verified: ABI v2 + fang + $bedChecked/70 bedrock identical + do_hits=0 + core float_hits=0"

$kitsuneCol = "-collection:kitsune=$(Join-Path $EyesRoot 'wave2_bedrock\kitsune-fst\src')"
$RunStats = [System.Collections.Generic.List[object]]::new()
function Invoke-Tracked([string]$Name, [string]$Exe, [string[]]$Arguments) {
    $outFile = Join-Path $LogDir "$Name.stdout.txt"
    $errFile = Join-Path $LogDir "$Name.stderr.txt"
    $argStr = ($Arguments | ForEach-Object { '"' + $_.Replace('"', '\"') + '"' }) -join ' '
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $proc = Start-Process -FilePath $Exe -ArgumentList $argStr -WorkingDirectory $EyesRoot -NoNewWindow -PassThru -RedirectStandardOutput $outFile -RedirectStandardError $errFile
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
    $RunStats.Add([ordered]@{ name = $Name; exit_code = $proc.ExitCode; cpu_seconds = [Math]::Round($cpuSec, 6); wall_seconds = [Math]::Round($sw.Elapsed.TotalSeconds, 6); peak_rss_bytes_sampled = $peakRss })
    $o = if (Test-Path -LiteralPath $outFile) { Get-Content -Raw -LiteralPath $outFile } else { '' }
    $e = if (Test-Path -LiteralPath $errFile) { Get-Content -Raw -LiteralPath $errFile } else { '' }
    if ($proc.ExitCode -ne 0) { throw "Step '$Name' failed ($($proc.ExitCode)):`n$o`n$e" }
    return "$o`n$e"
}

$testExe = Join-Path $TargetRoot 'bionic_chronos_tests.exe'
$tOut = Invoke-Tracked 'test-bionic-chronos' $OdinExe @('test', (Join-Path $PkgRoot 'src'), "-out:$testExe", '-keep-executable', '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors', '-vet-packages:bionic_chronos_ocellus', $kitsuneCol)
if ($tOut -notmatch 'All tests were successful') { throw "Tests failed:`n$tOut" }

$cliExe = Join-Path $TargetRoot 'bionic_chronos_ocellus.exe'
$null = Invoke-Tracked 'build-bionic-chronos-cli' $OdinExe @('build', (Join-Path $PkgRoot 'cli'), "-out:$cliExe", '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized', '-vet-atomic-access', '-warnings-as-errors', '-vet-packages:main', $kitsuneCol)

$ra = Join-Path $TargetRoot 'BIONIC-CHRONOS-OCELLUS-A001-FUNCTIONAL-RECEIPT.json'
$rb = Join-Path $TargetRoot 'BIONIC-CHRONOS-OCELLUS-A001-FUNCTIONAL-RECEIPT-RUN2.json'
$null = Invoke-Tracked 'functional-run-a' $cliExe @('--functional', $ra)
$null = Invoke-Tracked 'functional-run-b' $cliExe @('--functional', $rb)
$ha = Get-Sha256 $ra; $hb = Get-Sha256 $rb
if ($ha -ne $hb) { throw "Double-run mismatch: $ha != $hb" }
[System.IO.File]::WriteAllText("$ra.sha256", "$ha  BIONIC-CHRONOS-OCELLUS-A001-FUNCTIONAL-RECEIPT.json`n", [System.Text.UTF8Encoding]::new($false))
Remove-Item -LiteralPath $rb -Force

$oracleJson = Invoke-Tracked 'oracle-verify-chronos' $PythonExe @('-B', (Join-Path $PkgRoot 'verify_chronos.py'), $ra)
[System.IO.File]::WriteAllText((Join-Path $TargetRoot 'BIONIC-CHRONOS-OCELLUS-A001-ORACLE-VERIFY.json'), $oracleJson.Trim() + "`n", [System.Text.UTF8Encoding]::new($false))

$totCpu = ($RunStats | ForEach-Object { $_.cpu_seconds } | Measure-Object -Sum).Sum
$totWall = ($RunStats | ForEach-Object { $_.wall_seconds } | Measure-Object -Sum).Sum
$maxRss = ($RunStats | ForEach-Object { $_.peak_rss_bytes_sampled } | Measure-Object -Maximum).Maximum
$ledger = [ordered]@{ schema = 'BIONIC-CHRONOS-OCELLUS-A001-RESOURCE-LEDGER-V01'; steps = @($RunStats); total_cpu_seconds = [Math]::Round($totCpu, 6); total_wall_seconds = [Math]::Round($totWall, 6); peak_rss_bytes_sampled = $maxRss }
[System.IO.File]::WriteAllText((Join-Path $TargetRoot 'BIONIC-CHRONOS-OCELLUS-A001-RESOURCE-LEDGER.json'), (ConvertTo-Json -InputObject $ledger -Depth 6) + "`n", [System.Text.UTF8Encoding]::new($false))

Write-Output "CR-G0..CR-G5 PASS | functional_sha256=$ha | cpu=${totCpu}s | wall=${totWall}s | peak_rss=${maxRss}B"
Write-Output $tOut.Trim()
Write-Output $oracleJson.Trim()
