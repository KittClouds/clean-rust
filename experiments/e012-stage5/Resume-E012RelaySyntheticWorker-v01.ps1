#Requires -Version 5.1
#Requires -RunAsAdministrator

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = 'C:\ProgramData\Kammi-E012-Stage5-Relay-Synthetic-v02'
$tools = 'C:\ProgramData\Kammi-E012-Stage5-Relay-Tools-v02'
$runtime = Join-Path $root 'runtime'
$workBoundary = 'D:\Kammi-E012-Stage5-Relay-Synthetic-Work-v02'
$work = Join-Path $workBoundary 'worker'
$result = Join-Path $root 'worker-result'
$sealed = Join-Path $root 'sealed'
$predecessor = '4a5c34417b3f0f84535d9e5fc326cf832c93325e66f44f6a018a9ed4495c96e9'
$priorPath = Join-Path $root 'review\host-receipt.json'
$out = Join-Path $root 'review\host-recovery-receipt-v01.json'
$packageSha = '26930285992edeee22d9ce939ba6ad119147eedc58a83c925b4535039df54361'
$package = Join-Path $PSScriptRoot 'RELAY-PACKAGE-v02.json'
$taskName = 'E012-Stage5-Relay-Synthetic-Worker-v02'
$productionTask = 'E012-Stage5-Relay-Production-Worker-v01'
function Hash([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }
function TaskHash($Task) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Task.Xml))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
}
if ((Hash $priorPath) -cne $predecessor -or (Hash $package) -cne $packageSha -or (Test-Path -LiteralPath $out)) {
    throw 'SYNTHETIC_RECOVERY_PROVENANCE_MISMATCH'
}
$prior = Get-Content -LiteralPath $priorPath -Raw | ConvertFrom-Json
if ($prior.stage -cne 'WORKER' -or $prior.worker_task_result -ne -2147024629 -or
    (Test-Path -LiteralPath (Join-Path $result 'matrix-output')) -or
    (Test-Path -LiteralPath (Join-Path $result 'worker-identity.json'))) { throw 'SYNTHETIC_RECOVERY_NOT_A_PRESTART_REFUSAL' }
$summary = [ordered]@{schema='kammi.e012.stage5-relay-host-recovery-receipt.v1';scope='synthetic'
    status='INCOMPLETE';predecessor_sha256=$predecessor;package_manifest_sha256=$packageSha
    worker_sid=$prior.worker_sid;unstarted_production_task=$prior.unstarted_production_task
    worker_task=$prior.worker_task;task_xml_changed=$false;production_task_started=$false}
