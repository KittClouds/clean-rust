param(
    [Parameter(Mandatory=$true)][string]$ExperimentRoot
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Get-Sha256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-BytesSha256([byte[]]$Bytes) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { ([Convert]::ToHexString($sha.ComputeHash($Bytes))).ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Write-NewJson([string]$Path,$Value) {
    if (Test-Path -LiteralPath $Path) { throw "Refusing to overwrite synthetic qualification output: $Path" }
    $json = ConvertTo-Json -InputObject $Value -Depth 24
    [System.IO.File]::WriteAllText($Path,$json,[System.Text.UTF8Encoding]::new($false))
}

function New-FileBinding([string]$Path) {
    $item = Get-Item -LiteralPath $Path
    [ordered]@{
        path = $Path
        full_path = [System.IO.Path]::GetFullPath($Path)
        bytes = [int64]$item.Length
        sha256 = Get-Sha256 $Path
    }
}

$exp = [System.IO.Path]::GetFullPath($ExperimentRoot)
$guardRoot = Join-Path $exp 'evidence\guard-synthetic'
$fixture = Join-Path $guardRoot 'wrapper-a10-r1'
if (Test-Path -LiteralPath $fixture) { throw "Synthetic qualification fixture already exists: $fixture" }
$null = New-Item -ItemType Directory -Path $fixture
$input = Join-Path $fixture 'input'
$evidence = Join-Path $fixture 'evidence'
$null = New-Item -ItemType Directory -Path $input
$null = New-Item -ItemType Directory -Path $evidence

$held = Join-Path $input 'held.txt'
$replacement = Join-Path $input 'replacement.bin'
$probe = Join-Path $fixture 'Probe-Guard-v04.ps1'
[System.IO.File]::WriteAllBytes($held,[System.Text.Encoding]::UTF8.GetBytes('guard-test'))
[System.IO.File]::WriteAllBytes($replacement,[System.Text.Encoding]::UTF8.GetBytes('replacement'))
$activeProbe = Join-Path $guardRoot 'Probe-Guard-v04.ps1'
Copy-Item -LiteralPath $activeProbe -Destination $probe
if ((Get-Sha256 $probe) -ne (Get-Sha256 $activeProbe)) { throw 'Synthetic guard probe copy differs from the active probe.' }

$pwsh = [System.IO.Path]::GetFullPath((Get-Process -Id $PID -ErrorAction Stop).Path)
$wrapper = Join-Path $exp 'scripts\Invoke-WithFrozenReadGuard-v04.ps1'
$checker = Join-Path $exp 'scripts\Test-FrozenInventory-v04.ps1'
$qualifier = [System.IO.Path]::GetFullPath($PSCommandPath)
$safeEnvironmentNames = @('PATH','SystemRoot','WINDIR','TEMP','TMP','USERPROFILE','PSModulePath','ProgramFiles','ProgramFiles(x86)','LOCALAPPDATA','APPDATA','COMSPEC','SystemDrive')
$environmentInputs = [ordered]@{}
foreach ($name in $safeEnvironmentNames) {
    $value = [Environment]::GetEnvironmentVariable($name,'Process')
    $entry = [ordered]@{present=($null -ne $value)}
    if ($null -ne $value) {
        $entry.length = $value.Length
        $entry.sha256 = Get-BytesSha256 ([System.Text.Encoding]::UTF8.GetBytes($value))
    }
    $environmentInputs[$name] = $entry
}

$toolchainPath = Join-Path $evidence 'toolchain-manifest-v04.json'
$toolchain = [ordered]@{
    schema='tq-eq1-synthetic-guard-toolchain/v1'
    identity='guard-wrapper-a10-r1-toolchain'
    tools=@([ordered]@{name='pwsh';path=$pwsh})
    environment_inputs=$environmentInputs
}
Write-NewJson $toolchainPath $toolchain
$toolchainHash = Get-Sha256 $toolchainPath

$target = 'D:\phoenix-target-overgraph\turboquant-refinery-r01-eq1-v04-attempt10\target'
if (!(Test-Path -LiteralPath $target -PathType Container)) { throw "A10 D: target is absent: $target" }
$commandId = 'guard-probe-a10-r1'
$stdoutRelative = 'child.stdout.log'
$stderrRelative = 'child.stderr.log'
$resultRelative = 'wrapper-result.json'
$childArguments = @('-NoLogo','-NoProfile','-NonInteractive','-File',$probe,'-ProtectedPath',$held,'-ReplacementPath',$replacement)

$manifestPath = Join-Path $fixture 'freeze-manifest.json'
$sealPath = Join-Path $fixture 'freeze-seal.json'
$manifest = [ordered]@{
    schema='tq-eq1-synthetic-guard-freeze/v1'
    identity='guard-wrapper-a10-r1'
    experiment_root=$fixture
    files=@(
        (New-FileBinding $pwsh),
        (New-FileBinding $held),
        (New-FileBinding $replacement),
        (New-FileBinding $probe),
        (New-FileBinding $toolchainPath),
        (New-FileBinding $wrapper),
        (New-FileBinding $checker),
        (New-FileBinding $qualifier)
    )
    inventory_scopes=@([ordered]@{logical_root='input';full_path=$input})
    parent_bindings=[ordered]@{toolchain_manifest_sha256=$toolchainHash}
    execution=[ordered]@{
        target_directory=$target
        commands=@([ordered]@{
            command_id=$commandId
            executable=$pwsh
            working_directory=$fixture
            arguments=$childArguments
            stdout_path=$stdoutRelative
            stderr_path=$stderrRelative
            command_receipt_path=$resultRelative
            payload_output_paths=@()
        })
        allowed_new_outputs=@('freeze-manifest.json','freeze-seal.json',$stdoutRelative,$stderrRelative,$resultRelative)
        environment=[ordered]@{}
        drive_guard=[ordered]@{enabled=$false;letter='D';minimum_start_bytes=0;minimum_run_bytes=0}
        memory_guard=[ordered]@{enabled=$false;stop_bytes=0;sample_interval_seconds=2}
    }
}
Write-NewJson $manifestPath $manifest
$manifestHash = Get-Sha256 $manifestPath
Write-NewJson $sealPath ([ordered]@{identity='guard-wrapper-a10-r1';status='SEALED';freeze_manifest_sha256=$manifestHash})

$wrapperArgumentsJson = ConvertTo-Json -InputObject ([string[]]$childArguments) -Compress -Depth 8
$wrapperArguments = @(
    '-NoLogo','-NoProfile','-NonInteractive','-File',$wrapper,
    '-CommandId',$commandId,
    '-FreezeManifestPath',$manifestPath,
    '-FreezeReceiptPath',$sealPath,
    '-InventoryCheckerPath',$checker,
    '-ExecutablePath',$pwsh,
    '-WorkingDirectory',$fixture,
    '-StdoutPath',(Join-Path $fixture $stdoutRelative),
    '-StderrPath',(Join-Path $fixture $stderrRelative),
    '-ArgumentsJson',$wrapperArgumentsJson
)
$wrapperOutput = & $pwsh @wrapperArguments 2>&1
$wrapperExitCode = $LASTEXITCODE
$wrapperText = (@($wrapperOutput) | ForEach-Object { [string]$_ }) -join [Environment]::NewLine
try { $wrapperResult = $wrapperText | ConvertFrom-Json -AsHashtable }
catch { throw "Synthetic guard wrapper returned non-JSON output: $wrapperText" }
Write-NewJson (Join-Path $fixture $resultRelative) $wrapperResult
if ($wrapperExitCode -ne 0 -or [string]$wrapperResult.status -cne 'PASS' -or [string]$wrapperResult.inventory.status -cne 'PASS') {
    throw "Current frozen-read wrapper synthetic smoke failed (exit $wrapperExitCode): $wrapperText"
}
$probeResult = Get-Content -LiteralPath (Join-Path $fixture $stdoutRelative) -Raw | ConvertFrom-Json -AsHashtable
foreach ($testName in @('reader_succeeds','write_denied','truncate_denied','delete_denied','replace_denied')) {
    if ($probeResult[$testName] -ne $true) { throw "Guard probe did not pass test: $testName" }
}

$heldBeforeRelease = [System.IO.File]::ReadAllBytes($held)
$replacementBeforeRelease = [System.IO.File]::ReadAllBytes($replacement)
$heldBaselineHash = Get-BytesSha256 $heldBeforeRelease
$replacementBaselineHash = Get-BytesSha256 $replacementBeforeRelease
$releaseTests = [ordered]@{write=$false;truncate=$false;delete=$false;replace=$false}
$replacementWriteReleased = $false
try {
    [System.IO.File]::WriteAllText($held,'post-release-write')
    $releaseTests.write = ([System.IO.File]::ReadAllText($held) -eq 'post-release-write')
    [System.IO.File]::WriteAllBytes($held,$heldBeforeRelease)

    $stream = [System.IO.File]::Open($held,[System.IO.FileMode]::Truncate,[System.IO.FileAccess]::Write)
    $stream.Dispose()
    $releaseTests.truncate = ((Get-Item -LiteralPath $held).Length -eq 0)
    [System.IO.File]::WriteAllBytes($held,$heldBeforeRelease)

    [System.IO.File]::Delete($held)
    $releaseTests.delete = !(Test-Path -LiteralPath $held)
    [System.IO.File]::WriteAllBytes($held,$heldBeforeRelease)

    [System.IO.File]::WriteAllText($replacement,'post-release-replacement-write')
    $replacementWriteReleased = ([System.IO.File]::ReadAllText($replacement) -eq 'post-release-replacement-write')
    [System.IO.File]::WriteAllBytes($replacement,$replacementBeforeRelease)
    [System.IO.File]::Move($replacement,$held,$true)
    $releaseTests.replace = ([System.IO.File]::ReadAllText($held) -eq 'replacement')
    [System.IO.File]::WriteAllBytes($held,$heldBeforeRelease)
    [System.IO.File]::WriteAllBytes($replacement,$replacementBeforeRelease)
} finally {
    [System.IO.File]::WriteAllBytes($held,$heldBeforeRelease)
    [System.IO.File]::WriteAllBytes($replacement,$replacementBeforeRelease)
}

if ((Get-Sha256 $held) -ne $heldBaselineHash -or (Get-Sha256 $replacement) -ne $replacementBaselineHash) {
    throw 'Synthetic guard fixture was not restored byte-for-byte after release checks.'
}
if (@($releaseTests.Values | Where-Object { $_ -ne $true }).Count -ne 0 -or !$replacementWriteReleased) { throw 'One or more post-release file operations remained blocked.' }

$receiptPath = Join-Path $guardRoot 'source-guard-wrapper-smoke-v04-attempt10-r1.json'
$receipt = [ordered]@{
    schema='tq-eq1-source-guard-wrapper-smoke/v4'
    identity='tq-r01-eq1-source-guard-wrapper-v04-attempt10-r1'
    status='PASS'
    tested_utc=[DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    wrapper_script_sha256=(Get-Sha256 $wrapper)
    inventory_checker_sha256=(Get-Sha256 $checker)
    probe_sha256=(Get-Sha256 (Join-Path $guardRoot 'Probe-Guard-v04.ps1'))
    probe_copy_sha256=(Get-Sha256 $probe)
    probe_copy_matches_active=((Get-Sha256 $probe) -eq (Get-Sha256 $activeProbe))
    qualification_script_sha256=(Get-Sha256 $qualifier)
    synthetic_toolchain_sha256=$toolchainHash
    freeze_manifest_sha256=$manifestHash
    freeze_seal_sha256=(Get-Sha256 $sealPath)
    wrapper_result_sha256=(Get-Sha256 (Join-Path $fixture $resultRelative))
    child_stdout_sha256=(Get-Sha256 (Join-Path $fixture $stdoutRelative))
    child_stderr_sha256=(Get-Sha256 (Join-Path $fixture $stderrRelative))
    wrapper_exit_code=$wrapperExitCode
    inventory=$wrapperResult.inventory
    tests=[ordered]@{
        reader_succeeds=[bool]$probeResult.reader_succeeds
        write_denied=[bool]$probeResult.write_denied
        truncate_denied=[bool]$probeResult.truncate_denied
        delete_denied=[bool]$probeResult.delete_denied
        replace_denied=[bool]$probeResult.replace_denied
        write_after_release=[bool]$releaseTests.write
        truncate_after_release=[bool]$releaseTests.truncate
        delete_after_release=[bool]$releaseTests.delete
        replace_after_release=[bool]$releaseTests.replace
        replacement_write_after_release=[bool]$replacementWriteReleased
        fixture_restored_bytewise=((Get-Sha256 $held) -eq $heldBaselineHash -and (Get-Sha256 $replacement) -eq $replacementBaselineHash)
    }
    limits=@('Synthetic-only qualification; no scientific source or measurement artifact was opened.','The guard is file-level; recursive inventory reconciliation remains required.','Resource stop thresholds were disabled in this isolated wrapper smoke; the production Freeze A command plan remains responsible for those checks.')
}
Write-NewJson $receiptPath $receipt
$receipt | ConvertTo-Json -Depth 16
