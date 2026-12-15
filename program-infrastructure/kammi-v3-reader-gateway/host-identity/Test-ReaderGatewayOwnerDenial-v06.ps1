[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$StateRoot = 'C:\ProgramData\KammiV3ReaderGateway-v01'
$InstallRoot = 'C:\Program Files\KammiV3ReaderGateway-v01'
$TaskName = 'KammiV3ReaderGateway-Synthetic-v01'
$Port = 4194
$ExpectedBinarySha256 = '44a11454be197b60c34c92558bbce89d09628a5628eb36f6f90584f370fd9208'
$ReceiptPath = Join-Path $StateRoot 'review\host-identity-install-receipt-v06.json'
$PriorFailureReceiptSha256 = 'fa8f014e2ada1c8e17a5857296e7ed365fb8a4b4a56fc58556a9d73ee3a91405'

$nativeSource = @'
using System;
using System.Runtime.InteropServices;

public static class KammiOwnerDenialNativeV06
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
    return [KammiOwnerDenialNativeV06]::ProbeCreateFile($Directory, $leaf)
}

function Test-WriteDacDenied {
    param([Parameter(Mandatory)][string]$Path, [switch]$Directory)
    $errorCode = [KammiOwnerDenialNativeV06]::ProbeWriteDac($Path, [bool]$Directory)
    if ($errorCode -eq 5) { return 'ACCESS_DENIED' }
    if ($errorCode -eq 0) { return 'UNEXPECTEDLY_ALLOWED' }
    return "INCONCLUSIVE_WIN32_$errorCode"
}

function Test-ProcessAccessDenied {
    param([int]$ProcessId, [uint32]$Access)
    $errorCode = [KammiOwnerDenialNativeV06]::ProbeProcessAccess($ProcessId, $Access)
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
    } catch {
        return "UNEXPECTED_$($_.Exception.GetType().Name)"
    }
}

if (-not ('KammiOwnerDenialNativeV06' -as [type])) {
    Add-Type -TypeDefinition $nativeSource -Language CSharp
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this probe in ordinary, non-elevated shuga PowerShell.'
}
if (-not (Test-Path -LiteralPath $ReceiptPath -PathType Leaf)) { throw 'The v06 public receipt is missing.' }
$receipt = Get-Content -Raw -LiteralPath $ReceiptPath -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
if ($receipt.receipt_id -cne 'KAMMI_V3_READER_HOST_IDENTITY_SYNTHETIC_V06' -or
    $receipt.status -cne 'HOST_IDENTITY_SYNTHETIC_RUNNING_OWNER_DENIAL_PROBE_PENDING' -or
    $receipt.binary_sha256 -cne $ExpectedBinarySha256 -or
    $receipt.v1_reader_configured -ne $false -or
    $receipt.live_daemon_contacted -ne $false -or
    $receipt.external_tunnel_enabled -ne $false -or
    $receipt.task_dacl_exact -ne $true -or
    $receipt.v04_failure_receipt_sha256 -cne $PriorFailureReceiptSha256 -or
    $receipt.task_dacl_owner_sid -cne 'S-1-5-32-544' -or
    $receipt.system_owner_verified_for_all_staged_paths -ne $true) {
    throw 'The public v06 receipt is failed, incomplete, or outside the synthetic-only boundary.'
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
    binary_read = Test-ReadDenied (Join-Path $InstallRoot 'kammi-v3-reader-gateway.exe')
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
$listenerIdentityMatches = $false
if ($listener.Count -eq 1 -and $listener[0].LocalAddress -eq '127.0.0.1' -and
    [int]$listener[0].OwningProcess -eq $processId) {
    $owner = (Get-CimInstance Win32_Process -Filter "ProcessId=$processId" -ErrorAction Stop).GetOwnerSid()
    if ($owner.ReturnValue -eq 0) {
        $listenerOwnerSid = $owner.Sid
        $listenerIdentityMatches = $owner.Sid -eq $expectedSid
    }
}
$checksPass = @($checks.Values | Where-Object { $_ -ne 'ACCESS_DENIED' }).Count -eq 0
$processAccessResults = @(
    $checks.process_vm_read,
    $checks.process_vm_write,
    $checks.process_vm_operation,
    $checks.process_terminate
)
$processAccessFailure = @($processAccessResults | Where-Object { $_ -ne 'ACCESS_DENIED' }).Count -gt 0
$overall = $health.status -eq 'ok' -and $listener.Count -eq 1 -and $taskIdentityMatches -and
    $listenerIdentityMatches -and $checksPass

$result = [ordered]@{
    receipt_id = 'KAMMI_V3_READER_OWNER_DENIAL_PROBE_V06'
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
    listener_identity_matches = $listenerIdentityMatches
    health_status = [string]$health.status
    effective_denial_probes = $checks
    live_daemon_contacted = $false
    credential_contents_read = $false
    protected_evaluation_accessed = $false
    process_access_denial_not_proven = $processAccessFailure
    output_path = (Join-Path $env:TEMP 'kammi-v3-reader-gateway-owner-denial-v06.json')
}
$outputPath = $result.output_path
if (Test-Path -LiteralPath $outputPath) { throw 'Probe output already exists; preserving it and refusing overwrite.' }
[IO.File]::WriteAllText($outputPath, ($result | ConvertTo-Json -Depth 7), [Text.UTF8Encoding]::new($false))
Write-Output (Get-Content -Raw -LiteralPath $outputPath)
if (-not $overall) { exit 1 }
