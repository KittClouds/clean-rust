#Requires -Version 5.1
# Resume the interrupted v01 cutover from an elevated PowerShell opened as the same account.
# The v01-created standard account and protected ProgramData root are reconciled in place.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$taskName = 'KammiV3LocalGraphDaemon'
$workerName = 'KammiV3Worker'
$exe = 'C:\Program Files\KammiV3\bin\kammid.exe'
$binDir = Split-Path -Parent $exe
$dataDir = 'D:\kammi-v3-data'
$programDataRoot = 'C:\ProgramData\KammiV3'
$secretDir = Join-Path $programDataRoot 'server'
$secretPath = Join-Path $secretDir 'tokens.json'
$launcherPath = Join-Path $programDataRoot 'Run-KammiV3.ps1'
$recordRoot = 'D:\kammi-preservation\kammi-v3-identity-cutover-v03'
$recordPath = Join-Path $recordRoot 'identity-cutover-receipt-v03.json'
$progressPath = Join-Path $recordRoot 'identity-cutover-progress-v03.json'
$failurePath = Join-Path $recordRoot 'identity-cutover-failure-v03.json'
$expectedExe = '15cd08a20761ab1de9e365103c23a964ef4a1e416de5e9d19d7f09b652f90554'

function New-RandomText([int]$Bytes = 32) {
    $raw = [byte[]]::new($Bytes)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($raw) } finally { $rng.Dispose() }
    try { [Convert]::ToBase64String($raw).TrimEnd('=').Replace('+','-').Replace('/','_') }
    finally { [Array]::Clear($raw,0,$raw.Length) }
}

function Get-TextSha256([string]$Text) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Set-ExactAcl([string]$Path,[string]$WorkerSid,[bool]$Directory,[Security.AccessControl.FileSystemRights]$WorkerRights) {
    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true,$false)
    foreach ($entry in @($acl.Access)) { [void]$acl.RemoveAccessRuleSpecific($entry) }
    $system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
    $admins = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
    $worker = [Security.Principal.SecurityIdentifier]::new($WorkerSid)
    $inherit = if ($Directory) { [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit } else { [Security.AccessControl.InheritanceFlags]::None }
    $allow = [Security.AccessControl.AccessControlType]::Allow
    $acl.SetOwner($system)
    [void]$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($system,[Security.AccessControl.FileSystemRights]::FullControl,$inherit,[Security.AccessControl.PropagationFlags]::None,$allow))
    [void]$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($admins,[Security.AccessControl.FileSystemRights]::FullControl,$inherit,[Security.AccessControl.PropagationFlags]::None,$allow))
    [void]$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($worker,$WorkerRights,$inherit,[Security.AccessControl.PropagationFlags]::None,$allow))
    Set-Acl -LiteralPath $Path -AclObject $acl
}

$script:steps = @()
$script:currentStep = 'INITIALIZE'
function Set-Step([string]$Name) {
    $script:currentStep = $Name
    $script:steps += $Name
    $record = [ordered]@{schema='kammi.v3.identity-cutover-progress/v03';status='IN_PROGRESS';current_step=$Name;completed_steps=$script:steps;updated_utc=[DateTime]::UtcNow.ToString('o')}
    [IO.File]::WriteAllText($script:progressPath,($record | ConvertTo-Json -Depth 5),[Text.UTF8Encoding]::new($false))
    Write-Output "STEP=$Name"
}

function Invoke-Mcp([string]$Body,[string]$Bearer) {
    $headers = @{}
    if (-not [string]::IsNullOrEmpty($Bearer)) { $headers.Authorization = "Bearer $Bearer" }
    try {
        $r = Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:4193/mcp' -Method Post -ContentType 'application/json' -Headers $headers -Body $Body -TimeoutSec 8
        return [pscustomobject]@{Status=[int]$r.StatusCode;Json=($r.Content | ConvertFrom-Json -ErrorAction Stop)}
    } catch {
        if ($null -eq $_.Exception.Response) { throw }
        $status = [int]$_.Exception.Response.StatusCode
        $bodyText = ''
        try { $sr=[IO.StreamReader]::new($_.Exception.Response.GetResponseStream()); try {$bodyText=$sr.ReadToEnd()} finally {$sr.Dispose()} } catch {}
        $json = $null
        if ($bodyText) { try {$json=$bodyText | ConvertFrom-Json -ErrorAction Stop} catch {} }
        return [pscustomobject]@{Status=$status;Json=$json}
    }
}

