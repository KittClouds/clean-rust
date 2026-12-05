param(
    [Parameter(Mandatory = $true)][string]$Executable,
    [Parameter(Mandatory = $true)][string]$Corpus,
    [Parameter(Mandatory = $true)][string]$Queries,
    [Parameter(Mandatory = $true)][string]$OutputArtifact,
    [Parameter(Mandatory = $true)][string]$ReceiptPath
)
$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path -LiteralPath $Executable).Path
$corpus = (Resolve-Path -LiteralPath $Corpus).Path
$queries = (Resolve-Path -LiteralPath $Queries).Path
$artifact = [IO.Path]::GetFullPath($OutputArtifact)
if (Test-Path -LiteralPath $artifact) { throw "Refusing to overwrite compiled artifact: $artifact" }
$receipt = [IO.Path]::GetFullPath($ReceiptPath)
$stdout = "$receipt.stdout.log"
$stderr = "$receipt.stderr.log"
$null = New-Item -ItemType Directory -Path ([IO.Path]::GetDirectoryName($receipt)) -Force
$null = New-Item -ItemType Directory -Path ([IO.Path]::GetDirectoryName($artifact)) -Force
$dBefore = [long](Get-PSDrive D).Free
$started = [DateTime]::UtcNow
$watch = [Diagnostics.Stopwatch]::StartNew()
$argumentLine = 'measure "{0}" "{1}" "{2}"' -f $corpus, $queries, $artifact
$process = Start-Process -FilePath $exe -ArgumentList $argumentLine -PassThru -NoNewWindow -RedirectStandardOutput $stdout -RedirectStandardError $stderr
$rootId = [int]$process.Id
$peakPrivate = [long]0
$peakWorkingSet = [long]0
$samples = 0
while (-not $process.HasExited) {
    $rows = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)
    $members = [System.Collections.Generic.HashSet[int]]::new()
    [void]$members.Add($rootId)
    $changed = $true
    while ($changed) {
        $changed = $false
        foreach ($row in $rows) {
            if ($members.Contains([int]$row.ParentProcessId) -and $members.Add([int]$row.ProcessId)) { $changed = $true }
        }
    }
    [long]$private = 0
    [long]$working = 0
    $captured = $false
    foreach ($id in $members) {
        try {
            $p = Get-Process -Id $id -ErrorAction Stop
            $private += [long]$p.PrivateMemorySize64
            $working += [long]$p.WorkingSet64
            $captured = $true
        } catch { }
    }
    $peakPrivate = [Math]::Max($peakPrivate, $private)
    $peakWorkingSet = [Math]::Max($peakWorkingSet, $working)
    if ($captured) { $samples++ }
    Start-Sleep -Milliseconds 150
    $process.Refresh()
}
$process.WaitForExit()
$watch.Stop()
$dAfter = [long](Get-PSDrive D).Free
$artifactInfo = Get-Item -LiteralPath $artifact
$output = Get-Content -LiteralPath $stdout -Raw | ConvertFrom-Json
$receiptObject = [ordered]@{
    schema = 'genesis.refinery.lifecycle-resource/v1'
    started_utc = $started.ToString('o')
    elapsed_ms = $watch.ElapsedMilliseconds
    exit_code = $process.ExitCode
    root_process_id = $rootId
    process_tree_samples = $samples
    sampled_peak_private_bytes = if ($samples -gt 0) { $peakPrivate } else { $null }
    sampled_peak_working_set_bytes = if ($samples -gt 0) { $peakWorkingSet } else { $null }
    process_metric_scope = 'root process and descendants sampled every 150 ms during the child sample hold; sampled, not an enforced cap'
    source_input_files_bytes = [long]((Get-Item $corpus).Length + (Get-Item $queries).Length)
    compiled_artifact_path = $artifact
    compiled_artifact_bytes = [long]$artifactInfo.Length
    compiled_artifact_sha256 = (Get-FileHash -LiteralPath $artifact -Algorithm SHA256).Hash.ToLowerInvariant()
    drive_d_free_before_bytes = $dBefore
    drive_d_free_after_bytes = $dAfter
    drive_d_free_delta_bytes = ($dBefore - $dAfter)
    lifecycle_measurement = $output
    stdout_log = $stdout
    stderr_log = $stderr
}
$receiptObject | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $receipt -Encoding utf8
if ($process.ExitCode -ne 0) {
    Get-Content -LiteralPath $stderr
    throw "Lifecycle measurement failed; receipt: $receipt"
}
Write-Output ($output | ConvertTo-Json -Compress -Depth 12)
Write-Output "RESOURCE_RECEIPT=$receipt"
