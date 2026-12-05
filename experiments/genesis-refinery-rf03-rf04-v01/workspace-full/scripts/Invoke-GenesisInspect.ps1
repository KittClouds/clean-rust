[CmdletBinding(DefaultParameterSetName = 'MetadataOnly')]
param(
    [Parameter(Mandatory = $true)]
    [string] $Executable,
    [Parameter(Mandatory = $true)]
    [string] $Request,
    [Parameter(ParameterSetName = 'Allow')]
    [switch] $AllowSourceBytes,
    [Parameter(ParameterSetName = 'Deny')]
    [switch] $DenySourceBytes,
    [switch] $Quiet,
    [string] $Receipt
)

$ErrorActionPreference = 'Stop'
$hardDeadlineMilliseconds = 10000
$maximumOutputBytes = 1MB
$workspace = Split-Path -Parent $PSScriptRoot
$requestRoot = [IO.Path]::GetFullPath((Resolve-Path (Join-Path $workspace 'requests\ge03i-a002')).Path)
$receiptRoot = [IO.Path]::GetFullPath((Resolve-Path (Join-Path $workspace 'receipts\ge03i-a002')).Path)
$resourceLedgerPath = Join-Path $receiptRoot 'GE03I-RESOURCE-LEDGER.jsonl'
$targetRoot = 'D:\phoenix-target-overgraph\genesis-inspect-ge03i-a002\target'
$tempRoot = 'D:\phoenix-target-overgraph\genesis-inspect-ge03i-a002\tmp'
$buildManifestPath = Join-Path $receiptRoot 'GE03I-BUILD-MANIFEST-V01.json'
$runnerPath = Join-Path $PSScriptRoot 'WinJobRunner.cs'

function Test-PathUnderRoot([string] $Path, [string] $Root) {
    $normalizedRoot = $Root.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
    $prefix = $normalizedRoot + [IO.Path]::DirectorySeparatorChar
    return $Path.Equals($normalizedRoot, [StringComparison]::OrdinalIgnoreCase) -or
        $Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)
}