$lsaSource = @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Security.Principal;
public static class KammiV3LsaPolicyV02 {
    [StructLayout(LayoutKind.Sequential)]
    private struct LSA_OBJECT_ATTRIBUTES {
        public UInt32 Length; public IntPtr RootDirectory; public IntPtr ObjectName;
        public UInt32 Attributes; public IntPtr SecurityDescriptor; public IntPtr SecurityQualityOfService;
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct LSA_UNICODE_STRING { public UInt16 Length; public UInt16 MaximumLength; public IntPtr Buffer; }
    [DllImport("advapi32.dll")] private static extern UInt32 LsaOpenPolicy(IntPtr SystemName, ref LSA_OBJECT_ATTRIBUTES ObjectAttributes, UInt32 DesiredAccess, out IntPtr PolicyHandle);
    [DllImport("advapi32.dll")] private static extern UInt32 LsaAddAccountRights(IntPtr PolicyHandle, IntPtr AccountSid, ref LSA_UNICODE_STRING UserRights, UInt32 CountOfRights);
    [DllImport("advapi32.dll")] private static extern UInt32 LsaClose(IntPtr PolicyHandle);
    [DllImport("advapi32.dll")] private static extern UInt32 LsaNtStatusToWinError(UInt32 Status);
    private static void Check(UInt32 status) { if (status != 0) throw new Win32Exception((int)LsaNtStatusToWinError(status)); }
    public static void GrantBatchLogon(string sidText) {
        SecurityIdentifier sid = new SecurityIdentifier(sidText);
        byte[] sidBytes = new byte[sid.BinaryLength];
        sid.GetBinaryForm(sidBytes, 0);
        GCHandle pinned = GCHandle.Alloc(sidBytes, GCHandleType.Pinned);
        IntPtr name = Marshal.StringToHGlobalUni("SeBatchLogonRight");
        IntPtr policy = IntPtr.Zero;
        try {
            LSA_OBJECT_ATTRIBUTES attributes = new LSA_OBJECT_ATTRIBUTES();
            attributes.Length = (UInt32)Marshal.SizeOf(typeof(LSA_OBJECT_ATTRIBUTES));
            Check(LsaOpenPolicy(IntPtr.Zero, ref attributes, 0x810, out policy));
            LSA_UNICODE_STRING right = new LSA_UNICODE_STRING();
            right.Length = (UInt16)("SeBatchLogonRight".Length * 2);
            right.MaximumLength = (UInt16)(right.Length + 2);
            right.Buffer = name;
            Check(LsaAddAccountRights(policy, pinned.AddrOfPinnedObject(), ref right, 1));
        } finally {
            if (policy != IntPtr.Zero) LsaClose(policy);
            Marshal.ZeroFreeGlobalAllocUnicode(name);
            pinned.Free();
            Array.Clear(sidBytes, 0, sidBytes.Length);
        }
    }
}
'@

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'ELEVATED_POWERSHELL_REQUIRED' }
if ($identity.Name -notmatch '\\shuga$') { throw 'RUN_ELEVATED_AS_THE_EXISTING_SHUGA_ACCOUNT' }
if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant() -cne $expectedExe) { throw 'FROZEN_DAEMON_HASH_MISMATCH' }
if (-not (Test-Path -LiteralPath $dataDir -PathType Container)) { throw 'V3_DATA_DIRECTORY_MISSING' }
if (Test-Path -LiteralPath $recordPath) { throw 'CUTOVER_RECEIPT_ALREADY_EXISTS' }
if (Test-Path -LiteralPath $recordRoot) { throw 'V02_RECORD_ROOT_ALREADY_EXISTS_REVIEW_BEFORE_USE' }

