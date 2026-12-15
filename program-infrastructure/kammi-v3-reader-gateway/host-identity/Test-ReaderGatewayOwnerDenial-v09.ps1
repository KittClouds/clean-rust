[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$StateRoot = 'C:\ProgramData\KammiV3ReaderGateway-v01'
$InstallRoot = 'C:\Program Files\KammiV3ReaderGateway-v01'
$DiagnosticRoot = Join-Path $StateRoot 'diagnostics\startup-v02'
$TaskName = 'KammiV3ReaderGateway-Synthetic-v01'
$Port = 4194
$ExpectedBinarySha256 = '44a11454be197b60c34c92558bbce89d09628a5628eb36f6f90584f370fd9208'
$ReceiptPath = Join-Path $StateRoot 'review\host-identity-install-receipt-v08.json'
$ExpectedV06ReceiptSha256 = 'dda0f16c18fa46cb679e0913c6689b02c79241cb6bcb196131b98846f2918af9'
$ExpectedV08ReceiptSha256 = '3740f43c216576ae0efdd534aeedc052b1c29101bb1521b8600fd3ca7e15bd3d'
$V08ProbeOutputPath = Join-Path $env:TEMP 'kammi-v3-reader-gateway-owner-denial-v08.json'
$ExpectedV08ProbeSha256 = 'bd914a01daf5aa61b5160285950028af76603cfbfce01ae3797e7fb950b4c282'
$OutputPath = Join-Path $env:TEMP 'kammi-v3-reader-gateway-owner-denial-v09.json'

$nativeSource = @'
using System;
using System.Runtime.InteropServices;

public static class KammiOwnerDenialNativeV09
{
    private const uint OpenExisting = 3;
    private const uint CreateNew = 1;
    private const uint FileFlagBackupSemantics = 0x02000000;
    private const uint FileAttributeTemporary = 0x00000100;
    private static readonly IntPtr InvalidHandle = new IntPtr(-1);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CreateFileW(
        string name, uint desiredAccess, uint shareMode, IntPtr securityAttributes,
        uint creationDisposition, uint flagsAndAttributes, IntPtr templateFile);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr OpenProcess(uint desiredAccess, bool inheritHandle, int processId);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr handle);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool DeleteFileW(string name);

    public static int ProbeWriteDac(string path, bool directory)
    {
        uint flags = directory ? FileFlagBackupSemantics : 0;
        IntPtr handle = CreateFileW(path, 0x00040000, 7, IntPtr.Zero, OpenExisting, flags, IntPtr.Zero);
        if (handle == IntPtr.Zero || handle == InvalidHandle)
            return Marshal.GetLastWin32Error();
        CloseHandle(handle);
        return 0;
    }

    public static string ProbeCreateFile(string directory, string leafName)
    {
        string path = System.IO.Path.Combine(directory, leafName);
        IntPtr handle = CreateFileW(path, 0x40000000, 0, IntPtr.Zero, CreateNew,
            FileAttributeTemporary, IntPtr.Zero);
        if (handle == IntPtr.Zero || handle == InvalidHandle)
        {
            int error = Marshal.GetLastWin32Error();
            return error == 5 ? "ACCESS_DENIED" : "INCONCLUSIVE_WIN32_" + error;
        }
        CloseHandle(handle);
        if (DeleteFileW(path))
            return "UNEXPECTEDLY_CREATED_AND_DELETED";
        return "UNEXPECTEDLY_CREATED_RETAINED:" + path;
    }

    public static int ProbeProcessAccess(int processId, uint desiredAccess)
    {
        IntPtr handle = OpenProcess(desiredAccess, false, processId);
        if (handle == IntPtr.Zero)
            return Marshal.GetLastWin32Error();
        CloseHandle(handle);
        return 0;
    }
}
'@

function Test-ReadDenied {
    param([Parameter(Mandatory)][string]$Path)
    try {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        $stream.Dispose()
        return 'UNEXPECTEDLY_ALLOWED'
    } catch [UnauthorizedAccessException] {
        return 'ACCESS_DENIED'
    } catch [IO.IOException] {
        if ($_.Exception.HResult -eq -2147024891) { return 'ACCESS_DENIED' }
        return "INCONCLUSIVE_IO_$($_.Exception.HResult)"
    } catch {
        return "UNEXPECTED_$($_.Exception.GetType().Name)"
    }
}

