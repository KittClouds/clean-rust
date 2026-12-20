$ErrorActionPreference = "Stop"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$pkgDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = (Resolve-Path (Join-Path $pkgDir "..\..")).Path
$gTargetDir = "G:\cbwa-v2-target"
$cTestLink = "C:\cbwa-v2-target"
$attemptDir = Join-Path $pkgDir "attempts\a007"
$log = Join-Path $attemptDir "BUILD-TEST-LOG.txt"
$collection = "-collection:kitsune=$(Join-Path $repoRoot 'Orraea-Odin\kitsune-fst\src')"

if (-not (Test-Path -LiteralPath $odin)) { throw "Pinned Odin compiler missing: $odin" }
if (-not (Test-Path -LiteralPath $gTargetDir)) { New-Item -ItemType Directory -Force -Path $gTargetDir | Out-Null }
if (-not (Test-Path -LiteralPath $cTestLink)) {
    New-Item -ItemType Junction -Path $cTestLink -Target $gTargetDir | Out-Null
} else {
    $link = Get-Item -Force -LiteralPath $cTestLink
    if ($link.LinkType -ne "Junction" -or (Resolve-Path $link.Target).Path -ne (Resolve-Path $gTargetDir).Path) {
        throw "Expected $cTestLink to be a junction to $gTargetDir; refusing to compile outside the target drive."
    }
}
if (-not (Test-Path -LiteralPath $attemptDir)) { New-Item -ItemType Directory -Force -Path $attemptDir | Out-Null }
Set-Content -LiteralPath $log -Value "CBWA v2 A007 build and execution log`r`nCompiler: $odin`r`nFlags: -o:speed -microarch:native -vet -vet-packages:cbwa_v2`r`nBounds checks: enabled (default; no disable flag)" -Encoding utf8

function Invoke-LoggedNative {
    param([string]$Executable, [string[]]$Arguments)
    $captured = & $Executable @Arguments 2>&1
    foreach ($line in $captured) {
        $line | Add-Content -LiteralPath $log -Encoding utf8
        Write-Output $line
    }
    if ($LASTEXITCODE -ne 0) { throw "Command failed with exit code $LASTEXITCODE : $Executable $($Arguments -join ' ')" }
}

Push-Location $repoRoot
try {
    Invoke-LoggedNative $odin @(
        "test", (Join-Path $pkgDir "src"),
        "-out:$cTestLink\cbwa_v2_test_a007.exe",
        "-o:speed", "-microarch:native",
        "-define:ODIN_TEST_RANDOM_SEED=20261218",
        "-vet", "-vet-packages:cbwa_v2", $collection
    )

    Invoke-LoggedNative $odin @(
        "build", (Join-Path $pkgDir "bench\rent_bench.odin"), "-file",
        "-out:$gTargetDir\cbwa_v2_rent_bench_a007.exe",
        "-o:speed", "-microarch:native", "-vet", "-vet-packages:cbwa_v2", $collection
    )
    Invoke-LoggedNative "$gTargetDir\cbwa_v2_rent_bench_a007.exe" @()

    Invoke-LoggedNative $odin @(
        "build", (Join-Path $pkgDir "bench\redteam_a007.odin"), "-file",
        "-out:$gTargetDir\cbwa_v2_redteam_a007.exe",
        "-o:speed", "-microarch:native", "-vet", "-vet-packages:cbwa_v2", $collection
    )
    Invoke-LoggedNative "$gTargetDir\cbwa_v2_redteam_a007.exe" @()
} finally {
    Pop-Location
}
