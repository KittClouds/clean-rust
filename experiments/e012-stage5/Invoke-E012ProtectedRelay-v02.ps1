#Requires -Version 5.1
#Requires -RunAsAdministrator
param(
    [Parameter(Mandatory)][ValidateSet('Synthetic','PrepareProduction','Production')][string]$Mode,
    [Parameter(Mandatory)][ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$PackageManifestSha256,
    [ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$ApprovalSha256,
    [ValidateRange(120,1800)][int]$ProductionTimeoutSeconds = 1200
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$runType = if ($Mode -eq 'Synthetic') { 'Synthetic' } else { 'Production' }
$root = "C:\ProgramData\Kammi-E012-Stage5-Relay-$runType-v01"
$tools = 'C:\ProgramData\Kammi-E012-Stage5-Rehearsal-v12\runtime\tools'
$v12 = 'C:\ProgramData\Kammi-E012-Stage5-Rehearsal-v12\review\rehearsal-receipt-rehearsal-v12.json'
$publicInput = 'D:\kammi-preservation\20261121-e012-stage5-family0-public-binding-v01.json'
$package = Join-Path $PSScriptRoot 'RELAY-PACKAGE-v01.json'
$administrators = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$creatorOwner = [Security.Principal.SecurityIdentifier]::new('S-1-3-0')
$hostSid = [Security.Principal.WindowsIdentity]::GetCurrent().User
$taskName = "E012-Stage5-Relay-$runType-Worker-v01"

function Hash([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }

function Assert-Plain([string]$Path) {
    $entry = Get-Item -Force -LiteralPath $Path
    while ($null -ne $entry) {
        if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'RELAY_PATH_REPARSE_POINT' }
        $entry = if ($entry -is [IO.DirectoryInfo]) { $entry.Parent } else { $entry.Directory }
    }
}

function Assert-PrivateAcl([string]$Path) {
    Assert-Plain $Path
    $acl = Get-Acl -LiteralPath $Path
    if (!$acl.AreAccessRulesProtected -or $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin
        @($administrators.Value,$system.Value)) { throw 'RELAY_PATH_NOT_RELAY_OWNED' }
    foreach ($rule in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
        if ($rule.AccessControlType -eq 'Allow' -and $rule.IdentityReference.Value -notin
            @($administrators.Value,$system.Value)) { throw 'RELAY_PATH_ACL_NOT_EXCLUSIVE' }
    }
}

function New-PrivateDirectory([string]$Path,[Security.AccessControl.FileSystemAccessRule[]]$ExtraRules=@()) {
    if (Test-Path -LiteralPath $Path) { throw 'RELAY_DIRECTORY_ALREADY_EXISTS' }
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($administrators)
    $acl.SetAccessRuleProtection($true,$false)
    foreach ($sid in @($administrators,$system)) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
    }
    foreach ($rule in $ExtraRules) { $acl.AddAccessRule($rule) }
    $null = [IO.Directory]::CreateDirectory($Path,$acl)
}

function Grant-WorkerTreeRead([string]$Path) {
    $paths = @(Get-Item -Force -LiteralPath $Path) + @(Get-ChildItem -Force -LiteralPath $Path -Recurse)
    foreach ($entry in $paths) {
        if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'RELAY_RELEASE_TREE_REPARSE_POINT' }
        $acl = Get-Acl -LiteralPath $entry.FullName
        $acl.SetOwner($administrators)
        $acl.SetAccessRuleProtection($true,$false)
        $inheritance = if ($entry.PSIsContainer) { 'ContainerInherit,ObjectInherit' } else { 'None' }
        foreach ($sid in @($administrators,$system)) {
            $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl',$inheritance,'None','Allow'))
        }
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($workerSid,'ReadAndExecute',$inheritance,'None','Allow'))
        Set-Acl -LiteralPath $entry.FullName -AclObject $acl
    }
}

function Write-NewJson([string]$Path,$Value) {
    $file = [IO.File]::Open($Path,'CreateNew','Write','None')
    try {
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes(($Value | ConvertTo-Json -Depth 9) + "`n")
        $file.Write($bytes,0,$bytes.Length)
        $file.Flush($true)
    } finally { $file.Dispose() }
}