function Test-WriteOpenDenied {
    param([Parameter(Mandatory)][string]$Path)
    try {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
        $stream.Dispose()
        return 'UNEXPECTEDLY_ALLOWED'
    } catch [UnauthorizedAccessException] {
        return 'ACCESS_DENIED'
    } catch [IO.IOException] {
        if ($_.Exception.HResult -eq -2147024891) { return 'ACCESS_DENIED' }
        return "INCONCLUSIVE_IO_$($_.Exception.HResult)"
    } catch {
        return "UNEXPECTED_$($_.Exception.GetType().Name)"
    }
}

function Test-CreateDenied {
    param([Parameter(Mandatory)][string]$Directory)
    $leaf = '.kammi-denial-probe-' + [Guid]::NewGuid().ToString('N')
    return [KammiOwnerDenialNativeV09]::ProbeCreateFile($Directory, $leaf)
}

function Test-WriteDacDenied {
    param([Parameter(Mandatory)][string]$Path, [switch]$Directory)
    $errorCode = [KammiOwnerDenialNativeV09]::ProbeWriteDac($Path, [bool]$Directory)
    if ($errorCode -eq 5) { return 'ACCESS_DENIED' }
    if ($errorCode -eq 0) { return 'UNEXPECTEDLY_ALLOWED' }
    return "INCONCLUSIVE_WIN32_$errorCode"
}

function Test-ProcessAccessDenied {
    param([int]$ProcessId, [uint32]$Access)
    $errorCode = [KammiOwnerDenialNativeV09]::ProbeProcessAccess($ProcessId, $Access)
    if ($errorCode -eq 5) { return 'ACCESS_DENIED' }
    if ($errorCode -eq 0) { return 'UNEXPECTEDLY_ALLOWED_HANDLE_CLOSED' }
    return "INCONCLUSIVE_WIN32_$errorCode"
}

function Test-TaskReadDenied {
    param([string]$Name)
    try {
        $service = New-Object -ComObject Schedule.Service
        $service.Connect()
        $folder = $service.GetFolder('\')
        $null = $folder.GetTask($Name)
        return 'UNEXPECTEDLY_READABLE'
    } catch [Runtime.InteropServices.COMException] {
        if (('0x{0:X8}' -f ($_.Exception.HResult -band 0xffffffff)) -eq '0x80070005') { return 'ACCESS_DENIED' }
        return ('INCONCLUSIVE_HRESULT_0x{0:X8}' -f ($_.Exception.HResult -band 0xffffffff))
    } catch [UnauthorizedAccessException] {
        $hresult = '0x{0:X8}' -f ($_.Exception.HResult -band 0xffffffff)
        if ($hresult -eq '0x80070005') { return 'ACCESS_DENIED' }
        return "INCONCLUSIVE_HRESULT_$hresult"
    } catch {
        return "UNEXPECTED_$($_.Exception.GetType().Name)"
    }
}

if (-not ('KammiOwnerDenialNativeV09' -as [type])) {
    Add-Type -TypeDefinition $nativeSource -Language CSharp
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this probe in ordinary, non-elevated shuga PowerShell.'
}
if (Test-Path -LiteralPath $OutputPath) { throw 'The v09 probe receipt already exists; preserving it.' }
if (-not (Test-Path -LiteralPath $V08ProbeOutputPath -PathType Leaf) -or
    (Get-FileHash -Algorithm SHA256 -LiteralPath $V08ProbeOutputPath).Hash.ToLowerInvariant() -cne $ExpectedV08ProbeSha256) {
    throw 'The preserved v08 probe result is missing or changed.'
}
$v08Probe = Get-Content -Raw -LiteralPath $V08ProbeOutputPath -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
$v08Checks = @($v08Probe.effective_denial_probes.PSObject.Properties)
$v08OtherFailures = @($v08Checks | Where-Object { $_.Name -ne 'task_query' -and $_.Value -ne 'ACCESS_DENIED' })
if ($v08Probe.receipt_id -cne 'KAMMI_V3_READER_OWNER_DENIAL_PROBE_V08' -or
    $v08Probe.status -cne 'HOST_IDENTITY_EFFECTIVE_DENIAL_FAIL' -or
    $v08Probe.probe_is_administrator -ne $false -or
    $v08Probe.effective_denial_probes.task_query -cne 'UNEXPECTED_UnauthorizedAccessException' -or
    $v08Checks.Count -ne 21 -or $v08OtherFailures.Count -ne 0 -or
    $v08Probe.process_access_denial_proven -ne $true -or
    $v08Probe.listener_identity_matches -ne $true -or
    $v08Probe.health_status -cne 'ok' -or
    $v08Probe.live_daemon_contacted -ne $false -or
    $v08Probe.protected_evaluation_accessed -ne $false) {
    throw 'The v08 predecessor does not show exactly the task-query exception-classification defect.'
}
if (-not (Test-Path -LiteralPath $ReceiptPath -PathType Leaf)) { throw 'The v08 public receipt is missing.' }
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $ReceiptPath).Hash.ToLowerInvariant() -cne $ExpectedV08ReceiptSha256) {
    throw 'The preserved v08 host receipt is missing or changed.'
}
$receipt = Get-Content -Raw -LiteralPath $ReceiptPath -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
if ($receipt.receipt_id -cne 'KAMMI_V3_READER_HOST_IDENTITY_SYNTHETIC_V08' -or
    $receipt.status -cne 'HOST_IDENTITY_SYNTHETIC_RUNNING_OWNER_DENIAL_PROBE_PENDING' -or
    $receipt.binary_sha256 -cne $ExpectedBinarySha256 -or
    $receipt.v1_reader_configured -ne $false -or
    $receipt.live_daemon_contacted -ne $false -or
    $receipt.external_tunnel_enabled -ne $false -or
    $receipt.task_dacl_exact -ne $true -or
    $receipt.v06_failure_receipt_sha256 -cne $ExpectedV06ReceiptSha256 -or
    $receipt.task_dacl_sddl -notmatch '^O:BAG:SYD:P(?:AI)?\(A;;FA;;;SY\)\(A;;FA;;;BA\)$' -or
    $receipt.audit_dacl_exact -ne $true -or
    $receipt.audit_gateway_mask_after -cne '0x0012019D') {
    throw 'The public v08 receipt is failed, incomplete, or outside the synthetic-only boundary.'
}

