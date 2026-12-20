#Requires -Version 5.1
#Requires -RunAsAdministrator
param(
    [Parameter(Mandatory)][ValidateSet('Production')][string]$Mode,
    [Parameter(Mandatory)][ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$PackageManifestSha256,
    [ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$QualifiedRecoverySha256,
    [ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$ApprovalSha256,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{64}$')][string]$RetryAdmissionSha256,
    [ValidateRange(120,1800)][int]$ProductionTimeoutSeconds = 1200
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$runType = if ($Mode -eq 'Synthetic') { 'Synthetic' } else { 'Production' }
$syntheticRoot = 'C:\ProgramData\Kammi-E012-Stage5-Relay-Synthetic-v02'
$productionRoot = 'C:\ProgramData\Kammi-E012-Stage5-Relay-Production-v01'
$root = if ($Mode -eq 'Synthetic') { $syntheticRoot } else { $productionRoot }
$workBoundary = "D:\Kammi-E012-Stage5-Relay-$runType-Work-v02"
$work = Join-Path $workBoundary 'worker'
$tools = 'C:\ProgramData\Kammi-E012-Stage5-Relay-Tools-v02'
$toolsArchive = 'D:\codex-runs\e012-stage5-offline-tools-v01\tools.tar'
$toolsArchiveSha = 'f79ceb804f5e950aa93e95aeca29e6e154b29a1b3cad8a5d716bf01c493fa7c2'
$v12 = 'C:\ProgramData\Kammi-E012-Stage5-Rehearsal-v12\review\rehearsal-receipt-rehearsal-v12.json'
$publicInput = 'D:\kammi-preservation\20261121-e012-stage5-family0-public-binding-v01.json'
$package = Join-Path $PSScriptRoot 'RELAY-PACKAGE-v03.json'
$administrators = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$creatorOwner = [Security.Principal.SecurityIdentifier]::new('S-1-3-0')
$hostSid = [Security.Principal.WindowsIdentity]::GetCurrent().User
$productionTask = 'E012-Stage5-Relay-Production-Worker-v01'
$taskName = if ($Mode -eq 'Synthetic') { 'E012-Stage5-Relay-Synthetic-Worker-v02' } else { $productionTask }
$workerName = 'E012RelayWkrV02'
$firewallName = 'Kammi-E012-Stage5-Relay-WorkerV02-Outbound-Block'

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

function Get-TaskXmlHash($Task) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Task.Xml))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Get-WorkerArgs([string]$RootPath,[int]$Seconds) {
    $entryPoint = Join-Path $RootPath 'runtime\Invoke-E012RelayWorker-v02.ps1'
    $target = if ($RootPath -ceq $productionRoot) { 'D:\Kammi-E012-Stage5-Relay-Production-Work-v02\worker' } else { $work }
    "-NoProfile -NonInteractive -File `"$entryPoint`" -RunRoot `"$RootPath`" -ToolsRoot `"$tools`" -WorkRoot `"$target`" -WorkerSid $($workerSid.Value) -TimeoutSeconds $Seconds"
}

function New-WorkerTask([string]$Name,[string]$RootPath,[int]$Seconds,[string]$Password) {
    $definition = $service.NewTask(0)
    $definition.Principal.UserId = "$env:COMPUTERNAME\$($worker.Name)"
    $definition.Principal.LogonType = 1
    $definition.Principal.RunLevel = 0
    $definition.Settings.Enabled = $true
    $definition.Settings.AllowDemandStart = $true
    $definition.Settings.MultipleInstances = 2
    $definition.Settings.ExecutionTimeLimit = [Xml.XmlConvert]::ToString([TimeSpan]::FromSeconds($Seconds + 30))
    $definition.Settings.DisallowStartIfOnBatteries = $false
    $definition.Settings.StopIfGoingOnBatteries = $false
    $action = $definition.Actions.Create(0)
    $action.Path = $powershell
    $action.Arguments = Get-WorkerArgs $RootPath $Seconds
    $action.WorkingDirectory = Join-Path $RootPath 'work'
    $folder.RegisterTaskDefinition($Name,$definition,18,$definition.Principal.UserId,$Password,1,
        "D:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;$($workerSid.Value))")
}

Assert-Plain 'C:\ProgramData'
Assert-Plain $PSScriptRoot
if ((Hash $v12) -cne '6a25a766fb4b904bac8a030690b987ced30bfdf7bd88b3f36039162a7868c564') {
    throw 'EXISTING_V12_QUALIFICATION_DIGEST_MISMATCH'
}
$powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$service = New-Object -ComObject 'Schedule.Service'
$service.Connect()
$folder = $service.GetFolder('\')
$workerSid = $null
if ($Mode -eq 'Synthetic') {
    foreach ($check in $tools,$productionRoot) {
        if (Test-Path -LiteralPath $check) { throw 'NEW_RELAY_BOUNDARY_EXISTS' }
    }
    if ((Get-LocalUser -Name $workerName -ErrorAction SilentlyContinue) -or
        (Get-NetFirewallRule -Name $firewallName -ErrorAction SilentlyContinue) -or
        (Get-ScheduledTask -TaskPath '\' -TaskName $taskName -ErrorAction SilentlyContinue) -or
        (Get-ScheduledTask -TaskPath '\' -TaskName $productionTask -ErrorAction SilentlyContinue)) {
        throw 'NEW_DISPOSABLE_RELAY_PRINCIPAL_OR_TASK_EXISTS'
    }
} else {
    $qualified = Join-Path $syntheticRoot 'review\host-recovery-receipt-v02.json'
    Assert-Plain $qualified
    if (!$QualifiedRecoverySha256 -or (Hash $qualified) -cne $QualifiedRecoverySha256.ToLowerInvariant()) {
        throw 'QUALIFIED_WORKER_RECOVERY_IDENTITY_MISMATCH'
    }
    $qualification = Get-Content -LiteralPath $qualified -Raw | ConvertFrom-Json
    $worker = Get-LocalUser -Name $workerName
    $workerSid = $worker.SID
    if ($qualification.status -cne 'SYNTHETIC_SEPARATE_WORKER_VERIFIED' -or
        $qualification.worker_sid -cne $worker.SID.Value -or !$worker.Enabled -or
        $qualification.checked_synthetic_executions -ne 80 -or $qualification.production_task_started -or
        $qualification.execution_policy.setting_scope -cne 'Windows PowerShell 5.1 CurrentUser' -or
        $qualification.execution_policy.worker_policy_after -cne 'RemoteSigned' -or
        $qualification.execution_policy.machine_policy_changed) {
        throw 'QUALIFIED_REPLACEMENT_WORKER_NOT_VERIFIED'
    }
    $workerPolicy = "Registry::HKEY_USERS\$($workerSid.Value)\Software\Microsoft\PowerShell\1\ShellIds\Microsoft.PowerShell"
    if ((Get-ItemPropertyValue -LiteralPath $workerPolicy -Name ExecutionPolicy) -cne 'RemoteSigned' -or
        [string](Get-ExecutionPolicy -Scope MachinePolicy) -cne 'Undefined' -or
        [string](Get-ExecutionPolicy -Scope UserPolicy) -cne 'Undefined') {
        throw 'QUALIFIED_WORKER_EXECUTION_POLICY_DRIFT'
    }
    Assert-Plain $tools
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
$summaryName = 'host-retry-receipt-v01.json'
$stage = 'PACKAGE'
$workLease = $null
$summary = [ordered]@{schema='kammi.e012.stage5-relay-host-receipt.v1';scope=$Mode.ToLowerInvariant()
    status='INCOMPLETE';worker_sid=$null;existing_tasks_or_accounts_modified=$false}

try {
    $runtime = Join-Path $root 'runtime'
    if ($Mode -ne 'Production') { New-PrivateDirectory $runtime }
    else { Assert-PrivateAcl $runtime }
    if ((Hash $package) -cne $PackageManifestSha256.ToLowerInvariant()) { throw 'RELAY_PACKAGE_MANIFEST_DIGEST_MISMATCH' }
    $files = Get-Content -LiteralPath $package -Raw | ConvertFrom-Json
    $names = @('Stage5WindowsRelay-v12.cs','stage5_relay.py','stage5_relay_public_v02.py','stage5_relay_receipts.py',
        'verify_relay_source_v02.py','stage5_relay_control_v03.py','label_matrix.py','run_confined_job.py',
        'Invoke-E012RelayWorker-v02.ps1','Copy-E012RelayResultWindows-v01.ps1','qualify_stage5_relay.py',
        'test_stage5_relay.py','generate_synthetic_rehearsal.py','Stage5HoldWorkRoot-v02.cs')
    if (@($files.PSObject.Properties).Count -ne $names.Count) { throw 'RELAY_PACKAGE_INVENTORY_MISMATCH' }
    foreach ($name in $names) {
        $src = Join-Path $PSScriptRoot $name
        Assert-Plain $src
        $dst = Join-Path $runtime $name
        if ($Mode -ne 'Production') { [IO.File]::Copy($src,$dst,$false) }
        if ((Hash $dst) -cne $files.$name) { throw 'RELAY_PACKAGE_MEMBER_DIGEST_MISMATCH' }
    }

    if ($Mode -eq 'Synthetic') {
        $stage = 'DISPOSABLE_WORKER'
        $helper = Join-Path $runtime 'Stage5WindowsRelay-v12.cs'
        if ((Hash $helper) -cne 'c5adfb2e83cdaece30884379a900b63ae5046c279d1a3b9f754120c94a212526') { throw 'WINDOWS_RELAY_HELPER_DIGEST_MISMATCH' }
        Add-Type -Language CSharp -TypeDefinition ([IO.File]::ReadAllText($helper))
        $random = [byte[]]::new(32)
        $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
        try { $rng.GetBytes($random) } finally { $rng.Dispose() }
        $password = 'aA1!' + [Convert]::ToBase64String($random)
        [Array]::Clear($random,0,$random.Length)
        $secure = ConvertTo-SecureString $password -AsPlainText -Force
        try {
            $worker = New-LocalUser -Name $workerName -Password $secure -Description 'Disposable E012 Stage 5 relay worker'
            $workerSid = $worker.SID
            $summary.worker_sid = $workerSid.Value
            $sidBytes = [byte[]]::new($workerSid.BinaryLength)
            $workerSid.GetBinaryForm($sidBytes,0)
            [E012V12BatchLogon]::Grant($sidBytes)
            $task = New-WorkerTask $taskName $syntheticRoot $timeout $password
            $future = New-WorkerTask $productionTask $productionRoot $ProductionTimeoutSeconds $password
            $summary.unstarted_production_task = [ordered]@{
                name=$productionTask;root=$productionRoot;xml_sha256=(Get-TaskXmlHash $future)
                sddl=$future.GetSecurityDescriptor(4);timeout_seconds=$ProductionTimeoutSeconds
                trigger_count=$future.Definition.Triggers.Count;started=$false
            }
        } finally {
            $secure.Dispose()
            $password = $null
        }
        $stage = 'FIREWALL_AND_TOOLS'
        $network = [Net.Sockets.TcpClient]::new()
        try {
            if (!$network.ConnectAsync('1.1.1.1',443).Wait(3000) -or !$network.Connected) {
                throw 'HOST_NETWORK_POSITIVE_CONTROL_FAILED'
            }
        } finally { $network.Dispose() }
        $summary.host_network_positive_control = $true
        $ruleSddl = "O:LSD:(A;;CC;;;$($workerSid.Value))"
        $null = New-NetFirewallRule -Name $firewallName -DisplayName $firewallName -Direction Outbound -Action Block -Profile Any -Enabled True -LocalUser $ruleSddl
        New-PrivateDirectory $tools
        $privateArchive = Join-Path $custody 'offline-tools.tar'
        $copy = [KammiPinnedFileRelay]::CopyVerifiedRegularFile((Split-Path $toolsArchive),$toolsArchive,$privateArchive,4294967296)
        if ($copy.Sha256.ToLowerInvariant() -cne $toolsArchiveSha) { throw 'OFFLINE_TOOL_ARCHIVE_DIGEST_MISMATCH' }
        & (Join-Path $env:SystemRoot 'System32\tar.exe') -xf $privateArchive -C $tools
        if ($LASTEXITCODE -ne 0) { throw 'OFFLINE_TOOL_ARCHIVE_EXTRACTION_FAILED' }
        Grant-WorkerTreeRead $tools
        $summary.offline_tools_archive_sha256 = $toolsArchiveSha
    }
    $summary.worker_sid = $workerSid.Value
    $qualifiedRule = Get-NetFirewallRule -Name $firewallName -PolicyStore ActiveStore
    $qualifiedFilter = $qualifiedRule | Get-NetFirewallSecurityFilter
    if ($qualifiedRule.Enabled -ne 'True' -or $qualifiedRule.Direction -ne 'Outbound' -or
        $qualifiedRule.Action -ne 'Block' -or $qualifiedFilter.LocalUser -cne "O:LSD:(A;;CC;;;$($workerSid.Value))") {
        throw 'REPLACEMENT_WORKER_FIREWALL_POLICY_CHANGED'
    }
    $ports = $qualifiedRule | Get-NetFirewallPortFilter
    $addresses = $qualifiedRule | Get-NetFirewallAddressFilter
    $app = $qualifiedRule | Get-NetFirewallApplicationFilter
    $serviceFilter = $qualifiedRule | Get-NetFirewallServiceFilter
    $interfaceFilter = $qualifiedRule | Get-NetFirewallInterfaceFilter
    $interfaceType = $qualifiedRule | Get-NetFirewallInterfaceTypeFilter
    $profileStates = @(Get-NetFirewallProfile -PolicyStore ActiveStore)
    if ($qualifiedRule.Profile -ne 'Any' -or $profileStates.Count -ne 3 -or @($profileStates | Where-Object Enabled -ne 'True').Count -ne 0 -or
        $ports.Protocol -ne 'Any' -or ($ports.LocalPort -join ',') -ne 'Any' -or ($ports.RemotePort -join ',') -ne 'Any' -or
        ($addresses.LocalAddress -join ',') -ne 'Any' -or ($addresses.RemoteAddress -join ',') -ne 'Any' -or
        $app.Program -ne 'Any' -or $app.Package -notin @('Any','',$null) -or $serviceFilter.Service -ne 'Any' -or
        ($interfaceFilter.InterfaceAlias -join ',') -ne 'Any' -or ($interfaceType.InterfaceType -join ',') -ne 'Any') {
        throw 'REPLACEMENT_WORKER_FIREWALL_FILTERS_NOT_BLANKET'
    }
    $summary.effective_firewall = [ordered]@{rule=$firewallName;worker_sid=$workerSid.Value;
        profiles=[string]$qualifiedRule.Profile;enabled_profile_count=$profileStates.Count;direction=[string]$qualifiedRule.Direction;
        action=[string]$qualifiedRule.Action;protocol=[string]$ports.Protocol;local_ports=$ports.LocalPort;remote_ports=$ports.RemotePort;
        local_addresses=$addresses.LocalAddress;remote_addresses=$addresses.RemoteAddress;program=$app.Program;package=$app.Package;
        service=$serviceFilter.Service;interface_alias=$interfaceFilter.InterfaceAlias;interface_type=$interfaceType.InterfaceType}

    $ancestorRule = [Security.AccessControl.FileSystemAccessRule]::new($workerSid,
        [Security.AccessControl.FileSystemRights]'ReadAttributes,Traverse,Synchronize','None','None','Allow')
    $result = Join-Path $root 'worker-result'
    $sealed = Join-Path $root 'sealed'
    Add-Type -Language CSharp -TypeDefinition ([IO.File]::ReadAllText((Join-Path $runtime 'Stage5HoldWorkRoot-v02.cs')))
    $drive = [IO.DriveInfo]::new('D')
    if (!$drive.IsReady -or $drive.DriveFormat -ne 'NTFS' -or $drive.AvailableFreeSpace -lt 32GB) { throw 'PRIVATE_TARGET_DRIVE_CAPACITY_UNAVAILABLE' }
    $initialFree = $drive.AvailableFreeSpace
    if ($Mode -ne 'Production') { New-PrivateDirectory $workBoundary }
    $workLease = [Stage5HoldWorkRoot]::Open($workBoundary)
    if ($Mode -eq 'Production') {
        Assert-Plain $workBoundary
        $workAcl = Get-Acl -LiteralPath $workBoundary
        if (!$workAcl.AreAccessRulesProtected -or $workAcl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin
            @($administrators.Value,$system.Value)) { throw 'PRIVATE_TARGET_ROOT_ACL_MISMATCH' }
        foreach ($entry in $workAcl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
            if ($entry.AccessControlType -eq 'Allow' -and $entry.IdentityReference.Value -notin
                @($administrators.Value,$system.Value,$workerSid.Value)) { throw 'PRIVATE_TARGET_ROOT_FOREIGN_ACL' }
        }
    }
    $summary.private_target = [ordered]@{root=$workBoundary;working_directory=$work;drive='D:';no_delete_share_held=$true
        initial_free_bytes=$initialFree;minimum_initial_free_bytes=32GB;abort_if_free_below_bytes=16GB;hard_disk_quota=$false}
    if ($Mode -ne 'Production') {
    $parentAcl = Get-Acl -LiteralPath $workBoundary
    $parentAcl.AddAccessRule($ancestorRule)
    Set-Acl -LiteralPath $workBoundary -AclObject $parentAcl
    New-PrivateDirectory $work @([Security.AccessControl.FileSystemAccessRule]::new($workerSid,'Modify','ContainerInherit,ObjectInherit','None','Allow'))
    New-PrivateDirectory $result @(
        [Security.AccessControl.FileSystemAccessRule]::new($workerSid,
            [Security.AccessControl.FileSystemRights]'ListDirectory,CreateFiles,CreateDirectories,ReadAttributes,ReadExtendedAttributes,ReadPermissions,Traverse,Synchronize','ContainerInherit','None','Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($creatorOwner,
            [Security.AccessControl.FileSystemRights]'ReadData,WriteData,AppendData,ReadAttributes,WriteAttributes,ReadExtendedAttributes,WriteExtendedAttributes,ReadPermissions,Synchronize','ObjectInherit','InheritOnly','Allow')
    )
    New-PrivateDirectory $sealed
    $startIn = Join-Path $root 'work'
    $startInAcl = [Security.AccessControl.DirectorySecurity]::new()
    $startInAcl.SetOwner($administrators)
    $startInAcl.SetAccessRuleProtection($true,$false)
    foreach ($sid in @($administrators,$system)) {
        $startInAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl','None','None','Allow'))
    }
    $startInAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($workerSid,'ReadAndExecute','None','None','Allow'))
    $null = [IO.Directory]::CreateDirectory($startIn,$startInAcl)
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
        $startIn = Join-Path $root 'work'
        foreach ($path in $work,$result,$sealed,$startIn) { Assert-Plain $path }
        Assert-PrivateAcl $sealed
    }

    $stage = 'VERIFY_TASK'
    $argsLine = Get-WorkerArgs $root $timeout
    $taskDacl = "D:PAI(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;$($workerSid.Value))"
    $task = $folder.GetTask($taskName)
    $taskXmlHash = Get-TaskXmlHash $task
    if ($Mode -eq 'Production' -and $taskXmlHash -cne $approval.worker_task_xml_sha256) { throw 'PRODUCTION_TASK_XML_MISMATCH' }
    if ($Mode -eq 'PrepareProduction' -and $taskXmlHash -cne $qualification.unstarted_production_task.xml_sha256) {
        throw 'PRODUCTION_TASK_CHANGED_SINCE_SYNTHETIC_QUALIFICATION'
    }
    $def = $task.Definition
    $sid = if ($def.Principal.UserId -like 'S-1-*') { $def.Principal.UserId } else {
        ([Security.Principal.NTAccount]::new($def.Principal.UserId)).Translate([Security.Principal.SecurityIdentifier]).Value
    }
    if ($sid -cne $workerSid.Value -or $def.Principal.RunLevel -ne 0 -or $def.Principal.LogonType -ne 1 -or $def.Actions.Count -ne 1 -or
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
    $control = Join-Path $runtime 'stage5_relay_control_v03.py'
    $rebind = Join-Path $PSScriptRoot 'Prepare-E012RetainedBundleRetry-v01.ps1'
    if ((Hash $rebind) -cne 'a0ab83db262436b909db724530d53f5d51e5f86d7762fcce65c2b59cf96ee904') { throw 'RETRY_REBIND_IMPLEMENTATION_MISMATCH' }
    & $rebind -RetryAdmissionSha256 $RetryAdmissionSha256
    $summary.reused_existing_panels = $true
    $summary.panel_open_requests = 0
    $summary.retry_admission_sha256 = $RetryAdmissionSha256.ToLowerInvariant()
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
        if ($drive.AvailableFreeSpace -lt 16GB) {
            if ($task.State -in @(2,4)) { $task.Stop(0) }
            throw 'PRIVATE_TARGET_DRIVE_FREE_SPACE_FLOOR'
        }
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
        !$workerIdentity.existing_receipt_write_denied -or !$workerIdentity.outbound_blocked_by_policy -or $workerIdentity.exit_code -ne 0 -or
        $workerIdentity.worker_private_work_root -cne $work -or
        $workerIdentity.binding_sha256 -cne (Hash (Join-Path $inputs 'relay-binding.json'))) {
        throw 'RELAY_WORKER_IDENTITY_RECEIPT_MISMATCH'
    }
    $summary.worker_checks = [ordered]@{private_canary_read_denied=$true;inputs_read_only=$true;
        existing_receipt_write_denied=$true;outbound_blocked_by_policy=$true}
    $summary.worker_identity_sha256 = Hash $identityPath
    & $python -I -B $control 'seal' $root $tools --work-root $work --timeout-seconds $timeout
    if ($LASTEXITCODE -ne 0) { throw 'RELAY_RECEIPT_VERIFICATION_FAILED' }
    $receipt = Join-Path $sealed 'relay-receipt.json'
    $summary.private_receipt_sha256 = Hash $receipt
    $summary.private_target.final_free_bytes = $drive.AvailableFreeSpace
    $summary.status = if ($Mode -eq 'Synthetic') {'SYNTHETIC_SEPARATE_WORKER_VERIFIED'} else {'PROTECTED_RECEIPT_READY_FOR_INDEPENDENT_ADJUDICATION'}
    $stage = 'COMPLETE'
} catch {
    $summary.failure_type = $_.Exception.GetType().Name
    $summary.failure_line = $_.InvocationInfo.ScriptLineNumber
    if ($_.Exception.Message -cmatch '^[A-Z][A-Z0-9_]{3,100}$') { $summary.failure_code = $_.Exception.Message }
    throw
} finally {
    if ($null -ne $workLease) { $workLease.Dispose() }
    $summary.stage = $stage
    $summary.utc = [DateTime]::UtcNow.ToString('o')
    Write-NewJson (Join-Path $review $summaryName) $summary
}
