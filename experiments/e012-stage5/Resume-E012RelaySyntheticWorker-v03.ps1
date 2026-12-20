#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
Synthetic recovery using the dedicated worker's Windows PowerShell CurrentUser scope.
Preserves both task XMLs, existing credentials and the machine-wide policy.
The established recovery receipt path remains v02 and records this implementation.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = 'C:\ProgramData\Kammi-E012-Stage5-Relay-Synthetic-v02'
$tools = 'C:\ProgramData\Kammi-E012-Stage5-Relay-Tools-v02'
$runtime = Join-Path $root 'runtime'
$workBoundary = 'D:\Kammi-E012-Stage5-Relay-Synthetic-Work-v02'
$work = Join-Path $workBoundary 'worker'
$result = Join-Path $root 'worker-result'
$sealed = Join-Path $root 'sealed'
$initialPredecessor = '4a5c34417b3f0f84535d9e5fc326cf832c93325e66f44f6a018a9ed4495c96e9'
$v01Predecessor = 'd57ae960182a380fd417b7d4fa61ae6996143a15631cd0c9b8249d174e19725b'
$initialPath = Join-Path $root 'review\host-receipt.json'
$v01Path = Join-Path $root 'review\host-recovery-receipt-v01.json'
$out = Join-Path $root 'review\host-recovery-receipt-v02.json'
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

if ((Hash $initialPath) -cne $initialPredecessor -or
    (Hash $v01Path) -cne $v01Predecessor -or
    (Hash $package) -cne $packageSha -or
    (Test-Path -LiteralPath $out)) {
    throw 'SYNTHETIC_RECOVERY_V02_PROVENANCE_MISMATCH'
}
$prior = Get-Content -LiteralPath $v01Path -Raw | ConvertFrom-Json
if ($prior.stage -cne 'WORKER' -or $prior.worker_task_result -ne 1 -or
    @(Get-ChildItem -LiteralPath $work -Force).Count -ne 0 -or
    (Test-Path -LiteralPath (Join-Path $result 'matrix-output')) -or
    (Test-Path -LiteralPath (Join-Path $result 'worker-identity.json'))) {
    throw 'SYNTHETIC_RECOVERY_V02_NOT_A_CLEAN_POLICY_REFUSAL'
}

$summary = [ordered]@{
    schema = 'kammi.e012.stage5-relay-host-recovery-receipt.v1'
    scope = 'synthetic'
    status = 'INCOMPLETE'
    initial_predecessor_sha256 = $initialPredecessor
    predecessor_sha256 = $v01Predecessor
    package_manifest_sha256 = $packageSha
    worker_sid = $prior.worker_sid
    unstarted_production_task = $prior.unstarted_production_task
    worker_task = $prior.worker_task
    task_xml_changed = $false
    password_rotated = $false
    production_task_started = $false
}
$workLease = $null
$stage = 'CHECK_PROTECTED_BINDINGS'