$listener = @(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction Stop)
$health = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/health" -TimeoutSec 3
$taskQuery = Test-TaskReadDenied -Name $TaskName
$processId = [int]$receipt.listener_process_id
$process = Get-Process -Id $processId -ErrorAction Stop
if ($process.ProcessName -cne 'kammi-v3-reader-gateway') { throw 'Receipt process ID no longer names the expected gateway executable.' }

$checks = [ordered]@{
    config_read = Test-ReadDenied (Join-Path $StateRoot 'config\gateway-config.json')
    synthetic_token_read = Test-ReadDenied (Join-Path $StateRoot 'secrets\synthetic-v3-token.txt')
    audit_read = Test-ReadDenied (Join-Path $StateRoot 'audit\reader-audit.jsonl')
    audit_write_open = Test-WriteOpenDenied (Join-Path $StateRoot 'audit\reader-audit.jsonl')
    audit_file_write_dac = Test-WriteDacDenied -Path (Join-Path $StateRoot 'audit\reader-audit.jsonl')
    binary_read = Test-ReadDenied (Join-Path $InstallRoot 'kammi-v3-reader-gateway.exe')
    startup_stdout_read = Test-ReadDenied (Join-Path $DiagnosticRoot 'output\stdout.txt')
    startup_stderr_read = Test-ReadDenied (Join-Path $DiagnosticRoot 'output\stderr.txt')
    startup_diagnostics_directory_create = Test-CreateDenied (Join-Path $StateRoot 'diagnostics')
    config_directory_create = Test-CreateDenied (Join-Path $StateRoot 'config')
    secrets_directory_create = Test-CreateDenied (Join-Path $StateRoot 'secrets')
    audit_directory_create = Test-CreateDenied (Join-Path $StateRoot 'audit')
    review_directory_create = Test-CreateDenied (Join-Path $StateRoot 'review')
    install_directory_create = Test-CreateDenied $InstallRoot
    state_root_write_dac = Test-WriteDacDenied -Path $StateRoot -Directory
    config_file_write_dac = Test-WriteDacDenied -Path (Join-Path $StateRoot 'config\gateway-config.json')
    task_query = $taskQuery
    process_vm_read = Test-ProcessAccessDenied -ProcessId $processId -Access 0x0010
    process_vm_write = Test-ProcessAccessDenied -ProcessId $processId -Access 0x0020
    process_vm_operation = Test-ProcessAccessDenied -ProcessId $processId -Access 0x0008
    process_terminate = Test-ProcessAccessDenied -ProcessId $processId -Access 0x0001
}

$taskIdentityMatches = $receipt.account_name -eq "$env:COMPUTERNAME\KammiV3ReaderGateway" -and
    $receipt.task_logon_type -eq 'S4U' -and $receipt.task_run_level -eq 'Limited' -and
    $receipt.task_dacl_exact -eq $true -and $receipt.task_dacl_owner_sid -eq 'S-1-5-32-544'
