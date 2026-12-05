param(
    [Parameter(Mandatory=$true)][string]$RepositoryRoot,
    [Parameter(Mandatory=$true)][string]$TargetDirectory,
    [Parameter(Mandatory=$true)][string]$FreezeManifestPath,
    [Parameter(Mandatory=$true)][string]$FreezeReceiptPath,
    [Parameter(Mandatory=$true)][string[]]$CargoArguments
)

$ErrorActionPreference = 'Stop'
$freezePath=[IO.Path]::GetFullPath($FreezeManifestPath)
$receiptPath=[IO.Path]::GetFullPath($FreezeReceiptPath)
if (!(Test-Path -LiteralPath $freezePath -PathType Leaf) -or !(Test-Path -LiteralPath $receiptPath -PathType Leaf)) { throw 'Freeze A is required before Cargo launch.' }
$freeze=Get-Content -LiteralPath $freezePath -Raw | ConvertFrom-Json -AsHashtable
$seal=Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable
$expectedRoot=[IO.Path]::GetFullPath('C:\code land\clean-rust\experiments\turboquant-refinery-r01-eq1-v04-attempt13')
$freezeHash=(Get-FileHash -LiteralPath $freezePath -Algorithm SHA256).Hash.ToLowerInvariant()
if ([string]$freeze.schema -cne 'tq-eq1-freeze-a/v1' -or [string]$freeze.attempt_id -cne 'tq-r01-eq1-v04-attempt13' -or [string]$freeze.status -cne 'FROZEN_BEFORE_BUILD_AND_MEASUREMENTS' -or [IO.Path]::GetFullPath([string]$freeze.experiment_root) -cne $expectedRoot -or [string]$seal.status -cne 'SEALED' -or [string]$seal.freeze_manifest_sha256 -cne $freezeHash) { throw 'Freeze A identity/seal/root mismatch; refusing Cargo.' }
if ([IO.Path]::GetFullPath([string]$freeze.execution.target_directory) -ine [IO.Path]::GetFullPath('D:\phoenix-target-overgraph\turboquant-refinery-r01-eq1-v04-attempt13\target')) { throw 'Freeze A target differs from the authorized A13 D: target.' }
$goPath=Join-Path $expectedRoot 'evidence\owner-go-issuance-v04.txt'
if ([string]$freeze.authority_issuance_record_sha256 -cne [string]$freeze.parent_bindings.owner_go_issuance_sha256 -or !(Test-Path -LiteralPath $goPath -PathType Leaf) -or (Get-FileHash -LiteralPath $goPath -Algorithm SHA256).Hash.ToLowerInvariant() -cne [string]$freeze.authority_issuance_record_sha256) { throw 'Freeze A does not bind the direct Owner GO issuance; refusing Cargo.' }
$minimumStartBytes = 1GB
$minimumRunBytes = 512MB
$expectedTarget = [System.IO.Path]::GetFullPath('D:\phoenix-target-overgraph\turboquant-refinery-r01-eq1-v04-attempt13\target').TrimEnd('\')
$actualTarget = [System.IO.Path]::GetFullPath($TargetDirectory).TrimEnd('\')
if (![string]::Equals($actualTarget, $expectedTarget, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "Refusing Cargo target outside the frozen D: target: $actualTarget"
}
$targetDrive = [System.IO.Path]::GetPathRoot($TargetDirectory).TrimEnd('\').TrimEnd(':')
if ($targetDrive -ne 'D') { throw "Refusing non-D: target drive: $targetDrive" }
$volume = Get-Volume -DriveLetter $targetDrive
if ($volume.SizeRemaining -lt $minimumStartBytes) {
    throw "Refusing Cargo start: $targetDrive`: has $($volume.SizeRemaining) bytes free; need at least $minimumStartBytes."
}
if (!(Test-Path -LiteralPath $TargetDirectory)) {
    throw "Declared Cargo target does not exist: $TargetDirectory"
}

$cargo = (Get-Command cargo.exe -ErrorAction Stop).Source
$start = [System.Diagnostics.ProcessStartInfo]::new()
$start.FileName = $cargo
$start.WorkingDirectory = $RepositoryRoot
$start.UseShellExecute = $false
$start.RedirectStandardOutput = $true
$start.RedirectStandardError = $true
foreach ($argument in $CargoArguments) { [void]$start.ArgumentList.Add($argument) }
$start.Environment['CARGO_TARGET_DIR'] = $TargetDirectory
$start.Environment['CARGO_BUILD_JOBS'] = '1'
$start.Environment['CARGO_INCREMENTAL'] = '0'
$start.Environment['CARGO_NET_OFFLINE'] = 'true'

$process = [System.Diagnostics.Process]::new()
$process.StartInfo = $start
if (!$process.Start()) { throw 'Cargo did not start.' }
$stdoutTask = $process.StandardOutput.ReadToEndAsync()
$stderrTask = $process.StandardError.ReadToEndAsync()
$minimumObserved = $volume.SizeRemaining
$aborted = $false
while (!$process.WaitForExit(100)) {
    $remaining = (Get-Volume -DriveLetter $targetDrive).SizeRemaining
    if ($remaining -lt $minimumObserved) { $minimumObserved = $remaining }
    if ($remaining -lt $minimumRunBytes) {
        $aborted = $true
        & taskkill.exe /PID $process.Id /T /F | Out-Null
        break
    }
}
if ($aborted) { $process.WaitForExit() }
$stdout = $stdoutTask.GetAwaiter().GetResult()
$stderr = $stderrTask.GetAwaiter().GetResult()
if ($stdout) { [Console]::Out.Write($stdout) }
if ($stderr) { [Console]::Error.Write($stderr) }
$exitCode = if ($aborted) { 125 } else { $process.ExitCode }
[Console]::Error.WriteLine("D-space guard: start_free=$($volume.SizeRemaining) minimum_observed=$minimumObserved run_floor=$minimumRunBytes aborted=$aborted")
exit $exitCode