try {
    $files = Get-Content -LiteralPath $package -Raw | ConvertFrom-Json
    foreach ($member in $files.PSObject.Properties) {
        if ((Hash (Join-Path $runtime $member.Name)) -cne $member.Value) { throw 'RECOVERY_V02_PACKAGE_MEMBER_MISMATCH' }
    }
    Add-Type -Language CSharp -TypeDefinition ([IO.File]::ReadAllText((Join-Path $runtime 'Stage5HoldWorkRoot-v02.cs')))
    $workLease = [Stage5HoldWorkRoot]::Open($workBoundary)
    $drive = [IO.DriveInfo]::new('D')
    if ($drive.AvailableFreeSpace -lt 32GB) { throw 'PRIVATE_TARGET_DRIVE_CAPACITY_UNAVAILABLE' }
    $summary.private_target = [ordered]@{
        root = $workBoundary; working_directory = $work; drive = 'D:'; no_delete_share_held = $true
        initial_free_bytes = $drive.AvailableFreeSpace; minimum_initial_free_bytes = 32GB
        abort_if_free_below_bytes = 16GB; hard_disk_quota = $false
    }

    $service = New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $folder = $service.GetFolder('\')
    $task = $folder.GetTask($taskName)
    $future = $folder.GetTask($productionTask)
    if ((TaskHash $task) -cne $prior.worker_task.xml_sha256 -or
        (TaskHash $future) -cne $prior.unstarted_production_task.xml_sha256 -or
        $future.LastRunTime -ge [DateTime]::Now.AddHours(-24) -or $task.State -in @(2,4) -or
        $task.GetSecurityDescriptor(4) -cne $prior.worker_task.sddl) {
        throw 'RECOVERY_V02_TASK_IDENTITY_MISMATCH'
    }

    $startIn = Join-Path $root 'work'
    $startItem = Get-Item -LiteralPath $startIn -Force
    $startAcl = Get-Acl -LiteralPath $startIn
    if ($task.Definition.Actions.Item(1).WorkingDirectory -cne $startIn -or
        !$startItem.PSIsContainer -or ($startItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        !$startAcl.AreAccessRulesProtected) {
        throw 'RECOVERY_V02_START_IN_DIRECTORY_MISMATCH'
    }
    $summary.scheduler_start_in = [ordered]@{
        path = $startIn; sddl = $startAcl.Sddl; actual_compile_work = $work; placeholder_only = $true
    }

    $stage = 'WORKER_CURRENTUSER_POLICY'
    $policyBefore = [ordered]@{
        machine_policy = [string](Get-ExecutionPolicy -Scope MachinePolicy)
        user_policy = [string](Get-ExecutionPolicy -Scope UserPolicy)
        local_machine = [string](Get-ExecutionPolicy -Scope LocalMachine)
    }
    if ($policyBefore.machine_policy -cne 'Undefined' -or $policyBefore.user_policy -cne 'Undefined') {
        throw 'EXECUTION_POLICY_OVERRIDDEN_BY_GPO'
    }
    if ($prior.worker_sid -cne 'S-1-5-21-1437352242-3184704396-2143392977-1011') {
        throw 'RECOVERY_WORKER_POLICY_SID_MISMATCH'
    }
    $worker = Get-LocalUser -Name 'E012RelayWkrV02'
    $profile = Get-CimInstance Win32_UserProfile -Filter "SID = '$($prior.worker_sid)'"
    if ($worker.SID.Value -cne $prior.worker_sid -or !$worker.Enabled -or !$profile.Loaded -or
        $profile.Special -or $profile.LocalPath -cne 'C:\Users\E012RelayWkrV02') {
        throw 'RECOVERY_WORKER_PROFILE_UNVERIFIED'
    }
    $workerKey = "Registry::HKEY_USERS\$($prior.worker_sid)\Software\Microsoft\PowerShell\1\ShellIds\Microsoft.PowerShell"
    $old = if (Test-Path -LiteralPath $workerKey) {
        Get-ItemPropertyValue -LiteralPath $workerKey -Name ExecutionPolicy -ErrorAction SilentlyContinue
    }
    if ($old -and $old -cnotin @('Undefined','Restricted','RemoteSigned')) {
        throw 'UNEXPECTED_WORKER_CURRENTUSER_POLICY'
    }
    if ($old -cne 'RemoteSigned') {
        $null = New-Item -Path $workerKey -Force
        $null = New-ItemProperty -LiteralPath $workerKey -Name ExecutionPolicy -PropertyType String -Value RemoteSigned -Force
    }
    $verifiedPolicy = Get-ItemPropertyValue -LiteralPath $workerKey -Name ExecutionPolicy
    if ($verifiedPolicy -cne 'RemoteSigned' -or [string](Get-ExecutionPolicy -Scope LocalMachine) -cne $policyBefore.local_machine) {
        throw 'RECOVERY_WORKER_POLICY_VERIFICATION_FAILURE'
    }
    $summary.execution_policy = [ordered]@{
        setting_scope = 'Windows PowerShell 5.1 CurrentUser'
        worker_sid = $prior.worker_sid; worker_policy_before = if ($old) {$old} else {'Undefined'}
        worker_policy_after = $verifiedPolicy; machine_policy_changed = $false
        local_machine_before = $policyBefore.local_machine
        local_machine_after = [string](Get-ExecutionPolicy -Scope LocalMachine)
    }
    $summary.implementation_sha256 = Hash $PSCommandPath

    $stage = 'WORKER'
    $previous = $task.LastRunTime
    $null = $task.Run($null)
    $deadline = [DateTime]::UtcNow.AddSeconds(510)
    do {
        Start-Sleep -Seconds 1
        $task = $folder.GetTask($taskName)
        if ([DateTime]::UtcNow -ge $deadline -or $drive.AvailableFreeSpace -lt 16GB) {
            if ($task.State -in @(2,4)) { $task.Stop(0) }
            throw 'RECOVERY_V02_WORKER_BUDGET_STOP'
        }
    } until ($task.LastRunTime -ne $previous -and $task.State -notin @(2,4))
    $summary.worker_task_result = $task.LastTaskResult
    if ($task.LastTaskResult -ne 0) { throw 'RECOVERY_V02_WORKER_TASK_FAILED' }

    $stage = 'SEAL'
    $transfer = & (Join-Path $runtime 'Copy-E012RelayResultWindows-v01.ps1') -WorkerResultRoot $result -PrivateSealRoot $sealed
    $summary.pinned_copies = ($transfer | Out-String) | ConvertFrom-Json
    $identityPath = Join-Path $sealed 'worker-identity.json'
    $null = [KammiPinnedFileRelay]::CopyVerifiedRegularFile($result, (Join-Path $result 'worker-identity.json'), $identityPath, 65536)
    $identity = Get-Content -LiteralPath $identityPath -Raw | ConvertFrom-Json
    if ($identity.worker_sid -cne $prior.worker_sid -or $identity.administrative -or
        !$identity.private_canary_read_denied -or !$identity.inputs_read_only -or
        !$identity.existing_receipt_write_denied -or !$identity.outbound_blocked_by_policy -or
        $identity.worker_private_work_root -cne $work -or $identity.exit_code -ne 0 -or
        $identity.binding_sha256 -cne (Hash (Join-Path $root 'input\relay-binding.json'))) {
        throw 'RECOVERY_V02_WORKER_IDENTITY_RECEIPT_MISMATCH'
    }
    $summary.worker_identity_sha256 = Hash $identityPath
    $summary.worker_checks = [ordered]@{
        private_canary_read_denied = $true; inputs_read_only = $true
        existing_receipt_write_denied = $true; outbound_blocked_by_policy = $true
    }

    $python = Join-Path $tools 'python\python.exe'
    $control = Join-Path $runtime 'stage5_relay_control.py'
    & $python -I -B $control 'seal' $root $tools --work-root $work --timeout-seconds 480
    if ($LASTEXITCODE -ne 0) { throw 'RECOVERY_V02_RECEIPT_VERIFICATION_FAILED' }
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
    $file = [IO.File]::Open($out, 'CreateNew', 'Write', 'None')
    try {
        $data = [Text.UTF8Encoding]::new($false).GetBytes(($summary | ConvertTo-Json -Depth 9) + "`n")
        $file.Write($data, 0, $data.Length)
        $file.Flush($true)
    } finally { $file.Dispose() }
}
