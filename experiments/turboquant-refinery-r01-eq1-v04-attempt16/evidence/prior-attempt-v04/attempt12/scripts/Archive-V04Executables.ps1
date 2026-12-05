param(
    [Parameter(Mandatory=$true)][string]$FreezeManifestPath,
    [Parameter(Mandatory=$true)][string]$FreezeReceiptPath,
    [Parameter(Mandatory=$true)][string]$RunnerSourcePath,
    [Parameter(Mandatory=$true)][string]$AllocationSourcePath,
    [Parameter(Mandatory=$true)][string]$RunnerArchivePath,
    [Parameter(Mandatory=$true)][string]$AllocationArchivePath,
    [Parameter(Mandatory=$true)][string]$CopyReceiptPath,
    [Parameter(Mandatory=$true)][string]$FreezeBManifestPath,
    [Parameter(Mandatory=$true)][string]$FreezeBReceiptPath
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Get-Sha256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Write-NewJson([string]$Path,$Value) {
    if (Test-Path -LiteralPath $Path) { throw "Refusing to overwrite: $Path" }
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $Value -Depth 32) + "`n")
    $stream = [IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.Write($bytes,0,$bytes.Length); $stream.Flush($true) }
    finally { $stream.Dispose() }
}

function Copy-Exact([string]$Source,[string]$Destination) {
    if (!(Test-Path -LiteralPath $Source -PathType Leaf)) { throw "Build output is absent: $Source" }
    if (Test-Path -LiteralPath $Destination) { throw "Refusing to overwrite archived executable: $Destination" }
    $sourceStream = [IO.File]::Open($Source,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try {
        $destinationStream = [IO.File]::Open($Destination,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read)
        try { $sourceStream.CopyTo($destinationStream,1048576); $destinationStream.Flush($true) }
        finally { $destinationStream.Dispose() }
    } finally { $sourceStream.Dispose() }
    $sourceItem = Get-Item -LiteralPath $Source
    $destinationItem = Get-Item -LiteralPath $Destination
    $sourceHash = Get-Sha256 $Source
    $destinationHash = Get-Sha256 $Destination
    if ([int64]$sourceItem.Length -ne [int64]$destinationItem.Length -or $sourceHash -cne $destinationHash) { throw "Archived executable differs from build output: $Destination" }
    [ordered]@{source_path=[IO.Path]::GetFullPath($Source);archive_path=[IO.Path]::GetFullPath($Destination);bytes=[int64]$destinationItem.Length;source_sha256=$sourceHash;archive_sha256=$destinationHash;byte_identical=$true}
}

$started = [DateTime]::UtcNow
$manifestPath = [IO.Path]::GetFullPath($FreezeManifestPath)
$freezeAHash = Get-Sha256 $manifestPath
$freezeAReceipt = Get-Content -LiteralPath $FreezeReceiptPath -Raw | ConvertFrom-Json -AsHashtable
if ([string]$freezeAReceipt.status -cne 'SEALED' -or [string]$freezeAReceipt.freeze_manifest_sha256 -cne $freezeAHash) { throw 'Freeze A receipt is invalid.' }
$root = [IO.Path]::GetFullPath([string](Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable).experiment_root)
$expectedTarget = [IO.Path]::GetFullPath([string](Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable).execution.target_directory).TrimEnd('\')
$authorizedTarget = [IO.Path]::GetFullPath('D:\phoenix-target-overgraph\turboquant-refinery-r01-eq1-v04-attempt12\target').TrimEnd('\')
if (![string]::Equals($expectedTarget,$authorizedTarget,[StringComparison]::OrdinalIgnoreCase)) { throw 'Refusing an unapproved Cargo target.' }
$runnerSource = [IO.Path]::GetFullPath($RunnerSourcePath)
$allocationSource = [IO.Path]::GetFullPath($AllocationSourcePath)
foreach ($source in @($runnerSource,$allocationSource)) {
    if (!$source.StartsWith($expectedTarget + '\',[StringComparison]::OrdinalIgnoreCase)) { throw "Build output is outside the authorized target: $source" }
}
$runnerBuildReceipt = Get-Content -LiteralPath (Join-Path $root 'evidence\receipts\build-runner-v04.json') -Raw | ConvertFrom-Json -AsHashtable
$allocationBuildReceipt = Get-Content -LiteralPath (Join-Path $root 'evidence\receipts\build-alloc-v04.json') -Raw | ConvertFrom-Json -AsHashtable
foreach ($build in @($runnerBuildReceipt,$allocationBuildReceipt)) {
    if ([string]$build.status -cne 'PASS' -or [string]$build.freeze_a_manifest_sha256 -cne $freezeAHash) { throw 'Both frozen release builds must pass before Freeze B.' }
}
$checker = Join-Path $root 'scripts\Test-FrozenInventory-v04.ps1'
$inventoryOutput = & $checker -FreezeManifestPath $manifestPath
$inventory = $inventoryOutput | ConvertFrom-Json -AsHashtable
if ([string]$inventory.status -cne 'PASS') { throw 'Freeze A source inventory failed before binary archival.' }
$runnerCopy = Copy-Exact $runnerSource ([IO.Path]::GetFullPath($RunnerArchivePath))
$allocationCopy = Copy-Exact $allocationSource ([IO.Path]::GetFullPath($AllocationArchivePath))
$copyReceipt = [ordered]@{
    schema='tq-eq1-v04-binary-copy-verification/v1';identity='tq-r01-eq1-v04-binary-copy-verification';status='PASS'
    freeze_a_manifest_sha256=$freezeAHash;recorded_utc=[DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    authorized_target=$expectedTarget;runner=$runnerCopy;allocation=$allocationCopy;source_inventory_status=$inventory.status
}
Write-NewJson ([IO.Path]::GetFullPath($CopyReceiptPath)) $copyReceipt
$copyHash = Get-Sha256 $CopyReceiptPath
$executables = @(
    [ordered]@{name='eq1-runner-v04.exe';path=[IO.Path]::GetFullPath($RunnerArchivePath);bytes=$runnerCopy.bytes;sha256=$runnerCopy.archive_sha256},
    [ordered]@{name='eq1-alloc-v04.exe';path=[IO.Path]::GetFullPath($AllocationArchivePath);bytes=$allocationCopy.bytes;sha256=$allocationCopy.archive_sha256}
)
$builds = @(
    [ordered]@{command_id='build-runner-v04';receipt_sha256=(Get-Sha256 (Join-Path $root 'evidence\receipts\build-runner-v04.json'));stdout_sha256=(Get-Sha256 (Join-Path $root 'evidence\raw\build-runner-v04.stdout.log'));stderr_sha256=(Get-Sha256 (Join-Path $root 'evidence\raw\build-runner-v04.stderr.log'))},
    [ordered]@{command_id='build-alloc-v04';receipt_sha256=(Get-Sha256 (Join-Path $root 'evidence\receipts\build-alloc-v04.json'));stdout_sha256=(Get-Sha256 (Join-Path $root 'evidence\raw\build-alloc-v04.stdout.log'));stderr_sha256=(Get-Sha256 (Join-Path $root 'evidence\raw\build-alloc-v04.stderr.log'))}
)
$freezeB = [ordered]@{
    schema='tq-eq1-freeze-b/v1';identity='tq-r01-eq1-freeze-b-v04';status='SEALED'
    frozen_utc=[DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ');freeze_a_manifest_sha256=$freezeAHash
    source_inventory_before_archive=$inventory;builds=$builds;binary_copy_receipt_sha256=$copyHash;executables=$executables
    measurements_started=$false;authorized_target=$expectedTarget
}
Write-NewJson ([IO.Path]::GetFullPath($FreezeBManifestPath)) $freezeB
$freezeBHash = Get-Sha256 $FreezeBManifestPath
$freezeBReceipt = [ordered]@{
    schema='tq-eq1-freeze-b-receipt/v1';identity='tq-r01-eq1-freeze-b-receipt-v04';status='SEALED'
    frozen_utc=$freezeB.frozen_utc;freeze_a_manifest_sha256=$freezeAHash
    freeze_b_manifest_path=[IO.Path]::GetFullPath($FreezeBManifestPath);freeze_b_manifest_sha256=$freezeBHash
    executables=$executables;binary_copy_receipt_sha256=$copyHash;measurements_started=$false
}
Write-NewJson ([IO.Path]::GetFullPath($FreezeBReceiptPath)) $freezeBReceipt
Write-Output (ConvertTo-Json -InputObject ([ordered]@{status='FREEZE_B_SEALED';freeze_a_manifest_sha256=$freezeAHash;freeze_b_manifest_sha256=$freezeBHash;runner_sha256=$runnerCopy.archive_sha256;allocation_sha256=$allocationCopy.archive_sha256;copy_receipt_sha256=$copyHash;elapsed_seconds=([DateTime]::UtcNow-$started).TotalSeconds}) -Compress)
