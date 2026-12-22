param(
    [string]$TargetRoot = 'C:\orraea-odin-target\orraea-eyes\copy-wheel-ocellus\a001\v2'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$V2Root    = $PSScriptRoot
$EyesRoot  = Split-Path -Parent (Split-Path -Parent $V2Root)
$OdinExe   = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe = (Get-Command python).Source
New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null

foreach ($f in (Get-ChildItem -LiteralPath $V2Root -Filter '*.odin' -File)) {
    $hits = Select-String -LiteralPath $f.FullName -Pattern '(^|[\s;])do(\s|$)' | Where-Object { $_.Line -notmatch '^\s*//' }
    if ($hits) { throw "Zero-do violation in $($f.Name): $($hits | Out-String)" }
}

$kitsuneCol = "-collection:kitsune=$(Join-Path $EyesRoot 'wave2_bedrock\kitsune-fst\src')"
$testExe = Join-Path $TargetRoot 'copy_wheel_v2_tests.exe'
$outLog  = Join-Path $TargetRoot 'v2_tests.stdout.txt'
$errLog  = Join-Path $TargetRoot 'v2_tests.stderr.txt'
$flags = @(
    'test', $V2Root, "-out:$testExe", '-keep-executable',
    '-o:speed', '-microarch:native', '-vet', '-vet-nil-deref',
    '-vet-uninitialized', '-vet-atomic-access',
    '-warnings-as-errors', '-vet-packages:copy_wheel_v2', $kitsuneCol
)
$argStr = ($flags | ForEach-Object { '"' + $_.Replace('"', '\"') + '"' }) -join ' '
$proc = Start-Process -FilePath $OdinExe -ArgumentList $argStr -WorkingDirectory $EyesRoot `
    -NoNewWindow -Wait -PassThru -RedirectStandardOutput $outLog -RedirectStandardError $errLog
$oText = if (Test-Path -LiteralPath $outLog) { Get-Content -Raw -LiteralPath $outLog } else { '' }
$eText = if (Test-Path -LiteralPath $errLog) { Get-Content -Raw -LiteralPath $errLog } else { '' }
$logText = "$oText`n$eText"
if ($proc.ExitCode -ne 0) { throw "copy_wheel_v2 tests failed ($($proc.ExitCode)):`n$logText" }
if ($logText -notmatch 'All tests were successful') { throw "Tests failed:`n$logText" }

$pyOut = & $PythonExe @('-I', '-B', (Join-Path $V2Root 'verify_v2.py'))
if ($LASTEXITCODE -ne 0) { throw "verify_v2.py failed:`n$pyOut" }
[System.IO.File]::WriteAllText((Join-Path $TargetRoot 'COPY-WHEEL-V2-ORACLE-VERIFY.json'), ($pyOut -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))

Write-Output $logText
Write-Output ($pyOut -join "`n")
Write-Output 'COPY-WHEEL-V2 PASS'