$workLease = $null
$stage = 'CHECK_PROTECTED_BINDINGS'
try {
    $files = Get-Content -LiteralPath $package -Raw | ConvertFrom-Json
    foreach ($member in $files.PSObject.Properties) {
        if ((Hash (Join-Path $runtime $member.Name)) -cne $member.Value) { throw 'RECOVERY_PACKAGE_MEMBER_MISMATCH' }
    }
    Add-Type -Language CSharp -TypeDefinition ([IO.File]::ReadAllText((Join-Path $runtime 'Stage5HoldWorkRoot-v02.cs')))
    $workLease = [Stage5HoldWorkRoot]::Open($workBoundary)
    $drive = [IO.DriveInfo]::new('D')
    if ($drive.AvailableFreeSpace -lt 32GB) { throw 'PRIVATE_TARGET_DRIVE_CAPACITY_UNAVAILABLE' }
    $summary.private_target = [ordered]@{root=$workBoundary;working_directory=$work;drive='D:';no_delete_share_held=$true
        initial_free_bytes=$drive.AvailableFreeSpace;minimum_initial_free_bytes=32GB;abort_if_free_below_bytes=16GB;hard_disk_quota=$false}
    $service = New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $folder = $service.GetFolder('\')
    $task = $folder.GetTask($taskName)
    $future = $folder.GetTask($productionTask)
    if ((TaskHash $task) -cne $prior.worker_task.xml_sha256 -or
        (TaskHash $future) -cne $prior.unstarted_production_task.xml_sha256 -or
        $future.LastRunTime -ge [DateTime]::Now.AddHours(-24) -or $task.State -in @(2,4) -or
        $task.GetSecurityDescriptor(4) -cne $prior.worker_task.sddl) { throw 'RECOVERY_TASK_IDENTITY_MISMATCH' }
    $startIn = Join-Path $root 'work'
    if ($task.Definition.Actions.Item(1).WorkingDirectory -cne $startIn -or (Test-Path -LiteralPath $startIn)) {
        throw 'SCHEDULER_START_IN_REFUSAL_MISMATCH'
    }
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $admins = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
    $system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
    $worker = [Security.Principal.SecurityIdentifier]::new($prior.worker_sid)
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true,$false)
    foreach ($sid in $admins,$system) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl','None','None','Allow'))
    }
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($worker,'ReadAndExecute','None','None','Allow'))
    $null = [IO.Directory]::CreateDirectory($startIn,$acl)
    if ((Get-Item -LiteralPath $startIn).Attributes -band [IO.FileAttributes]::ReparsePoint -or
        !(Get-Acl -LiteralPath $startIn).AreAccessRulesProtected) { throw 'RECOVERY_START_IN_DACL_NOT_PROTECTED' }
    $summary.scheduler_start_in = [ordered]@{path=$startIn;sddl=(Get-Acl -LiteralPath $startIn).Sddl
        actual_compile_work=$work;placeholder_only=$true}

    $stage = 'WORKER'
    $previous = $task.LastRunTime
    $null = $task.Run($null)
    $deadline = [DateTime]::UtcNow.AddSeconds(510)
    do {
        Start-Sleep -Seconds 1
        $task = $folder.GetTask($taskName)
        if ([DateTime]::UtcNow -ge $deadline -or $drive.AvailableFreeSpace -lt 16GB) {
            if ($task.State -in @(2,4)) { $task.Stop(0) }
            throw 'RECOVERY_WORKER_BUDGET_STOP'
        }
    } until ($task.LastRunTime -ne $previous -and $task.State -notin @(2,4))
    $summary.worker_task_result = $task.LastTaskResult
    if ($task.LastTaskResult -ne 0) { throw 'RECOVERY_WORKER_TASK_FAILED' }
    $stage = 'SEAL'
    $transfer = & (Join-Path $runtime 'Copy-E012RelayResultWindows-v01.ps1') -WorkerResultRoot $result -PrivateSealRoot $sealed
    $summary.pinned_copies = ($transfer | Out-String) | ConvertFrom-Json
    $identityPath = Join-Path $sealed 'worker-identity.json'
    $null = [KammiPinnedFileRelay]::CopyVerifiedRegularFile($result,(Join-Path $result 'worker-identity.json'),$identityPath,65536)
    $identity = Get-Content -LiteralPath $identityPath -Raw | ConvertFrom-Json
    if ($identity.worker_sid -cne $prior.worker_sid -or $identity.administrative -or
        !$identity.private_canary_read_denied -or !$identity.inputs_read_only -or
        !$identity.existing_receipt_write_denied -or !$identity.outbound_blocked_by_policy -or
        $identity.worker_private_work_root -cne $work -or $identity.exit_code -ne 0 -or
        $identity.binding_sha256 -cne (Hash (Join-Path $root 'input\relay-binding.json'))) {
        throw 'RECOVERY_WORKER_IDENTITY_RECEIPT_MISMATCH'
    }
    $summary.worker_identity_sha256 = Hash $identityPath
    $summary.worker_checks = [ordered]@{private_canary_read_denied=$true;inputs_read_only=$true;
        existing_receipt_write_denied=$true;outbound_blocked_by_policy=$true}
    $python = Join-Path $tools 'python\python.exe'
    $control = Join-Path $runtime 'stage5_relay_control.py'
    & $python -I -B $control 'seal' $root $tools --work-root $work --timeout-seconds 480
    if ($LASTEXITCODE -ne 0) { throw 'RECOVERY_RECEIPT_VERIFICATION_FAILED' }
    $privateReceipt = Join-Path $sealed 'relay-receipt.json'
    $verified = Get-Content -LiteralPath $privateReceipt -Raw | ConvertFrom-Json
    $summary.checked_synthetic_executions = $verified.checks_verified
    $summary.private_receipt_sha256 = Hash $privateReceipt
    $summary.private_target.final_free_bytes = $drive.AvailableFreeSpace
    $summary.status = 'SYNTHETIC_SEPARATE_WORKER_VERIFIED'
    $stage = 'COMPLETE'
} catch {
    $summary.failure_type = $_.Exception.GetType().Name
    $summary.failure_line = $_.InvocationInfo.ScriptLineNumber
    if ($_.Exception.Message -cmatch '^[A-Z][A-Z0-9_]{3,100}$') { $summary.failure_code = $_.Exception.Message }
    throw
} finally {
    if ($workLease) { $workLease.Dispose() }
    $summary.stage = $stage
    $summary.utc = [DateTime]::UtcNow.ToString('o')
    $file = [IO.File]::Open($out,'CreateNew','Write','None')
    try {
        $data = [Text.UTF8Encoding]::new($false).GetBytes(($summary | ConvertTo-Json -Depth 9) + "`n")
        $file.Write($data,0,$data.Length)
        $file.Flush($true)
    } finally { $file.Dispose() }
}