Assert-Plain 'C:\ProgramData'
Assert-Plain $PSScriptRoot
Assert-Plain $tools
if ((Hash $v12) -cne '6a25a766fb4b904bac8a030690b987ced30bfdf7bd88b3f36039162a7868c564') {
    throw 'EXISTING_V12_QUALIFICATION_DIGEST_MISMATCH'
}
$prior = Get-Content -LiteralPath $v12 -Raw | ConvertFrom-Json
$worker = Get-LocalUser -Name 'E012RehV12Wkr'
if ($worker.SID.Value -cne $prior.disposable_worker.sid -or !$worker.Enabled) { throw 'V12_WORKER_IDENTITY_MISMATCH' }
$workerSid = $worker.SID
$qualifiedRule = Get-NetFirewallRule -Name $prior.firewall.rule_name -PolicyStore ActiveStore
$qualifiedFilter = $qualifiedRule | Get-NetFirewallSecurityFilter
if ($qualifiedRule.Enabled -ne 'True' -or $qualifiedRule.Direction -ne 'Outbound' -or
    $qualifiedRule.Action -ne 'Block' -or $qualifiedFilter.LocalUser -cne $prior.firewall.local_user_sddl) {
    throw 'V12_FIREWALL_POLICY_CHANGED'
}

$approval = $null
$custody = Join-Path $root 'custody'
if ($Mode -ne 'Production') {
    New-PrivateDirectory $root
    New-PrivateDirectory $custody
} else {
    Assert-PrivateAcl $root
    Assert-PrivateAcl $custody
    $handoff = Join-Path $custody 'production-handoff.json'
    Assert-PrivateAcl $handoff
    Assert-PrivateAcl (Join-Path $custody 'actor.secret')
    if (!$ApprovalSha256 -or (Hash $handoff) -cne $ApprovalSha256.ToLowerInvariant()) { throw 'APPROVED_PRODUCTION_HANDOFF_DIGEST_MISMATCH' }
    $approval = Get-Content -LiteralPath $handoff -Raw | ConvertFrom-Json
    if ($approval.schema -cne 'kammi.e012.stage5-approved-production-handoff.v1' -or
        $approval.worker_sid -cne $workerSid.Value -or $approval.scope.run_id -cne 'rdc.e012.pc.family0.stage5.v1' -or
        $approval.worker_task_xml_sha256 -cnotmatch '^[0-9a-f]{64}$' -or
        $approval.timeout_seconds -lt 120 -or $approval.timeout_seconds -gt 1800) {
        throw 'APPROVED_PRODUCTION_HANDOFF_SCOPE_MISMATCH'
    }
}
$timeout = if ($Mode -eq 'Synthetic') { 480 } elseif ($Mode -eq 'PrepareProduction') { $ProductionTimeoutSeconds } else { [int]$approval.timeout_seconds }
$review = Join-Path $root 'review'
if ($Mode -ne 'Production') {
    New-PrivateDirectory $review @([Security.AccessControl.FileSystemAccessRule]::new($hostSid,'ReadAndExecute','ContainerInherit,ObjectInherit','None','Allow'))
}
$summaryName = if ($Mode -eq 'PrepareProduction') { 'prepared-host-receipt.json' } else { 'host-receipt.json' }
$stage = 'PACKAGE'
$summary = [ordered]@{schema='kammi.e012.stage5-relay-host-receipt.v1';scope=$Mode.ToLowerInvariant()
    status='INCOMPLETE';worker_sid=$workerSid.Value;existing_tasks_or_accounts_modified=$false}