function Write-CreateNew([string] $Path, [byte[]] $Bytes) {
    $stream = [IO.FileStream]::new($Path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try { $stream.Write($Bytes, 0, $Bytes.Length); $stream.Flush($true) }
    finally { $stream.Dispose() }
}

function Publish-Receipt([string] $Text, [string] $ReceiptPath) {
    $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
    if ($bytes.Length -gt $maximumOutputBytes) { throw 'Receipt exceeded the 1 MiB output bound.' }
    if ($ReceiptPath) { Write-CreateNew $ReceiptPath $bytes }
    if (-not $Quiet) { [Console]::Out.Write($Text) }
}

function Write-ResourceEvent([object] $Record) {
    $json = ConvertTo-Json -InputObject $Record -Compress -Depth 8
    $bytes = ([Text.UTF8Encoding]::new($false)).GetBytes($json + "`n")
    $stream = [IO.FileStream]::new($resourceLedgerPath, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::Read)
    try { $stream.Write($bytes, 0, $bytes.Length); $stream.Flush($true) }
    finally { $stream.Dispose() }
}

function Write-TimeoutReceipt([string] $RequestId, [string] $ReceiptPath) {
    $record = [ordered]@{
        schema = 'genesis.inspect.receipt/v1'
        request_id = $RequestId
        disposition = 'incomplete'
        failed_stage = 'deadline'
        reason = 'hard_process_deadline_exceeded'
        elapsed_ms = $hardDeadlineMilliseconds
    }
    $json = ($record | ConvertTo-Json -Compress)
    $bytes = [Text.Encoding]::UTF8.GetBytes($json + "`n")
    if ($bytes.Length -gt 4096) { throw 'Timeout receipt exceeded its fixed bound.' }
    if ($ReceiptPath) { Write-CreateNew $ReceiptPath $bytes }
    if (-not $Quiet) { [Console]::Out.Write($json + "`n") }
}

function Write-ResourceLimitReceipt([string] $RequestId, [string] $ReceiptPath, [long] $ElapsedMilliseconds) {
    $record = [ordered]@{
        schema = 'genesis.inspect.receipt/v1'
        request_id = $RequestId
        disposition = 'incomplete'
        failed_stage = 'resource_supervision'
        reason = 'process_group_or_output_limit_reached'
        elapsed_ms = $ElapsedMilliseconds
    }
    $json = ($record | ConvertTo-Json -Compress)
    $bytes = [Text.Encoding]::UTF8.GetBytes($json + "`n")
    if ($ReceiptPath) { Write-CreateNew $ReceiptPath $bytes }
    if (-not $Quiet) { [Console]::Out.Write($json + "`n") }
}

$oldTemp = [Environment]::GetEnvironmentVariable('TEMP', 'Process')
$oldTmp = [Environment]::GetEnvironmentVariable('TMP', 'Process')
$stdoutPath = $null
$stderrPath = $null
try {
    $exePath = [IO.Path]::GetFullPath((Resolve-Path -LiteralPath $Executable).Path)
    $requestPath = [IO.Path]::GetFullPath((Resolve-Path -LiteralPath $Request).Path)
    if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) { throw 'Executable file is unavailable.' }
    if (-not (Test-Path -LiteralPath $requestPath -PathType Leaf)) { throw 'Request file is unavailable.' }
    if (-not (Test-PathUnderRoot $requestPath $requestRoot)) { throw 'Request is outside the configured request directory.' }
    if (-not (Test-PathUnderRoot $exePath $targetRoot)) { throw 'Executable is outside the attempt target directory.' }
    $requestInfo = Get-Item -LiteralPath $requestPath
    if ($requestInfo.Length -gt 64KB) { throw 'Request exceeds the 64 KiB input limit.' }
    $requestObject = Get-Content -LiteralPath $requestPath -Raw | ConvertFrom-Json
    if ($requestObject.schema -ne 'genesis.inspect.request/v1') { throw 'Request schema is invalid.' }
    $requestId = [string]$requestObject.request_id

    $receiptPath = $null
    if ($Receipt) {
        $receiptParent = [IO.Path]::GetFullPath((Resolve-Path -LiteralPath (Split-Path -Parent $Receipt)).Path)
        $receiptPath = Join-Path $receiptParent (Split-Path -Leaf $Receipt)
        if (-not (Test-PathUnderRoot $receiptPath $receiptRoot)) { throw 'Receipt is outside the configured output directory.' }
        if (Test-Path -LiteralPath $receiptPath) { throw 'Receipt path already exists.' }
    }

    if (-not (Test-Path -LiteralPath $buildManifestPath -PathType Leaf)) { throw 'Verified executable build manifest is missing.' }
    $buildManifest = Get-Content -LiteralPath $buildManifestPath -Raw | ConvertFrom-Json
    if ($buildManifest.schema -ne 'genesis.ge03i.build-manifest/v1' -or $buildManifest.status -ne 'verified') {
        throw 'Executable build manifest is not in verified state.'
    }
    $manifestExePath = [IO.Path]::GetFullPath([string]$buildManifest.binary_path)
    $manifestExeHash = ([string]$buildManifest.binary_sha256).ToLowerInvariant()
    if ($manifestExeHash -notmatch '^[0-9a-f]{64}$' -or
        -not $exePath.Equals($manifestExePath, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Executable identity does not match the build manifest.'
    }
    $actualExeHash = (Get-FileHash -LiteralPath $exePath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualExeHash -ne $manifestExeHash) { throw 'Executable SHA-256 does not match the build manifest.' }
    if (-not (Test-Path -LiteralPath $tempRoot -PathType Container)) { throw 'The isolated D: temporary directory is unavailable.' }
    $drive = [IO.DriveInfo]::new('D:\')
    if ($drive.AvailableFreeSpace -le 256MB) { throw 'Insufficient D: headroom for the bounded Inspector invocation.' }
    $ledgerRows = @([IO.File]::ReadAllLines($resourceLedgerPath) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_ | ConvertFrom-Json })
    $cliRows = @($ledgerRows | Where-Object { $_.schema -eq 'genesis.ge03i.cli-resource-event/v1' })
    if ($cliRows.Count -ge 128) { throw 'The 128-invocation Inspector allowance is exhausted.' }
    $baseline = $ledgerRows | Where-Object { $_.schema -eq 'genesis.ge03i.resource-baseline/v1' } | Select-Object -First 1
    if (-not $baseline) { throw 'The cumulative D: resource baseline is unavailable.' }
    $attemptInitialFree = [UInt64]$baseline.initial_d_free_bytes
    $attemptGrowthLimit = [UInt64]$baseline.d_growth_ceiling_bytes
    $growthNow = if ([UInt64]$drive.AvailableFreeSpace -lt $attemptInitialFree) { $attemptInitialFree - [UInt64]$drive.AvailableFreeSpace } else { [UInt64]0 }
    if ($growthNow -ge $attemptGrowthLimit) { throw 'The cumulative 8 GiB D: growth allowance is exhausted.' }
    [Environment]::SetEnvironmentVariable('TEMP', $tempRoot, 'Process')
    [Environment]::SetEnvironmentVariable('TMP', $tempRoot, 'Process')
    if (-not ('WinJobRunner' -as [type])) { Add-Type -Path $runnerPath }

    $stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ') + '-' + [Guid]::NewGuid().ToString('N')
    $stdoutPath = Join-Path $tempRoot ($stamp + '.stdout.tmp')
    $stderrPath = Join-Path $tempRoot ($stamp + '.stderr.tmp')
    $arguments = @('inspect', '--request', $requestPath)
    if ($AllowSourceBytes) { $arguments += '--allow-source-bytes' }
    if ($DenySourceBytes) { $arguments += '--deny-source-bytes' }
    $result = [WinJobRunner]::Run(
        $exePath,
        [string[]]$arguments,
        $workspace,
        $stdoutPath,
        $stderrPath,
        'D:\',
        $attemptInitialFree,
        [UInt64](1024MB),
        $attemptGrowthLimit,
        [UInt64]$maximumOutputBytes,
        10
    )
    $stdout = if (Test-Path -LiteralPath $stdoutPath) { [IO.File]::ReadAllText($stdoutPath, [Text.Encoding]::UTF8) } else { '' }
    $stderr = if (Test-Path -LiteralPath $stderrPath) { [IO.File]::ReadAllText($stderrPath, [Text.Encoding]::UTF8) } else { '' }
    if ($stderr) { [Console]::Error.Write($stderr) }
    $cliStatus = if ($result.TimedOut) { 'timed_out' } elseif ($result.ResourceLimitReached) { 'resource_limit' } elseif ($result.ExitCode -eq 0) { 'completed' } else { 'command_failed' }
    Write-ResourceEvent ([ordered]@{
        schema = 'genesis.ge03i.cli-resource-event/v1'
        attempt = 'genesis-standalone-ge03i-20261204-a002'
        invocation_index = $cliRows.Count + 1
        request_id = $requestId
        timestamp_utc = [DateTime]::UtcNow.ToString('o')
        status = $cliStatus
        exit_code = [UInt32]$result.ExitCode
        elapsed_milliseconds = [Int64]$result.ElapsedMilliseconds
        hard_deadline_seconds = 10
        process_group_commit_limit_bytes = [UInt64](1024MB)
        peak_process_group_commit_bytes = [UInt64]$result.PeakJobCommitBytes
        initial_d_free_bytes = $attemptInitialFree
        peak_d_growth_bytes = [UInt64]$result.PeakDiskGrowthBytes
        d_growth_limit_bytes = $attemptGrowthLimit
        diagnostic_bytes = [UInt64]$result.DiagnosticBytes
        stdout_bytes = [UInt64][Text.Encoding]::UTF8.GetByteCount($stdout)
        stderr_bytes = [UInt64][Text.Encoding]::UTF8.GetByteCount($stderr)
    })
    if ($result.TimedOut) {
        Write-TimeoutReceipt $requestId $receiptPath
        exit 5
    }
    if ($result.ResourceLimitReached) {
        Write-ResourceLimitReceipt $requestId $receiptPath $result.ElapsedMilliseconds
        exit 5
    }
    $receiptObject = $stdout | ConvertFrom-Json
    if ($receiptObject.schema -ne 'genesis.inspect.receipt/v1') { throw 'Inspector did not return a v1 JSON receipt.' }
    if ($receiptObject.deterministic.request_id -and $receiptObject.deterministic.request_id -ne $requestId) {
        throw 'Receipt request identity does not match the submitted request.'
    }
    if ($receiptObject.execution.executable_sha256 -and $receiptObject.execution.executable_sha256 -ne $manifestExeHash) {
        throw 'Receipt executable identity does not match the build manifest.'
    }
    Publish-Receipt $stdout $receiptPath
    exit [int]$result.ExitCode
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 2
}
finally {
    foreach ($path in @($stdoutPath, $stderrPath)) {
        if ($path -and (Test-Path -LiteralPath $path -PathType Leaf)) {
            Remove-Item -LiteralPath $path -Force
        }
    }
    [Environment]::SetEnvironmentVariable('TEMP', $oldTemp, 'Process')
    [Environment]::SetEnvironmentVariable('TMP', $oldTmp, 'Process')
}
