$ErrorActionPreference = "Stop"
$pkgDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = (Resolve-Path (Join-Path $pkgDir "..\..")).Path
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$cbwaDir = Join-Path $repoRoot "Orraea-Odin\cbwa-v2"
$manifestPath = Join-Path $cbwaDir "CBWA-V2.5-A007-SOURCE-MANIFEST.json"
$expectedManifestSha256 = "25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d"
$gTargetDir = "G:\mnemosyne-bc01-target"
$cTargetDir = "C:\mnemosyne-bc01-target"
$lockPath = Join-Path $pkgDir "custody\G0-CBWA-A007-LOCK.json"
$lockShaPath = "$lockPath.sha256"
$attemptDir = Join-Path $pkgDir "attempts\a001"
$logIndex = 1
do {
    $buildLog = Join-Path $attemptDir ("BUILD-TEST-LOG-{0:D3}.txt" -f $logIndex)
    $logIndex++
} while (Test-Path -LiteralPath $buildLog)

function Get-Sha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Assert-CbwaA007Source {
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        throw "Read-only cbwa-v2 a007 manifest is missing: $manifestPath"
    }
    $manifestHash = Get-Sha256 $manifestPath
    if ($manifestHash -ne $expectedManifestSha256) {
        throw "G0 rejected cbwa-v2 source manifest SHA-256: $manifestHash"
    }

    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    $verified = @()
    foreach ($entry in $manifest.source_files) {
        $path = Join-Path $repoRoot ($entry.path.Replace('/', '\'))
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "G0 source is missing: $($entry.path)"
        }
        $item = Get-Item -LiteralPath $path
        $sha = Get-Sha256 $path
        if ($item.Length -ne [long]$entry.bytes -or $sha -ne $entry.sha256) {
            throw "G0 source mismatch: $($entry.path)"
        }
        $verified += [ordered]@{
            path = $entry.path
            bytes = [long]$item.Length
            sha256 = $sha
        }
    }

    $logEntry = $manifest.execution_log
    $logPath = Join-Path $repoRoot ($logEntry.path.Replace('/', '\'))
    if (-not (Test-Path -LiteralPath $logPath -PathType Leaf)) { throw "G0 execution log is missing" }
    if ((Get-Item -LiteralPath $logPath).Length -ne [long]$logEntry.bytes -or (Get-Sha256 $logPath) -ne $logEntry.sha256) {
        throw "G0 execution log mismatch"
    }
    return [ordered]@{
        schema = "mnemosyne-bc01-cbwa-a007-readonly-lock-v1"
        authority = "proposed"
        status = "verified"
        source_package = "Orraea-Odin/cbwa-v2"
        attempt = "cbwa-v2-a007"
        manifest_sha256 = $manifestHash
        source_file_count = $verified.Count
        execution_log_sha256 = $logEntry.sha256
        verified_sources = $verified
        import_mode = "direct Odin package import; no copied or redeclared cbwa ABI types"
    }
}

if (-not (Test-Path -LiteralPath $odin -PathType Leaf)) { throw "Pinned Odin compiler missing: $odin" }
$g0 = Assert-CbwaA007Source
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $lockPath), $gTargetDir, $attemptDir | Out-Null
$g0Json = $g0 | ConvertTo-Json -Depth 8
$expectedLockText = $g0Json + "`n"
if (Test-Path -LiteralPath $lockPath) {
    $existingLockText = [System.IO.File]::ReadAllText($lockPath)
    if ($existingLockText -cne $expectedLockText) { throw "Existing G0 lock differs; refusing to overwrite it." }
} else {
    [System.IO.File]::WriteAllText($lockPath, $expectedLockText, [System.Text.UTF8Encoding]::new($false))
}
$lockSha = Get-Sha256 $lockPath
$expectedLockSidecar = "$lockSha  G0-CBWA-A007-LOCK.json`n"
if (Test-Path -LiteralPath $lockShaPath) {
    if ([System.IO.File]::ReadAllText($lockShaPath) -cne $expectedLockSidecar) { throw "Existing G0 lock sidecar differs; refusing to overwrite it." }
} else {
    [System.IO.File]::WriteAllText($lockShaPath, $expectedLockSidecar, [System.Text.UTF8Encoding]::new($false))
}

if (-not (Test-Path -LiteralPath $cTargetDir)) {
    New-Item -ItemType Junction -Path $cTargetDir -Target $gTargetDir | Out-Null
} else {
    $link = Get-Item -Force -LiteralPath $cTargetDir
    if ($link.LinkType -ne "Junction" -or (Resolve-Path $link.Target).Path -ne (Resolve-Path $gTargetDir).Path) {
        throw "Expected $cTargetDir to be a junction to $gTargetDir; refusing target drift."
    }
}

$collection = "-collection:kitsune=$(Join-Path $repoRoot 'Orraea-Odin\kitsune-fst\src')"
$log = [System.Collections.Generic.List[string]]::new()
$log.Add("MNEMOSYNE BC01 a001 Odin wire/import build")
$log.Add("Compiler: $odin")
$log.Add("cbwa a007 manifest SHA-256: $($g0.manifest_sha256)")
$log.Add("Flags: -o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01 -keep-executable -define:ODIN_TEST_RANDOM_SEED=20261218; bounds checks enabled")
$log.Add("Import: ../../cbwa-v2/src (read-only direct package import)")

Push-Location $repoRoot
try {
    $odinArgs = @(
        "test", (Join-Path $pkgDir "src"),
        "-out:$cTargetDir\mnemosyne_bc01_a001_test.exe",
        "-keep-executable", "-define:ODIN_TEST_RANDOM_SEED=20261218",
        "-o:speed", "-microarch:native", "-vet", "-vet-packages:mnemosyne_bc01", $collection
    )
    $output = & $odin @odinArgs 2>&1
    foreach ($line in $output) { $log.Add([string]$line); Write-Output $line }
    if ($LASTEXITCODE -ne 0) { throw "Odin test failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
    [System.IO.File]::WriteAllLines($buildLog, $log, [System.Text.UTF8Encoding]::new($false))
}

$after = Assert-CbwaA007Source
if ($after.manifest_sha256 -ne $g0.manifest_sha256) { throw "cbwa-v2 source manifest changed during MNEMOSYNE build" }
Write-Output "G0 verified $($after.source_file_count) a007 source files; post-build source verification passed."
