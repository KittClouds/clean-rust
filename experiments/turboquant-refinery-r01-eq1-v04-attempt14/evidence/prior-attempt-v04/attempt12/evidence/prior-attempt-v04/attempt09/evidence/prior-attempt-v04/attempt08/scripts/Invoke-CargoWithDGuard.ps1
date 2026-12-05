param(
    [Parameter(Mandatory=$true)][string]$RepositoryRoot,
    [Parameter(Mandatory=$true)][string]$TargetDirectory,
    [Parameter(Mandatory=$true)][string[]]$CargoArguments
)

$ErrorActionPreference = 'Stop'
$minimumStartBytes = 1GB
$minimumRunBytes = 512MB
$expectedTarget = [System.IO.Path]::GetFullPath('D:\phoenix-target-overgraph\turboquant-refinery-r01-eq1-v04-attempt08\target').TrimEnd('\')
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
