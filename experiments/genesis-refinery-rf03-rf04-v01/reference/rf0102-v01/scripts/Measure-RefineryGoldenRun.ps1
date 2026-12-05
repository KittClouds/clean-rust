param(
    [Parameter(Mandatory = $true)][string]$Executable,
    [Parameter(Mandatory = $true)][string]$OutputDirectory,
    [Parameter(Mandatory = $true)][string]$ReceiptPath
)
$ErrorActionPreference = 'Stop'
$exePath = (Resolve-Path -LiteralPath $Executable).Path
$receiptFullPath = [System.IO.Path]::GetFullPath($ReceiptPath)
$outputFullPath = [System.IO.Path]::GetFullPath($OutputDirectory)
$outPath = "$receiptFullPath.stdout.log"
$errPath = "$receiptFullPath.stderr.log"
$null = New-Item -ItemType Directory -Path ([System.IO.Path]::GetDirectoryName($receiptFullPath)) -Force
$null = New-Item -ItemType Directory -Path $outputFullPath -Force
$dBefore = (Get-PSDrive D).Free
$started = [DateTime]::UtcNow
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$proc = Start-Process -FilePath $exePath -ArgumentList @('verify', $outputFullPath) -PassThru -NoNewWindow -RedirectStandardOutput $outPath -RedirectStandardError $errPath
$peakPrivate = 0L
$peakWorkingSet = 0L
$samples = 0
$lastCpuSeconds = 0.0
while (-not $proc.HasExited) {
    try {
        $live = Get-Process -Id $proc.Id -ErrorAction Stop
        $peakPrivate = [Math]::Max($peakPrivate, [long]$live.PrivateMemorySize64)
        $peakWorkingSet = [Math]::Max($peakWorkingSet, [long]$live.WorkingSet64)
        $lastCpuSeconds = $live.CPU
        $samples++
    } catch { }
    Start-Sleep -Milliseconds 250
    $proc.Refresh()
}
$proc.WaitForExit()
$sw.Stop()
$dAfter = (Get-PSDrive D).Free
$artifactBytes = (Get-ChildItem -LiteralPath $outputFullPath -File -Recurse | Measure-Object -Property Length -Sum).Sum
if ($null -eq $artifactBytes) { $artifactBytes = 0 }
$receipt = [ordered]@{
    schema = 'genesis.refinery.golden-resource/v1'
    executable = $exePath
    executable_sha256 = (Get-FileHash -LiteralPath $exePath -Algorithm SHA256).Hash.ToLowerInvariant()
    started_utc = $started.ToString('o')
    elapsed_ms = $sw.ElapsedMilliseconds
    exit_code = $proc.ExitCode
    process_samples = $samples
    peak_private_bytes = $peakPrivate
    peak_working_set_bytes = $peakWorkingSet
    last_sampled_cpu_seconds = $lastCpuSeconds
    retained_output_directory = $outputFullPath
    retained_artifact_bytes = [long]$artifactBytes
    drive_d_free_before_bytes = [long]$dBefore
    drive_d_free_after_bytes = [long]$dAfter
    drive_d_free_delta_bytes = [long]($dBefore - $dAfter)
    stdout_log = $outPath
    stderr_log = $errPath
}
$receipt | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $receiptFullPath -Encoding utf8
Get-Content -LiteralPath $outPath
if ($proc.ExitCode -ne 0) {
    Get-Content -LiteralPath $errPath
    throw "Golden runner exited with code $($proc.ExitCode); resource receipt: $receiptFullPath"
}
Write-Output "RESOURCE_RECEIPT=$receiptFullPath"