$task = Get-ScheduledTask -TaskName $taskName -TaskPath '\' -ErrorAction Stop
$existingWorker = Get-LocalUser -Name $workerName -ErrorAction SilentlyContinue
if ($existingWorker -and (Get-LocalGroupMember -Group 'Administrators' -ErrorAction Stop | Where-Object { $_.SID.Value -eq $existingWorker.SID.Value })) { throw 'EXISTING_WORKER_ACCOUNT_IS_ADMINISTRATOR' }
if (@(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.Principal.UserId -match '(^|\\)KammiV3Worker$' -and $_.TaskName -ne $taskName }).Count -gt 0) { throw 'WORKER_ACCOUNT_BOUND_TO_ANOTHER_TASK' }
$listen = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen -ErrorAction SilentlyContinue)
if ($listen.Count -ne 1) { throw 'EXPECTED_ONE_LOOPBACK_V3_LISTENER' }
$daemonPid = [int]$listen[0].OwningProcess
$daemon = Get-CimInstance Win32_Process -Filter "ProcessId = $daemonPid" -ErrorAction Stop
$owner = Invoke-CimMethod -InputObject $daemon -MethodName GetOwnerSid -ErrorAction Stop
if ($daemon.ExecutablePath -cne $exe -or $owner.Sid -cne $identity.User.Value) { throw 'CURRENT_DAEMON_BINDING_MISMATCH' }
if ($task.Principal.UserId -notmatch '(^|\\)shuga$' -or [int]$task.Principal.LogonType -ne 3 -or $task.Actions[0].Execute -cne $exe) { throw 'CURRENT_TASK_BINDING_MISMATCH' }
if (@(Get-NetTCPConnection -LocalPort 4193 -State Established -ErrorAction SilentlyContinue).Count -gt 0) { throw 'ACTIVE_CLIENT_CONNECTIONS_PRESENT_RETRY_DURING_QUIET_WINDOW' }

$tree = @(Get-ChildItem -LiteralPath $dataDir -Force -Recurse -ErrorAction Stop)
if (@($tree | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }).Count -gt 0) { throw 'DATA_TREE_CONTAINS_REPARSE_POINT' }

$oldClientToken = [Environment]::GetEnvironmentVariable('KAMMI_V3_TOKEN','User')
$oldWorkerToken = [Environment]::GetEnvironmentVariable('KAMMI_V3_WORKER_TOKEN','User')
if ([string]::IsNullOrWhiteSpace($oldClientToken) -or [string]::IsNullOrWhiteSpace($oldWorkerToken) -or $oldClientToken -cne $oldWorkerToken) { throw 'CURRENT_USER_TOKEN_BINDINGS_MISSING_OR_DIFFERENT' }
$readerToken = $oldClientToken
$workerToken = New-RandomText
$workerPassword = New-RandomText 48
if ($readerToken -ceq $workerToken) { throw 'TOKEN_COLLISION' }
$oldTaskXml = Export-ScheduledTask -TaskName $taskName -TaskPath '\'
$aclSnapshots = @()
foreach ($item in @((Get-Item -LiteralPath $dataDir)) + $tree) {
    $acl = Get-Acl -LiteralPath $item.FullName
    $aclSnapshots += [pscustomobject]@{Path=$item.FullName;Sddl=$acl.GetSecurityDescriptorSddlForm([Security.AccessControl.AccessControlSections]::Access);OwnerSid=([Security.Principal.NTAccount]::new($acl.Owner).Translate([Security.Principal.SecurityIdentifier]).Value)}
}
$installItems = @((Get-Item -LiteralPath $binDir)) + @(Get-ChildItem -LiteralPath $binDir -Force -Recurse -ErrorAction Stop)
$installAclSnapshots = @()
foreach ($item in $installItems) { $acl=Get-Acl -LiteralPath $item.FullName; $installAclSnapshots += [pscustomobject]@{Path=$item.FullName;Sddl=$acl.GetSecurityDescriptorSddlForm([Security.AccessControl.AccessControlSections]::Access);OwnerSid=([Security.Principal.NTAccount]::new($acl.Owner).Translate([Security.Principal.SecurityIdentifier]).Value)} }

[void](New-Item -ItemType Directory -Path $recordRoot)
$backupPath = Join-Path $recordRoot 'KammiV3LocalGraphDaemon-before-v03.xml'
[IO.File]::WriteAllText($backupPath,$oldTaskXml,[Text.UTF8Encoding]::new($false))
$backupDigest = (Get-FileHash -LiteralPath $backupPath -Algorithm SHA256).Hash.ToLowerInvariant()
[IO.File]::WriteAllText((Join-Path $recordRoot 'acl-rollback-v03.json'),(@{data=$aclSnapshots;install=$installAclSnapshots} | ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))