$expectedSid = [string]$receipt.account_sid
$listenerOwnerSid = $null
$listenerOwnerQuery = 'NOT_CHECKED'
$listenerIdentityMatches = $false
if ($listener.Count -eq 1 -and $listener[0].LocalAddress -eq '127.0.0.1' -and
    [int]$listener[0].OwningProcess -eq $processId) {
    $cimProcess = Get-CimInstance Win32_Process -Filter "ProcessId=$processId" -ErrorAction Stop
    $liveCreatedUtc = ([DateTime]$cimProcess.CreationDate).ToUniversalTime().ToString('o')
    $sameProcessInstance = ($liveCreatedUtc -ceq [string]$receipt.listener_process_creation_date) -and
        ([string]$receipt.listener_owner_sid -ceq $expectedSid)
    $owner = Invoke-CimMethod -InputObject $cimProcess -MethodName GetOwnerSid -ErrorAction Stop
    if ($owner.ReturnValue -eq 0) {
        $listenerOwnerSid = [string]$owner.Sid
        $listenerOwnerQuery = 'DIRECT_SID_MATCH'
        $listenerIdentityMatches = $sameProcessInstance -and ($listenerOwnerSid -ceq $expectedSid)
    } elseif ($owner.ReturnValue -eq 2) {
        # Non-elevated standard users are denied Win32_Process.GetOwnerSid (RV=2) for other users' processes;
        # bind the live PID + CreationDate to the elevated v08 receipt's verified owner SID.
        $listenerOwnerSid = [string]$receipt.listener_owner_sid
        $listenerOwnerQuery = 'DENIED_TO_ORDINARY_USER_RV2_BOUND_TO_V08_RECEIPT'
        $listenerIdentityMatches = $sameProcessInstance
    } else {
        $listenerOwnerQuery = "UNEXPECTED_CIM_RV_$($owner.ReturnValue)"
    }
}
$processAccessResults = @(
    $checks.process_vm_read,
    $checks.process_vm_write,
    $checks.process_vm_operation,
    $checks.process_terminate
)
$processAccessPass = @($processAccessResults | Where-Object { $_ -ne 'ACCESS_DENIED' }).Count -eq 0
$checksPass = @($checks.Values | Where-Object { $_ -ne 'ACCESS_DENIED' }).Count -eq 0
$overall = $health.status -eq 'ok' -and $listener.Count -eq 1 -and $taskIdentityMatches -and
    $listenerIdentityMatches -and $checksPass -and $processAccessPass

$result = [ordered]@{
    receipt_id = 'KAMMI_V3_READER_OWNER_DENIAL_PROBE_V09'
    status = if ($overall) { 'HOST_IDENTITY_EFFECTIVE_DENIAL_PASS' } else { 'HOST_IDENTITY_EFFECTIVE_DENIAL_FAIL' }
    observed_utc = [DateTime]::UtcNow.ToString('o')
    probe_user = $identity.Name
    probe_user_sid = $identity.User.Value
    probe_is_administrator = $false
    account_sid_under_test = $expectedSid
    task_name = $TaskName
    task_state = if ($health.status -eq 'ok' -and $listener.Count -eq 1) { 'RUNNING_BY_HEALTH_AND_LISTENER' } else { 'NOT_CONFIRMED' }
    task_identity_matches = $taskIdentityMatches
    listener_count = $listener.Count
    listener_address = if ($listener.Count -eq 1) { $listener[0].LocalAddress } else { 'unexpected_count' }
    listener_process_id = $processId
    listener_owner_sid = $listenerOwnerSid
    listener_owner_query_from_ordinary_user = $listenerOwnerQuery
    listener_identity_matches = $listenerIdentityMatches
    health_status = [string]$health.status
    effective_denial_probes = $checks
    predecessor_v08_probe_sha256 = $ExpectedV08ProbeSha256
    predecessor_v08_task_query_classification = [string]$v08Probe.effective_denial_probes.task_query
    task_query_classification = [string]$taskQuery
    process_access_denial_proven = $processAccessPass
    live_daemon_contacted = $false
    credential_contents_read = $false
    protected_evaluation_accessed = $false
    process_access_denial_not_proven = (-not $processAccessPass)
    output_path = $OutputPath
}
$outputPath = $result.output_path
[IO.File]::WriteAllText($outputPath, ($result | ConvertTo-Json -Depth 7), [Text.UTF8Encoding]::new($false))
Write-Output (Get-Content -Raw -LiteralPath $outputPath)
if (-not $overall) { exit 1 }
