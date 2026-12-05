param(
    [Parameter(Mandatory=$true)][string]$Runner,
    [Parameter(Mandatory=$true)][string]$FixtureManifest,
    [Parameter(Mandatory=$true)][string]$OutputPath,
    [switch]$IncludeExtended
)

$ErrorActionPreference = 'Stop'
if (Test-Path -LiteralPath $OutputPath) { throw "Refusing to overwrite $OutputPath" }
$outputParent = Split-Path -Parent $OutputPath
if ($outputParent) { [System.IO.Directory]::CreateDirectory($outputParent) | Out-Null }
$cases = [System.Collections.Generic.List[object]]::new()
$rowsSet = if ($IncludeExtended) { @(16384,65536) } else { @(16384) }
foreach ($rows in $rowsSet) {
    foreach ($bits in @(2,4)) {
        foreach ($treatment in @('baseline','direct')) {
            $arguments = @('memory', $FixtureManifest, $treatment, "$rows", "$bits", '8', 'isotropic')
            $start = [System.Diagnostics.ProcessStartInfo]::new()
            $start.FileName = $Runner
            $start.UseShellExecute = $false
            $start.RedirectStandardOutput = $true
            $start.RedirectStandardError = $true
            $start.RedirectStandardInput = $true
            foreach ($argument in $arguments) { [void]$start.ArgumentList.Add($argument) }
            $process = [System.Diagnostics.Process]::new()
            $process.StartInfo = $start
            if (!$process.Start()) { throw "Runner did not start for $treatment rows=$rows bits=$bits" }
            $stderrTask = $process.StandardError.ReadToEndAsync()
            $readyTask = $process.StandardOutput.ReadLineAsync()
            $deadline = [DateTime]::UtcNow.AddMinutes(5)
            while (!$readyTask.IsCompleted -and [DateTime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 5 }
            if (!$readyTask.IsCompleted -or $readyTask.GetAwaiter().GetResult() -ne 'READY') {
                & taskkill.exe /PID $process.Id /T /F | Out-Null
                throw "Runner failed to reach memory-sample gate: $treatment rows=$rows bits=$bits"
            }
            $jsonTask = $process.StandardOutput.ReadToEndAsync()
            $before = Get-Process -Id $process.Id
            $peakPrivate = [int64]$before.PrivateMemorySize64
            $peakWorking = [int64]$before.WorkingSet64
            $currentPrivate = [int64]$before.PrivateMemorySize64
            $currentWorking = [int64]$before.WorkingSet64
            $samples = 0
            $started = [DateTime]::UtcNow
            $process.StandardInput.WriteLine('GO')
            $process.StandardInput.Flush()
            while (!$process.HasExited) {
                try {
                    $sample = Get-Process -Id $process.Id -ErrorAction Stop
                    $currentPrivate = [int64]$sample.PrivateMemorySize64
                    $currentWorking = [int64]$sample.WorkingSet64
                    if ($sample.PrivateMemorySize64 -gt $peakPrivate) { $peakPrivate = [int64]$sample.PrivateMemorySize64 }
                    if ($sample.WorkingSet64 -gt $peakWorking) { $peakWorking = [int64]$sample.WorkingSet64 }
                    $samples++
                } catch { }
                Start-Sleep -Milliseconds 2
            }
            $process.WaitForExit()
            $json = $jsonTask.GetAwaiter().GetResult().Trim()
            $stderr = $stderrTask.GetAwaiter().GetResult()
            if ($process.ExitCode -ne 0) { throw "Runner failed: $stderr $json" }
            $payload = $json | ConvertFrom-Json
            $cases.Add([pscustomobject]@{
                schema = 'tq-eq1-process-memory-observation/v1'
                treatment = $treatment
                rows = $rows
                dimension = 768
                bits = $bits
                workers = 8
                sampling_interval_request_ms = 2
                samples_during_encode = $samples
                elapsed_observation_ms = ([DateTime]::UtcNow - $started).TotalMilliseconds
                private_bytes_before_go = [int64]$before.PrivateMemorySize64
                last_sampled_private_bytes = $currentPrivate
                peak_sampled_private_bytes = $peakPrivate
                working_set_before_go = [int64]$before.WorkingSet64
                last_sampled_working_set = $currentWorking
                peak_sampled_working_set = $peakWorking
                runner_result = $payload
            })
        }
    }
}
$jsonOut = $cases | ConvertTo-Json -Depth 8
[IO.File]::WriteAllText($OutputPath,$jsonOut,(New-Object Text.UTF8Encoding($false)))
Write-Output "process memory observations: $($cases.Count)"
