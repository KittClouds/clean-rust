#Requires -Version 5.1
#Requires -RunAsAdministrator
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = 'C:\ProgramData\Kammi-Library-Custody-v03'
$review = Join-Path $root 'review'
$source = Join-Path $review 'live-cutover-receipt-v02.json'
$statusPath = Join-Path $review 'live-health-v01.json'
$monitorPath = Join-Path $root 'live-v01\Invoke-KammiProtectedMonitor-v03.ps1'
$writerPath = Join-Path $root 'runtime\bin\kammi-ledgerd.exe'
$monitorTask = 'KammiLibraryProtectedMonitor-v01'
$writerTask = 'KammiLibraryProtectedWriter-v01'
$oldTask = 'KammiLibraryMonitor'
$report = [ordered]@{schema='kammi.live-custody-cutover.v1';status='LIVE_CUTOVER_INCOMPLETE';stage='VERIFY_CURRENT_WRITER';stage5_authorized=$false}

function Get-BoundListener([int]$ExpectedPid) {
    $listener = @(Get-NetTCPConnection -LocalPort 8765 -State Listen)
    if ($listener.Count -ne 1 -or $listener[0].LocalAddress -ne '127.0.0.1' -or
        $listener[0].OwningProcess -ne $ExpectedPid) { throw 'CUTOVER_COMPLETION_LISTENER_MISMATCH' }
    $process = Get-CimInstance Win32_Process -Filter "ProcessId = $ExpectedPid"
    if ($process.ExecutablePath -ne $writerPath -or
        (Invoke-CimMethod -InputObject $process -MethodName GetOwnerSid).Sid -ne 'S-1-5-18') {
        throw 'CUTOVER_COMPLETION_WRITER_MISMATCH'
    }
    $listener[0]
}

function Wait-HealthySample([int]$ExpectedPid,[string]$PreviousUtc) {
    $deadline = [DateTime]::UtcNow.AddSeconds(40)
    do {
        Start-Sleep -Milliseconds 400
        $health = Get-Content -Raw -LiteralPath $statusPath | ConvertFrom-Json
        if ($health.sampled_utc -ne $PreviousUtc) {
            if ($health.status -ne 'HEALTHY' -or $health.writer_pid -ne $ExpectedPid -or
                $health.projection_lag -ne 0 -or
                $health.acceptance_identity -ne 'sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7') {
                throw 'CUTOVER_MONITOR_FRESH_SAMPLE_UNHEALTHY'
            }
            return $health
        }
    } while ([DateTime]::UtcNow -lt $deadline)
    throw 'CUTOVER_MONITOR_FRESH_SAMPLE_TIMEOUT'
}

try {
    $prior = Get-Content -Raw -LiteralPath $source | ConvertFrom-Json
    if ($prior.status -ne 'LIVE_CUTOVER_INCOMPLETE' -or $prior.failure_code -ne 'CUTOVER_SYSTEM_MONITOR_UNHEALTHY' -or
        $prior.retired_bearer_http_status -ne 401 -or $prior.protected_writer_pid -ne $prior.listener_pid_at_exit) {
        throw 'CUTOVER_COMPLETION_PREDECESSOR_MISMATCH'
    }
    $report.predecessor_receipt_sha256 = (Get-FileHash -LiteralPath $source).Hash.ToLowerInvariant()
    $report.protected_writer_pid = [int]$prior.protected_writer_pid
    $report.final_offline_heads = $prior.final_offline_heads
    $report.first_protected_heads = $prior.first_protected_heads
    $report.protected_store_entries = $prior.protected_store_entries
    $report.retired_bearer_http_status = $prior.retired_bearer_http_status
    $report.signer_seed_preserved = $prior.signer_seed_preserved
    $null = Get-BoundListener $report.protected_writer_pid
    if ((Get-FileHash -LiteralPath $monitorPath).Hash -ne '7260B2054B1E639852291D20310989D9AF9BEC3257CF7765EBECB26A439267D8') {
        throw 'CUTOVER_COMPLETION_MONITOR_IDENTITY_MISMATCH'
    }
    $legacy = Get-ScheduledTask -TaskName $oldTask
    $writer = Get-ScheduledTask -TaskName $writerTask
    $monitor = Get-ScheduledTask -TaskName $monitorTask
    $systemNames = @('SYSTEM','NT AUTHORITY\SYSTEM','S-1-5-18')
    if ($legacy.State.ToString() -ne 'Disabled' -or $writer.Principal.UserId -notin $systemNames -or
        $monitor.Principal.UserId -notin $systemNames) { throw 'CUTOVER_COMPLETION_TASK_BINDING_MISMATCH' }
    $report.stage = 'RECHECK_SYSTEM_MONITOR'
    $before = Get-Content -Raw -LiteralPath $statusPath | ConvertFrom-Json
    Start-ScheduledTask -TaskName $monitorTask
    $sample = Wait-HealthySample $report.protected_writer_pid $before.sampled_utc
    $report.monitor_sample_utc = $sample.sampled_utc
    $report.live_heads = [ordered]@{main=$sample.journal_head; memory=$sample.memory_head; events=$sample.journal_events}
    if ($sample.journal_events -lt $prior.first_protected_heads.events) { throw 'CUTOVER_COMPLETION_HEAD_REGRESSION' }
    if ($sample.journal_events -eq $prior.first_protected_heads.events -and
        $sample.journal_head -ne $prior.first_protected_heads.main) { throw 'CUTOVER_COMPLETION_HEAD_MISMATCH' }

    $trace = Get-ScheduledTaskInfo -TaskName $monitorTask
    if ($trace.NextRunTime -le (Get-Date)) { throw 'CUTOVER_MONITOR_REPEAT_NOT_SCHEDULED' }
    $report.monitor_next_run_local = $trace.NextRunTime.ToString('o')
    $report.stage = 'ENABLE_PROTECTED_BOOT_START'
    $null = Set-ScheduledTask -TaskName $writerTask -Trigger (New-ScheduledTaskTrigger -AtStartup)
    $null = Get-BoundListener $report.protected_writer_pid
    $report.status = 'LIVE_CUTOVER_SYSTEM_CHECKS_PASS'
    $report.stage = 'COMPLETE'
} catch {
    $reason = $_.Exception.GetBaseException().Message
    $report.failure_code = if ($reason -cmatch '^[A-Z][A-Z_]{3,100}$') { $reason } else { $_.Exception.GetBaseException().GetType().Name }
    $report.failure_line = $_.InvocationInfo.ScriptLineNumber
} finally {
    $report.utc = [DateTime]::UtcNow.ToString('o')
    $path = Join-Path $review 'live-cutover-receipt-v03.json'
    $f = [IO.File]::Open($path,'CreateNew','Write','None')
    try {
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes(($report | ConvertTo-Json -Depth 6) + [Environment]::NewLine)
        $f.Write($bytes,0,$bytes.Length)
        $f.Flush($true)
    } finally { $f.Dispose() }
}
if ($report.status -ne 'LIVE_CUTOVER_SYSTEM_CHECKS_PASS') { exit 1 }