try {
    $runtime = Join-Path $root 'runtime'
    if ($Mode -ne 'Production') { New-PrivateDirectory $runtime }
    else { Assert-PrivateAcl $runtime }
    if ((Hash $package) -cne $PackageManifestSha256.ToLowerInvariant()) { throw 'RELAY_PACKAGE_MANIFEST_DIGEST_MISMATCH' }
    $files = Get-Content -LiteralPath $package -Raw | ConvertFrom-Json
    $names = @('Stage5WindowsRelay-v12.cs','stage5_relay.py','stage5_relay_public.py','stage5_relay_receipts.py',
        'verify_relay_source.py','stage5_relay_control.py','label_matrix.py','run_confined_job.py',
        'Invoke-E012RelayWorker-v01.ps1','Copy-E012RelayResultWindows-v01.ps1','qualify_stage5_relay.py',
        'test_stage5_relay.py','generate_synthetic_rehearsal.py')
    if (@($files.PSObject.Properties).Count -ne $names.Count) { throw 'RELAY_PACKAGE_INVENTORY_MISMATCH' }
    foreach ($name in $names) {
        $src = Join-Path $PSScriptRoot $name
        Assert-Plain $src
        $dst = Join-Path $runtime $name
        if ($Mode -ne 'Production') { [IO.File]::Copy($src,$dst,$false) }
        if ((Hash $dst) -cne $files.$name) { throw 'RELAY_PACKAGE_MEMBER_DIGEST_MISMATCH' }
    }

    $ancestorRule = [Security.AccessControl.FileSystemAccessRule]::new($workerSid,
        [Security.AccessControl.FileSystemRights]'ReadAttributes,Traverse,Synchronize','None','None','Allow')
    $work = Join-Path $root 'work'
    $result = Join-Path $root 'worker-result'
    $sealed = Join-Path $root 'sealed'
    if ($Mode -ne 'Production') {
    New-PrivateDirectory $work @([Security.AccessControl.FileSystemAccessRule]::new($workerSid,'Modify','ContainerInherit,ObjectInherit','None','Allow'))
    New-PrivateDirectory $result @(
        [Security.AccessControl.FileSystemAccessRule]::new($workerSid,
            [Security.AccessControl.FileSystemRights]'ListDirectory,CreateFiles,CreateDirectories,ReadAttributes,ReadExtendedAttributes,ReadPermissions,Traverse,Synchronize','ContainerInherit','None','Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($creatorOwner,
            [Security.AccessControl.FileSystemRights]'ReadData,WriteData,AppendData,ReadAttributes,WriteAttributes,ReadExtendedAttributes,WriteExtendedAttributes,ReadPermissions,Synchronize','ObjectInherit','InheritOnly','Allow')
    )
    New-PrivateDirectory $sealed
    Write-NewJson (Join-Path $custody 'private-canary.txt') @{canary='outside-worker'}
    $canary = Join-Path $result 'preexisting-canary.txt'
    Write-NewJson $canary @{canary='host-owned'}
    $canaryAcl = [Security.AccessControl.FileSecurity]::new()
    $canaryAcl.SetOwner($administrators)
    $canaryAcl.SetAccessRuleProtection($true,$false)
    foreach ($sid in @($administrators,$system)) {
        $canaryAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl','Allow'))
    }
    $canaryAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($workerSid,'Read','Allow'))
    Set-Acl -LiteralPath $canary -AclObject $canaryAcl
    } else {
        foreach ($path in $work,$result,$sealed) { Assert-Plain $path }
        Assert-PrivateAcl $sealed
    }

    $stage = 'VERIFY_TASK'
    $powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $entry = Join-Path $runtime 'Invoke-E012RelayWorker-v01.ps1'
    $argsLine = "-NoProfile -NonInteractive -File `"$entry`" -RunRoot `"$root`" -ToolsRoot `"$tools`" -WorkerSid $($workerSid.Value) -TimeoutSeconds $timeout"
    $service = New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $folder = $service.GetFolder('\')
    $taskDacl = "D:PAI(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;$($workerSid.Value))"
    if ($Mode -ne 'Production') {
        if (Get-ScheduledTask -TaskPath '\' -TaskName $taskName -ErrorAction SilentlyContinue) { throw 'RELAY_TASK_ALREADY_EXISTS' }
        $definition = $service.NewTask(0)
        $definition.Principal.UserId = "$env:COMPUTERNAME\$($worker.Name)"
        $definition.Principal.LogonType = 2
        $definition.Principal.RunLevel = 0
        $definition.Settings.Enabled = $true
        $definition.Settings.AllowDemandStart = $true
        $definition.Settings.ExecutionTimeLimit = [Xml.XmlConvert]::ToString([TimeSpan]::FromSeconds($timeout + 30))
        $definition.Settings.DisallowStartIfOnBatteries = $false
        $action = $definition.Actions.Create(0)
        $action.Path = $powershell
        $action.Arguments = $argsLine
        $action.WorkingDirectory = $work
        $task = $folder.RegisterTaskDefinition($taskName,$definition,18,$definition.Principal.UserId,$null,2,$taskDacl)
    } else {
        $task = $folder.GetTask($taskName)
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $taskXmlHash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($task.Xml))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
    if ($Mode -eq 'Production' -and $taskXmlHash -cne $approval.worker_task_xml_sha256) { throw 'PRODUCTION_TASK_XML_MISMATCH' }
    $def = $task.Definition
    $sid = if ($def.Principal.UserId -like 'S-1-*') { $def.Principal.UserId } else {
        ([Security.Principal.NTAccount]::new($def.Principal.UserId)).Translate([Security.Principal.SecurityIdentifier]).Value
    }
    if ($sid -cne $workerSid.Value -or $def.Principal.RunLevel -ne 0 -or $def.Principal.LogonType -ne 2 -or $def.Actions.Count -ne 1 -or
        $def.Triggers.Count -ne 0 -or $def.Actions.Item(1).Path -cne $powershell -or
        $def.Actions.Item(1).Arguments -cne $argsLine -or $task.State -in @(2,4) -or
        $task.GetSecurityDescriptor(4) -cne $taskDacl) { throw 'RELAY_WORKER_TASK_MISMATCH' }
    $summary.worker_task = [ordered]@{name=$taskName;xml_sha256=$taskXmlHash;sddl=$taskDacl;
        root=$root;timeout_seconds=$timeout;timeout_task_seconds=$timeout+30}
    if ($Mode -eq 'PrepareProduction') {
        $summary.status = 'PRODUCTION_TASK_PREPARED_NO_INPUTS'
        $stage = 'COMPLETE'
        return
    }

    $stage = 'PREPARE'
    $python = Join-Path $tools 'python\python.exe'
    $control = Join-Path $runtime 'stage5_relay_control.py'
    if ($Mode -eq 'Synthetic') {
        & $python -I -B $control 'prepare-synthetic' $root $tools
    } else {
        & $python -I -B $control 'prepare-production' $root $tools --public-binding $publicInput --approval-sha $ApprovalSha256.ToLowerInvariant()
    }
    if ($LASTEXITCODE -ne 0) { throw 'RELAY_BUNDLE_PREPARATION_FAILED' }
    $inputs = Join-Path $root 'input'
    # The worker gains read access only after the entire four-panel bundle is verified.
    $rootAcl = Get-Acl -LiteralPath $root
    $rootAcl.AddAccessRule($ancestorRule)
    Set-Acl -LiteralPath $root -AclObject $rootAcl
    Grant-WorkerTreeRead $runtime
    Grant-WorkerTreeRead $inputs

    $stage = 'WORKER'
    $previous = $task.LastRunTime
    $null = $task.Run($null)
    $deadline = [DateTime]::UtcNow.AddSeconds($timeout + 30)
    do {
        Start-Sleep -Seconds 1
        $task = $folder.GetTask($taskName)
        if ([DateTime]::UtcNow -ge $deadline) {
            if ($task.State -in @(2,4)) { $task.Stop(0) }
            throw 'RELAY_WORKER_TASK_TIMEOUT'
        }
    } until ($task.LastRunTime -ne $previous -and $task.State -notin @(2,4))
    $summary.worker_task_result = $task.LastTaskResult
    if ($task.LastTaskResult -ne 0) { throw 'RELAY_WORKER_TASK_FAILED' }

    $stage = 'SEAL'
    $transfer = & (Join-Path $runtime 'Copy-E012RelayResultWindows-v01.ps1') -WorkerResultRoot $result -PrivateSealRoot $sealed
    $summary.pinned_copies = ($transfer | Out-String) | ConvertFrom-Json
    $helper = Join-Path $runtime 'Stage5WindowsRelay-v12.cs'
    if ((Hash $helper) -cne 'c5adfb2e83cdaece30884379a900b63ae5046c279d1a3b9f754120c94a212526') { throw 'WINDOWS_RELAY_HELPER_DIGEST_MISMATCH' }
    $identityPath = Join-Path $sealed 'worker-identity.json'
    $null = [KammiPinnedFileRelay]::CopyVerifiedRegularFile($result,(Join-Path $result 'worker-identity.json'),$identityPath,65536)
    $workerIdentity = Get-Content -LiteralPath $identityPath -Raw | ConvertFrom-Json
    if ($workerIdentity.worker_sid -cne $workerSid.Value -or $workerIdentity.administrative -or
        !$workerIdentity.private_canary_read_denied -or !$workerIdentity.inputs_read_only -or
        !$workerIdentity.existing_receipt_write_denied -or $workerIdentity.exit_code -ne 0 -or
        $workerIdentity.binding_sha256 -cne (Hash (Join-Path $inputs 'relay-binding.json'))) {
        throw 'RELAY_WORKER_IDENTITY_RECEIPT_MISMATCH'
    }
    $summary.worker_checks = [ordered]@{private_canary_read_denied=$true;inputs_read_only=$true;existing_receipt_write_denied=$true}
    $summary.worker_identity_sha256 = Hash $identityPath
    & $python -I -B $control 'seal' $root $tools --timeout-seconds $timeout
    if ($LASTEXITCODE -ne 0) { throw 'RELAY_RECEIPT_VERIFICATION_FAILED' }
    $receipt = Join-Path $sealed 'relay-receipt.json'
    $summary.private_receipt_sha256 = Hash $receipt
    $summary.status = if ($Mode -eq 'Synthetic') {'SYNTHETIC_SEPARATE_WORKER_VERIFIED'} else {'PROTECTED_RECEIPT_READY_FOR_INDEPENDENT_ADJUDICATION'}
    $stage = 'COMPLETE'
} catch {
    $summary.failure_type = $_.Exception.GetType().Name
    $summary.failure_line = $_.InvocationInfo.ScriptLineNumber
    if ($_.Exception.Message -cmatch '^[A-Z][A-Z0-9_]{3,100}$') { $summary.failure_code = $_.Exception.Message }
    throw
} finally {
    $summary.stage = $stage
    $summary.utc = [DateTime]::UtcNow.ToString('o')
    Write-NewJson (Join-Path $review $summaryName) $summary
}