$taskIdentityReadback = $null
$checks = $null
$workerCreated = $false
$cutoverStarted = $false
$committed = $false
$newPid = 0
try {
    $cutoverStarted = $true
    Set-Step 'RECONCILE_WORKER_ACCOUNT'
    $securePassword = ConvertTo-SecureString $workerPassword -AsPlainText -Force
    if ($existingWorker) {
        Set-LocalUser -Name $workerName -Password $securePassword -PasswordNeverExpires $true -UserMayChangePassword $false -Description 'Noninteractive Kammi V3 graph daemon identity'
        Enable-LocalUser -Name $workerName
    } else {
        New-LocalUser -Name $workerName -Password $securePassword -PasswordNeverExpires -UserMayNotChangePassword -Description 'Noninteractive Kammi V3 graph daemon identity' | Out-Null
    }
    $workerCreated = $true
    $workerSid = (Get-LocalUser -Name $workerName).SID.Value
    if (-not (Get-LocalGroupMember -Group 'Users' -ErrorAction Stop | Where-Object { $_.SID.Value -eq $workerSid })) { Add-LocalGroupMember -Group 'Users' -Member $workerName }
    if (Get-LocalGroupMember -Group 'Administrators' -ErrorAction Stop | Where-Object { $_.SID.Value -eq $workerSid }) { throw 'WORKER_ACCOUNT_MUST_NOT_BE_ADMINISTRATOR' }
    Set-Step 'GRANT_BATCH_LOGON_RIGHT'
    if (-not ('KammiV3LsaPolicyV02' -as [type])) { Add-Type -TypeDefinition $lsaSource -Language CSharp }
    [KammiV3LsaPolicyV02]::GrantBatchLogon($workerSid)

    Set-Step 'RECONCILE_PROTECTED_PROGRAMDATA'
    if (Test-Path -LiteralPath $programDataRoot) {
        $allowedRootEntries = @('server','Run-KammiV3.ps1')
        foreach ($entry in @(Get-ChildItem -LiteralPath $programDataRoot -Force -ErrorAction Stop)) {
            if ($entry.Name -notin $allowedRootEntries -or ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'UNEXPECTED_PROGRAMDATA_ENTRY' }
        }
    }
    Set-Step 'CREATE_PROGRAMDATA_DIRECTORIES'
    [void](New-Item -ItemType Directory -Path $programDataRoot -Force)
    [void](New-Item -ItemType Directory -Path $secretDir -Force)
    foreach ($entry in @(Get-ChildItem -LiteralPath $secretDir -Force -ErrorAction Stop)) {
        if ($entry.Name -cne 'tokens.json' -or ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'UNEXPECTED_SERVER_SECRET_ENTRY' }
    }
    Set-Step 'SECURE_PROGRAMDATA_ACLS'
    Set-ExactAcl $programDataRoot $workerSid $true ([Security.AccessControl.FileSystemRights]::ReadAndExecute)
    Set-ExactAcl $secretDir $workerSid $true ([Security.AccessControl.FileSystemRights]::ReadAndExecute)
    $secret = [ordered]@{schema='kammi.v3.server-tokens/v03';reader_token=$readerToken;worker_token=$workerToken}
    Set-Step 'WRITE_PROTECTED_SERVER_TOKENS'
    [IO.File]::WriteAllText($secretPath,($secret | ConvertTo-Json -Compress),[Text.UTF8Encoding]::new($false))
    Set-ExactAcl $secretPath $workerSid $false ([Security.AccessControl.FileSystemRights]::Read)

    $launcher = @'
$ErrorActionPreference = 'Stop'
$secret = Get-Content -LiteralPath 'C:\ProgramData\KammiV3\server\tokens.json' -Raw | ConvertFrom-Json -ErrorAction Stop
if ([string]::IsNullOrWhiteSpace($secret.reader_token) -or [string]::IsNullOrWhiteSpace($secret.worker_token) -or $secret.reader_token -ceq $secret.worker_token) { throw 'INVALID_SERVER_TOKEN_BINDING' }
$env:KAMMI_V3_READER_TOKEN = [string]$secret.reader_token
$env:KAMMI_V3_WORKER_TOKEN = [string]$secret.worker_token
Remove-Item Env:KAMMI_V3_REVIEWER_TOKEN -ErrorAction SilentlyContinue
Remove-Item Env:KAMMI_V3_CUSTODY_TOKEN -ErrorAction SilentlyContinue
$env:KAMMI_V3_DATA_DIR = 'D:\kammi-v3-data'
$env:KAMMI_V3_BIND = '127.0.0.1:4193'
& 'C:\Program Files\KammiV3\bin\kammid.exe' --data-dir 'D:\kammi-v3-data' --bind '127.0.0.1:4193' --require-auth
exit $LASTEXITCODE
'@
    Set-Step 'WRITE_PROTECTED_LAUNCHER'
    [IO.File]::WriteAllText($launcherPath,$launcher,[Text.UTF8Encoding]::new($false))
    Set-ExactAcl $launcherPath $workerSid $false ([Security.AccessControl.FileSystemRights]::ReadAndExecute)

    Set-Step 'GRANT_BINARY_READ_EXECUTE'
    $workerSidObj = [Security.Principal.SecurityIdentifier]::new($workerSid)
    foreach ($item in $installItems) {
        $acl = Get-Acl -LiteralPath $item.FullName
        $inherit = if ($item.PSIsContainer) { [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit } else { [Security.AccessControl.InheritanceFlags]::None }
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($workerSidObj,[Security.AccessControl.FileSystemRights]::ReadAndExecute,$inherit,[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow))
        Set-Acl -LiteralPath $item.FullName -AclObject $acl
    }

    Set-Step 'STOP_OLD_DAEMON'
    Stop-ScheduledTask -TaskName $taskName -TaskPath '\' -ErrorAction SilentlyContinue
    $deadline = [DateTime]::UtcNow.AddSeconds(25)
    do {
        Start-Sleep -Milliseconds 250
        $still = Get-CimInstance Win32_Process -Filter "ProcessId = $daemonPid" -ErrorAction SilentlyContinue
    } while ($still -and [DateTime]::UtcNow -lt $deadline)
    if ($still) {
        if ($still.ExecutablePath -cne $exe) { throw 'REFUSE_TO_STOP_CHANGED_PROCESS_IDENTITY' }
        Stop-Process -Id $daemonPid -Force -ErrorAction Stop
        Start-Sleep -Milliseconds 500
    }
    if (Get-NetTCPConnection -LocalPort 4193 -State Listen -ErrorAction SilentlyContinue) { throw 'OLD_V3_LISTENER_DID_NOT_STOP' }

    Set-Step 'APPLY_DATA_ACL'
    $allDataItems = @((Get-Item -LiteralPath $dataDir)) + @(Get-ChildItem -LiteralPath $dataDir -Force -Recurse -ErrorAction Stop)
    foreach ($item in $allDataItems) { Set-ExactAcl $item.FullName $workerSid $item.PSIsContainer ([Security.AccessControl.FileSystemRights]::Modify) }

    Set-Step 'REGISTER_PASSWORD_STARTUP_TASK'
    $actionText = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $launcherPath + '"'
    $action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument $actionText -WorkingDirectory $programDataRoot
    $trigger = New-ScheduledTaskTrigger -AtStartup
    $principal = New-ScheduledTaskPrincipal -UserId "$env:COMPUTERNAME\$workerName" -LogonType Password -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
    $definition = New-ScheduledTask -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'Kammi V3 daemon under dedicated standard identity'
    Register-ScheduledTask -TaskName $taskName -InputObject $definition -User "$env:COMPUTERNAME\$workerName" -Password $workerPassword -Force | Out-Null
    Set-Step 'START_AND_VERIFY_DAEMON'
    Start-ScheduledTask -TaskName $taskName

    $deadline = [DateTime]::UtcNow.AddSeconds(90)
    do {
        Start-Sleep -Milliseconds 500
        $listen = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen -ErrorAction SilentlyContinue)
    } while ($listen.Count -eq 0 -and [DateTime]::UtcNow -lt $deadline)
    if ($listen.Count -ne 1) { throw 'DEDICATED_DAEMON_DID_NOT_BIND_ON_LOOPBACK' }
    $newPid = [int]$listen[0].OwningProcess
    $newProc = Get-CimInstance Win32_Process -Filter "ProcessId = $newPid" -ErrorAction Stop
    $newOwner = Invoke-CimMethod -InputObject $newProc -MethodName GetOwnerSid -ErrorAction Stop
    if ($newProc.ExecutablePath -cne $exe -or $newOwner.Sid -cne $workerSid) { throw 'DEDICATED_PROCESS_IDENTITY_OR_IMAGE_MISMATCH' }

    Set-Step 'VERIFY_AUTH_AND_ROLE_SEPARATION'
    $health = Invoke-RestMethod -UseBasicParsing -Uri 'http://127.0.0.1:4193/health' -TimeoutSec 8
    if ($health.status -cne 'ok' -or $health.server -cne 'kammi-v3') { throw 'HEALTH_CHECK_FAILED' }
    $initBody = @{jsonrpc='2.0';id=1;method='initialize';params=@{protocolVersion='2025-03-26';capabilities=@{};clientInfo=@{name='kammi-v3-identity-cutover';version='v03'}}} | ConvertTo-Json -Depth 6 -Compress
    $readerInit = Invoke-Mcp $initBody $readerToken
    $workerInit = Invoke-Mcp $initBody $workerToken
    $readerList = Invoke-Mcp (@{jsonrpc='2.0';id=2;method='tools/list';params=@{}} | ConvertTo-Json -Compress) $readerToken
    $workerList = Invoke-Mcp (@{jsonrpc='2.0';id=3;method='tools/list';params=@{}} | ConvertTo-Json -Compress) $workerToken
    $noAuth = Invoke-Mcp $initBody ''
    $readerNames = @($readerList.Json.result.tools | ForEach-Object { [string]$_.name })
    $workerNames = @($workerList.Json.result.tools | ForEach-Object { [string]$_.name })
    $statsBefore = Invoke-Mcp (@{jsonrpc='2.0';id=4;method='tools/call';params=@{name='graph_stats';arguments=@{}}} | ConvertTo-Json -Depth 6 -Compress) $readerToken
    # Safe no-op denial probe: if role filtering regresses, the empty LinkInput still cannot mutate graph state.
    $writeAttempt = Invoke-Mcp (@{jsonrpc='2.0';id=5;method='tools/call';params=@{name='graph_link';arguments=@{}}} | ConvertTo-Json -Depth 6 -Compress) $readerToken
    $statsAfter = Invoke-Mcp (@{jsonrpc='2.0';id=6;method='tools/call';params=@{name='graph_stats';arguments=@{}}} | ConvertTo-Json -Depth 6 -Compress) $readerToken
    $registeredTask = Get-ScheduledTask -TaskName $taskName -TaskPath '\' -ErrorAction Stop
    $registeredUser = [string]$registeredTask.Principal.UserId
    $registeredSid = ''
    try {
        if ($registeredUser -match '^S-1-') { $registeredSid = [Security.Principal.SecurityIdentifier]::new($registeredUser).Value }
        else {
            $accountName = if ($registeredUser.Contains('\')) { $registeredUser } else { "$env:COMPUTERNAME\$registeredUser" }
            $registeredSid = [Security.Principal.NTAccount]::new($accountName).Translate([Security.Principal.SecurityIdentifier]).Value
        }
    } catch { $registeredSid = '' }
    $registeredLogonType = [string]$registeredTask.Principal.LogonType
    $registeredLogonNumeric = -1
    try { $registeredLogonNumeric = [int]$registeredTask.Principal.LogonType } catch {}
    $taskIdentityReadback = [ordered]@{
        user_id_raw=$registeredUser
        principal_sid=$registeredSid
        logon_type_raw=$registeredLogonType
        logon_type_numeric=$registeredLogonNumeric
        run_level=[string]$registeredTask.Principal.RunLevel
        trigger_types=@($registeredTask.Triggers | ForEach-Object { $_.CimClass.CimClassName })
        action_executable=[string]$registeredTask.Actions[0].Execute
        action_arguments=[string]$registeredTask.Actions[0].Arguments
    }
    $taskPrincipalIsWorker = ($registeredSid -ceq $workerSid)
    $taskUsesPassword = ($registeredLogonType -ceq 'Password' -or $registeredLogonNumeric -eq 1)
    $checks = [ordered]@{
        daemon_hash_pinned=((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant() -ceq $expectedExe)
        task_is_password_logon_worker=($taskPrincipalIsWorker -and $taskUsesPassword)
        task_starts_at_boot=(@($taskIdentityReadback.trigger_types | Where-Object { $_ -match 'Boot' }).Count -eq 1)
        worker_is_standard_user=((Get-LocalGroupMember -Group 'Users' | Where-Object { $_.SID.Value -eq $workerSid }) -and -not (Get-LocalGroupMember -Group 'Administrators' | Where-Object { $_.SID.Value -eq $workerSid }))
        worker_has_batch_logon_right=$true
        process_runs_as_worker=($newOwner.Sid -ceq $workerSid)
        process_command_line_has_no_token=($newProc.CommandLine -notmatch [regex]::Escape($readerToken) -and $newProc.CommandLine -notmatch [regex]::Escape($workerToken))
        only_loopback_listener=($listen.Count -eq 1 -and $listen[0].LocalAddress -ceq '127.0.0.1')
        health_ok=($health.status -ceq 'ok')
        reader_auth_ok=($readerInit.Status -eq 200 -and $readerInit.Json.result.protocolVersion -ceq '2025-03-26')
        worker_auth_ok=($workerInit.Status -eq 200 -and $workerInit.Json.result.protocolVersion -ceq '2025-03-26')
        reader_lacks_write_tool=($readerList.Status -eq 200 -and $readerNames -notcontains 'graph_link')
        worker_has_write_tool=($workerList.Status -eq 200 -and $workerNames -contains 'graph_upsert_node')
        reader_write_denied=($writeAttempt.Json.error.code -eq -32003)
        reader_probe_left_graph_unchanged=($statsBefore.Status -eq 200 -and $statsAfter.Status -eq 200 -and (ConvertTo-Json -InputObject $statsBefore.Json.result -Compress -Depth 8) -ceq (ConvertTo-Json -InputObject $statsAfter.Json.result -Compress -Depth 8))
        unauthenticated_rejected=($noAuth.Status -eq 401)
        v1_writer_untouched=(@(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 8765 -State Listen -ErrorAction SilentlyContinue).Count -eq 1)
    }
    $failed = @($checks.GetEnumerator() | Where-Object { -not $_.Value })
    if ($failed.Count) { throw ('QUALIFICATION_CHECKS_FAILED: ' + ($failed.Name -join ',')) }

    Set-Step 'DOWNGRADE_USER_TOKEN_TO_READER'
    [Environment]::SetEnvironmentVariable('KAMMI_V3_TOKEN',$readerToken,'User')
    [Environment]::SetEnvironmentVariable('KAMMI_V3_WORKER_TOKEN',$null,'User')
    $env:KAMMI_V3_TOKEN = $readerToken
    Remove-Item Env:KAMMI_V3_WORKER_TOKEN -ErrorAction SilentlyContinue
    $checks.user_client_token_is_reader=([Environment]::GetEnvironmentVariable('KAMMI_V3_TOKEN','User') -ceq $readerToken)
    $checks.user_worker_token_removed=([string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable('KAMMI_V3_WORKER_TOKEN','User')))
    if (-not $checks.user_client_token_is_reader -or -not $checks.user_worker_token_removed) { throw 'USER_TOKEN_ROLE_BINDING_FAILED' }
    $record = [ordered]@{
        schema='kammi.v3.dedicated-identity-cutover/v03'
        status='DEDICATED_IDENTITY_CUTOVER_PASS'
        task_name=$taskName
        task_logon='Password; AtStartup; Limited'
        worker_account="$env:COMPUTERNAME\$workerName"
        worker_sid=$workerSid
        daemon_path=$exe
        daemon_sha256=$expectedExe
        process_id=$newPid
        data_directory=$dataDir
        secret_path=$secretPath
        reader_token_sha256=(Get-TextSha256 $readerToken)
        worker_token_sha256=(Get-TextSha256 $workerToken)
        reader_tools_count=$readerNames.Count
        worker_tools_count=$workerNames.Count
        checks=$checks
        task_identity_readback=$taskIdentityReadback
        old_task_backup='KammiV3LocalGraphDaemon-before-v03.xml'
        old_task_backup_sha256=$backupDigest
        receipt_utc=[DateTime]::UtcNow.ToString('o')
        raw_tokens_recorded=$false
        password_recorded=$false
    }
    [IO.File]::WriteAllText($recordPath,($record | ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))
    $committed = $true
    Set-Step 'COMPLETE'
    Write-Output 'STATUS=DEDICATED_IDENTITY_CUTOVER_PASS'
    Write-Output "RECEIPT=$recordPath"
    Write-Output 'EXISTING_CLIENT_TOKEN_DOWNGRADED_TO_READER=true'
    Write-Output 'CODEX_RESTART_REQUIRED_FOR_AUTH_REFRESH=false'
} catch {
    $primaryMessage = [string]$_.Exception.Message
    $safeMessage = $primaryMessage -replace '(?i)(token|password)\s*[:=]\s*\S+','$1=<redacted>'
    $rollbackStatus = 'NOT_NEEDED'
    if ($cutoverStarted -and -not $committed) { $rollbackStatus = 'IN_PROGRESS' }
    $failureRecord = [ordered]@{schema='kammi.v3.identity-cutover-failure/v03';status='FAILED';failed_step=$script:currentStep;message=$safeMessage;completed_steps=$script:steps;task_identity_readback=$taskIdentityReadback;checks=$checks;rollback=$rollbackStatus;receipt_utc=[DateTime]::UtcNow.ToString('o')}
    [IO.File]::WriteAllText($failurePath,($failureRecord | ConvertTo-Json -Depth 6),[Text.UTF8Encoding]::new($false))
    if ($cutoverStarted -and -not $committed) {
        try {
            Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
            if ($workerCreated) { Disable-LocalUser -Name $workerName -ErrorAction SilentlyContinue }
            if ($newPid -gt 0) {
                $p=Get-CimInstance Win32_Process -Filter "ProcessId = $newPid" -ErrorAction SilentlyContinue
                if ($p -and $p.ExecutablePath -ceq $exe) { Stop-Process -Id $newPid -Force -ErrorAction SilentlyContinue }
            }
            foreach ($snap in $aclSnapshots) {
                if (Test-Path -LiteralPath $snap.Path) {
                    $a=Get-Acl -LiteralPath $snap.Path
                    $a.SetSecurityDescriptorSddlForm($snap.Sddl,[Security.AccessControl.AccessControlSections]::Access)
                    $a.SetOwner([Security.Principal.SecurityIdentifier]::new($snap.OwnerSid))
                    Set-Acl -LiteralPath $snap.Path -AclObject $a
                }
            }
            foreach ($snap in $installAclSnapshots) {
                if (Test-Path -LiteralPath $snap.Path) {
                    $a=Get-Acl -LiteralPath $snap.Path
                    $a.SetSecurityDescriptorSddlForm($snap.Sddl,[Security.AccessControl.AccessControlSections]::Access)
                    $a.SetOwner([Security.Principal.SecurityIdentifier]::new($snap.OwnerSid))
                    Set-Acl -LiteralPath $snap.Path -AclObject $a
                }
            }
            [Environment]::SetEnvironmentVariable('KAMMI_V3_TOKEN',$oldClientToken,'User')
            [Environment]::SetEnvironmentVariable('KAMMI_V3_WORKER_TOKEN',$oldWorkerToken,'User')
            if ($oldClientToken) { $env:KAMMI_V3_TOKEN=$oldClientToken } else { Remove-Item Env:KAMMI_V3_TOKEN -ErrorAction SilentlyContinue }
            if ($oldWorkerToken) { $env:KAMMI_V3_WORKER_TOKEN=$oldWorkerToken } else { Remove-Item Env:KAMMI_V3_WORKER_TOKEN -ErrorAction SilentlyContinue }
            Register-ScheduledTask -TaskName $taskName -Xml $oldTaskXml -Force | Out-Null
            Start-ScheduledTask -TaskName $taskName
            $rollbackStatus = 'OLD_TASK_AND_DATA_ACL_RESTORED'
            Write-Output 'ROLLBACK=OLD_TASK_AND_DATA_ACL_RESTORED'
        } catch { $rollbackStatus = 'FAILED'; Write-Output ('ROLLBACK=FAILED: ' + $_.Exception.Message) }
    }
    $failureRecord.rollback = $rollbackStatus
    [IO.File]::WriteAllText($failurePath,($failureRecord | ConvertTo-Json -Depth 6),[Text.UTF8Encoding]::new($false))
    throw
} finally {
    $securePassword=$null; $workerPassword=$null; $readerToken=$null; $workerToken=$null; $oldWorkerToken=$null; $oldClientToken=$null; $secret=$null
}
