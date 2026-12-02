#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ExpectedDaemonSid = 'S-1-5-21-1437352242-3184704396-2143392977-1013'
$TaskName = 'KammiV3LocalGraphDaemon'
$ReceiptPath = Join-Path $env:TEMP 'kammi-v3-host-denial-probe-v01.json'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run Test-KammiV3HostDenial-v01.ps1 from ordinary, non-elevated shuga PowerShell.'
}

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class KammiV3ProcProbe {
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr OpenProcess(uint desiredAccess, bool inheritHandle, int processId);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool CloseHandle(IntPtr handle);

    public static string TestOpen(int pid, uint access) {
        IntPtr h = OpenProcess(access, false, pid);
        if (h == IntPtr.Zero) {
            int err = Marshal.GetLastWin32Error();
            return err == 5 ? "ACCESS_DENIED" : ("ERR_" + err);
        }
        CloseHandle(h);
        return "OPEN_ALLOWED";
    }
}
"@

function Test-FileReadDenied {
    param([Parameter(Mandatory)][string]$Path)
    try {
        $null = [IO.File]::ReadAllText($Path)
        return 'READ_ALLOWED'
    } catch [System.UnauthorizedAccessException] {
        return 'ACCESS_DENIED'
    } catch {
        return "ERR_$($_.Exception.GetType().Name)"
    }
}

$listeners = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen -ErrorAction Stop)
if ($listeners.Count -ne 1) { throw 'Expected one listener on 127.0.0.1:4193.' }
$daemonPid = [int]$listeners[0].OwningProcess

$probes = [ordered]@{
    tokens_json_read = Test-FileReadDenied -Path 'C:\ProgramData\KammiV3\server\tokens.json'
    launcher_read = Test-FileReadDenied -Path 'C:\ProgramData\KammiV3\Run-KammiV3.ps1'
    process_vm_read = [KammiV3ProcProbe]::TestOpen($daemonPid, 0x0010)
    process_vm_write = [KammiV3ProcProbe]::TestOpen($daemonPid, 0x0020)
    process_vm_operation = [KammiV3ProcProbe]::TestOpen($daemonPid, 0x0008)
    process_terminate = [KammiV3ProcProbe]::TestOpen($daemonPid, 0x0001)
    user_lacks_worker_env = if ([string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable('KAMMI_V3_WORKER_TOKEN'))) { 'ABSENT' } else { 'PRESENT' }
    user_lacks_custody_env = if ([string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable('KAMMI_V3_CUSTODY_TOKEN'))) { 'ABSENT' } else { 'PRESENT' }
}

$allPass = (
    $probes.tokens_json_read -ceq 'ACCESS_DENIED' -and
    $probes.launcher_read -ceq 'ACCESS_DENIED' -and
    $probes.process_vm_read -ceq 'ACCESS_DENIED' -and
    $probes.process_vm_write -ceq 'ACCESS_DENIED' -and
    $probes.process_vm_operation -ceq 'ACCESS_DENIED' -and
    $probes.process_terminate -ceq 'ACCESS_DENIED' -and
    $probes.user_lacks_worker_env -ceq 'ABSENT' -and
    $probes.user_lacks_custody_env -ceq 'ABSENT'
)

$out = [ordered]@{
    schema = 'kammi.v3.host_denial_probe.v1'
    status = if ($allPass) { 'KAMMI_V3_HOST_DENIAL_PASS' } else { 'KAMMI_V3_HOST_DENIAL_FAIL' }
    observed_utc = [DateTime]::UtcNow.ToString('o')
    probe_user = $identity.Name
    probe_sid = $identity.User.Value
    daemon_pid = $daemonPid
    expected_worker_sid = $ExpectedDaemonSid
    task_name = $TaskName
    probes = $probes
}
$json = $out | ConvertTo-Json -Depth 8
[IO.File]::WriteAllText($ReceiptPath, $json, [Text.UTF8Encoding]::new($false))
Write-Output $json
if (-not $allPass) { exit 1 }
