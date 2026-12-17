param()

$ErrorActionPreference = 'Stop'
$campaignRoot = Split-Path -Parent $PSScriptRoot
$artifactRoot = Join-Path $campaignRoot 'artifacts\stage-a\associative-recall-cpu-v02'
$receiptPath = Join-Path $artifactRoot 'process-tree-cpu-receipts.jsonl'
$attemptCpuBudgetSeconds = 10.75 * 3600.0
$runNames = @('CMM-seed-0', 'CMM-seed-1', 'CMM-seed-2', 'CTM-seed-0', 'CTM-seed-1', 'CTM-seed-2')
$cpuByRun = @{'CMM-seed-0' = 4482.0}
$finalized = [Collections.Generic.HashSet[string]]::new()
$lastActiveUtc = [DateTime]::UtcNow
$lastHeartbeat = [DateTime]::UtcNow
$resourceStop = $false

function Get-CurrentRunCpu([object[]]$rows) {
    $result = @{}
    foreach ($row in $rows) {
        if ($row.CommandLine -notmatch 'D:\\cmm-01-developing-organism-v01\\envs\\cmm-cpu\\Scripts\\python.exe.*model=(CMM|CTM).*task=AssociativeRecall.*seed=(\d+)') { continue }
        $modelName = $Matches[1]
        $seedNumber = $Matches[2]
        $runName = "$modelName-seed-$seedNumber"
        $seconds = ([double]$row.KernelModeTime + [double]$row.UserModeTime) / 10000000.0
        if (-not $result.ContainsKey($runName)) { $result[$runName] = 0.0 }
        $result[$runName] += $seconds
    }
    return $result
}

function Add-CompletionReceipt([string]$runName, [double]$seconds, [bool]$hasSummary, [string]$status) {
    if (-not $finalized.Add($runName)) { return }
    $seedNumber = [int]($runName -replace '^.*-seed-', '')
    $modelName = $runName -replace '-seed-\d+$', ''
    $runDir = Join-Path $artifactRoot $runName
    $receipt = [ordered]@{
        run = $runName
        model = $modelName
        seed = $seedNumber
        status = $status
        process_tree_cpu_seconds_lower_bound = [math]::Round($seconds, 3)
        process_tree_cpu_hours_lower_bound = [math]::Round($seconds / 3600.0, 6)
        summary_json_present = $hasSummary
        sampling_method = 'Sum of Win32_Process KernelModeTime and UserModeTime for the venv launcher and all Python descendants, sampled every 2 seconds; value is a lower bound.'
        sampled_utc = [DateTime]::UtcNow.ToString('o')
    }
    ($receipt | ConvertTo-Json -Depth 5 -Compress) | Add-Content -LiteralPath $receiptPath -Encoding utf8
    Write-Output ("CPU-RECEIPT {0} lower_bound={1:n0}s status={2}" -f $runName, $seconds, $status)
}

while ($true) {
    $rows = @(Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'python.exe' -and $_.CommandLine -match 'D:\\cmm-01-developing-organism-v01\\envs\\cmm-cpu\\Scripts\\python.exe' -and $_.CommandLine -match 'task=AssociativeRecall' })
    $current = Get-CurrentRunCpu -rows $rows
    if ($current.Count -gt 0) { $lastActiveUtc = [DateTime]::UtcNow }

    foreach ($runName in $current.Keys) {
        if (-not $cpuByRun.ContainsKey($runName) -or $current[$runName] -gt $cpuByRun[$runName]) {
            $cpuByRun[$runName] = $current[$runName]
        }
    }

    foreach ($runName in $runNames) {
        if ($finalized.Contains($runName)) { continue }
        $summaryPath = Join-Path (Join-Path $artifactRoot $runName) 'summary.json'
        $hasSummary = Test-Path -LiteralPath $summaryPath
        $isActive = $current.ContainsKey($runName)
        if ($hasSummary -and -not $isActive) {
            $seconds = if ($cpuByRun.ContainsKey($runName)) { [double]$cpuByRun[$runName] } else { 0.0 }
            Add-CompletionReceipt -runName $runName -seconds $seconds -hasSummary $true -status 'COMPLETED'
        }
    }

    $totalObservedCpuSeconds = 0.0
    foreach ($value in $cpuByRun.Values) { $totalObservedCpuSeconds += [double]$value }
    $now = [DateTime]::UtcNow
    if (($now - $lastHeartbeat).TotalSeconds -ge 30) {
        Write-Output ("RESOURCE-WATCH active_runs={0} observed_cpu_hours={1:n3}/{2:n2} finalized={3}/6" -f $current.Count, ($totalObservedCpuSeconds / 3600.0), ($attemptCpuBudgetSeconds / 3600.0), $finalized.Count)
        $lastHeartbeat = $now
    }

    if ($totalObservedCpuSeconds -ge $attemptCpuBudgetSeconds) {
        $resourceStop = $true
        Write-Output 'RESOURCE-WATCH budget reached; stopping only matching CMM experiment process trees.'
        foreach ($row in $rows) { & taskkill.exe /PID $row.ProcessId /T /F | Out-Null }
        break
    }

    $allSummaries = $true
    foreach ($runName in $runNames) {
        if (-not (Test-Path -LiteralPath (Join-Path (Join-Path $artifactRoot $runName) 'summary.json'))) { $allSummaries = $false; break }
    }
    if ($allSummaries -and $current.Count -eq 0) { break }
    if ($current.Count -eq 0 -and ([DateTime]::UtcNow - $lastActiveUtc).TotalSeconds -gt 120) {
        $runner = Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -match 'run_stage_a_associative_recall_screen\.ps1' }
        if ($null -eq $runner) { break }
    }
    Start-Sleep -Seconds 2
}

$totalObservedCpuSeconds = 0.0
foreach ($value in $cpuByRun.Values) { $totalObservedCpuSeconds += [double]$value }
$final = [ordered]@{
    attempt_id = 'A3-assoc-recall-cmm-vs-ctm-cpu-screen-20261212-01'
    status = if ($resourceStop) { 'STOPPED_AT_CPU_BUDGET' } elseif ($finalized.Count -eq 6) { 'ALL_RUNS_OBSERVED' } else { 'WATCH_ENDED_WITH_INCOMPLETE_RUNS' }
    run_cpu_seconds_lower_bound = $cpuByRun
    cumulative_process_tree_cpu_seconds_lower_bound = [math]::Round($totalObservedCpuSeconds, 3)
    cumulative_process_tree_cpu_hours_lower_bound = [math]::Round($totalObservedCpuSeconds / 3600.0, 6)
    finalized_run_receipts = $finalized.Count
    completed_utc = [DateTime]::UtcNow.ToString('o')
}
$final | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $artifactRoot 'process-tree-cpu-summary.json') -Encoding utf8
Write-Output ("RESOURCE-WATCH END status={0} observed_cpu_hours={1:n3}" -f $final.status, ($totalObservedCpuSeconds / 3600.0))
