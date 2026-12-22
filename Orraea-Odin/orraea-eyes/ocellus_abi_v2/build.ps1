param(
    [string]$TargetRoot = 'C:\orraea-odin-target\orraea-eyes\ocellus-abi\a002'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PkgRoot  = $PSScriptRoot
$EyesRoot = Split-Path -Parent $PkgRoot
$OdinExe  = 'C:\Tools\Odin\dev-2026-12\odin.exe'
New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null

function Get-Sha256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

# Verify Wave 1 ocellus_abi untouched
$w1Odin = Get-Sha256 (Join-Path $EyesRoot 'ocellus_abi\ocellus_abi.odin')
$w1Rcpt = Get-Sha256 (Join-Path $EyesRoot 'ocellus_abi\OCELLUS-ABI-A001-RECEIPT.json')
if ($w1Odin -ne '7b82d1728c725ad6e62cedcd62208454f14d751a07af3cc8766099a192a492c7') { throw "Wave 1 ocellus_abi.odin changed: $w1Odin" }
if ($w1Rcpt -ne '8d754b00837efa4722730293dc641b7e59e864083490acf0fd3f62589b41bdec') { throw "Wave 1 receipt changed: $w1Rcpt" }

$testExe = Join-Path $TargetRoot 'ocellus_abi_v2_tests.exe'
$flags = @(
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access', '-disallow-do',
    '-warnings-as-errors', '-vet-packages:ocellus_abi_v2'
)
$outLog = Join-Path $TargetRoot 'ocellus_abi_v2_tests.stdout.txt'
$errLog = Join-Path $TargetRoot 'ocellus_abi_v2_tests.stderr.txt'
$argList = @('test', $PkgRoot, "-out:$testExe", '-keep-executable') + $flags
$argStr = ($argList | ForEach-Object { '"' + $_.Replace('"', '\"') + '"' }) -join ' '
$proc = Start-Process -FilePath $OdinExe -ArgumentList $argStr -WorkingDirectory $EyesRoot `
    -NoNewWindow -Wait -PassThru -RedirectStandardOutput $outLog -RedirectStandardError $errLog
$oText = if (Test-Path -LiteralPath $outLog) { Get-Content -Raw -LiteralPath $outLog } else { '' }
$eText = if (Test-Path -LiteralPath $errLog) { Get-Content -Raw -LiteralPath $errLog } else { '' }
$logText = "$oText`n$eText"
if ($proc.ExitCode -ne 0) { throw "ocellus_abi_v2 test failed ($($proc.ExitCode)):`n$logText" }
if ($logText -notmatch 'All tests were successful') { throw "Tests failed:`n$logText" }
$log = $logText -split "`r?`n"

$srcHash = Get-Sha256 (Join-Path $PkgRoot 'ocellus_abi_v2.odin')
$tstHash = Get-Sha256 (Join-Path $PkgRoot 'ocellus_abi_v2_test.odin')
$receipt = [ordered]@{
    schema = 'OCELLUS-ABI-A002-RECEIPT-V01'
    campaign = 'ginger-kitsune-odin-lab-v01'
    attempt = 'ocellus-abi-a002'
    authority = 'proposed'
    qualification = 'HOLD'
    status = 'PASS'
    wave1_untouched = $true
    wave1_ocellus_abi_odin_sha256 = $w1Odin
    wave1_receipt_sha256 = $w1Rcpt
    ocellus_abi_v2_odin_sha256 = $srcHash
    ocellus_abi_v2_test_odin_sha256 = $tstHash
    receipt_size_bytes = 64
    receipt_align_bytes = 64
    wave2_kinds = [ordered]@{
        Bionic_Chronos = 7
        Bionic_Penumbra = 8
        Bionic_Metasurface = 9
        Quantum_Mind = 10
    }
    inf_nan_guard = $true
    test_summary = ($log | Where-Object { $_ -match 'Finished ' } | Select-Object -First 1)
}
$rPath = Join-Path $TargetRoot 'OCELLUS-ABI-A002-RECEIPT.json'
$rJson = (ConvertTo-Json -InputObject $receipt -Depth 6) + "`n"
[System.IO.File]::WriteAllText($rPath, $rJson, [System.Text.UTF8Encoding]::new($false))
$rHash = Get-Sha256 $rPath
[System.IO.File]::WriteAllText("$rPath.sha256", "$rHash  OCELLUS-ABI-A002-RECEIPT.json`n", [System.Text.UTF8Encoding]::new($false))
Write-Output $logText
Write-Output "OCELLUS-ABI-A002 PASS | src=$srcHash | receipt=$rHash"
