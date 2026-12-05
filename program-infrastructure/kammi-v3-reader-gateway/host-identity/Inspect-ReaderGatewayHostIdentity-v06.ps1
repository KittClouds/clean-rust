[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$TaskName = 'KammiV3ReaderGateway-Synthetic-v01'
$StateRoot = 'C:\ProgramData\KammiV3ReaderGateway-v01'
$InstallRoot = 'C:\Program Files\KammiV3ReaderGateway-v01'
$GatewayPort = 4194
$FakeV3Port = 4197
$ReceiptPath = Join-Path $StateRoot 'review\host-identity-install-receipt-v06.json'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this read-only diagnostic from Administrator Windows PowerShell 5.1.'
}
if ($PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5) {
    throw 'Use Windows PowerShell 5.1 (Desktop edition).'
}

$receipt = $null
if (Test-Path -LiteralPath $ReceiptPath -PathType Leaf) {
    $receipt = Get-Content -LiteralPath $ReceiptPath -Raw | ConvertFrom-Json
}

$task = $null
$taskInfo = $null
$taskSddl = $null
$taskReadError = $null
try {
    $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
    $taskInfo = Get-ScheduledTaskInfo -TaskName $TaskName -ErrorAction Stop
    $service = New-Object -ComObject Schedule.Service
    $service.Connect()
    $taskSddl = [string]$service.GetFolder('\').GetTask($TaskName).GetSecurityDescriptor(7)
} catch {
    $taskReadError = [ordered]@{
        type = $_.Exception.GetType().FullName
        hresult = ('0x{0:X8}' -f ($_.Exception.HResult -band 0xffffffff))
        message = [string]$_.Exception.Message
    }
}

$processes = @()
foreach ($process in @(Get-CimInstance Win32_Process -Filter "Name='kammi-v3-reader-gateway.exe'" -ErrorAction SilentlyContinue)) {
    $owner = $null
    try {
        $ownerResult = $process.GetOwnerSid()
        if ($ownerResult.ReturnValue -eq 0) { $owner = [string]$ownerResult.Sid }
    } catch { }
    $processes += [ordered]@{
        process_id = [int]$process.ProcessId
        created = [string]$process.CreationDate
        executable_path = [string]$process.ExecutablePath
        owner_sid = $owner
    }
}

$listeners = @()
foreach ($port in @($GatewayPort, $FakeV3Port)) {
    foreach ($listener in @(Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue)) {
        $listeners += [ordered]@{
            address = [string]$listener.LocalAddress
            port = [int]$listener.LocalPort
            process_id = [int]$listener.OwningProcess
        }
    }
}

$paths = @(
    $InstallRoot,
    (Join-Path $InstallRoot 'kammi-v3-reader-gateway.exe'),
    $StateRoot,
    (Join-Path $StateRoot 'config'),
    (Join-Path $StateRoot 'config\gateway-config.json'),
    (Join-Path $StateRoot 'secrets'),
    (Join-Path $StateRoot 'secrets\synthetic-v3-token.txt'),
    (Join-Path $StateRoot 'audit'),
    (Join-Path $StateRoot 'audit\reader-audit.jsonl')
)
$fileSecurity = @()
foreach ($path in $paths) {
    if (Test-Path -LiteralPath $path) {
        $item = Get-Item -LiteralPath $path -Force
        $acl = Get-Acl -LiteralPath $path
        $fileSecurity += [ordered]@{
            path = $path
            is_directory = [bool]$item.PSIsContainer
            bytes = if ($item.PSIsContainer) { $null } else { [int64]$item.Length }
            owner_sid = $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
            sddl = [string]$acl.Sddl
        }
    } else {
        $fileSecurity += [ordered]@{ path = $path; missing = $true }
    }
}

$lastTaskResult = $null
if ($null -ne $taskInfo) {
    $lastTaskResult = '0x{0:X8}' -f ($taskInfo.LastTaskResult -band 0xffffffff)
}

$report = [ordered]@{
    report_id = 'KAMMI_V3_READER_HOST_IDENTITY_V06_READ_ONLY_DIAGNOSTIC'
    observed_utc = [DateTime]::UtcNow.ToString('o')
    run_as = $identity.Name
    administrator = $true
    v06_receipt = if ($null -eq $receipt) { $null } else { [ordered]@{
        receipt_id = [string]$receipt.receipt_id
        status = [string]$receipt.status
        failure_stage = [string]$receipt.failure_stage
        failure_message = [string]$receipt.failure_message
        sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $ReceiptPath).Hash.ToLowerInvariant()
    } }
    task = if ($null -eq $task) { $null } else { [ordered]@{
        name = [string]$task.TaskName
        state = [string]$task.State
        enabled = [bool]$task.Settings.Enabled
        principal = [string]$task.Principal.UserId
        logon_type = [string]$task.Principal.LogonType
        run_level = [string]$task.Principal.RunLevel
        last_run_utc = ([DateTime]$taskInfo.LastRunTime).ToUniversalTime().ToString('o')
        last_task_result = $lastTaskResult
        actions = @($task.Actions | ForEach-Object { [ordered]@{
            execute = [string]$_.Execute
            arguments = [string]$_.Arguments
            working_directory = [string]$_.WorkingDirectory
        } })
        security_descriptor = $taskSddl
    } }
    task_read_error = $taskReadError
    processes = $processes
    listeners = $listeners
    filesystem_security = $fileSecurity
    audit_file_contents_read = $false
    config_and_credential_contents_read = $false
    live_daemon_contacted = $false
    protected_evaluation_accessed = $false
    external_tunnel_enabled = $false
}

$report | ConvertTo-Json -Depth 8
