#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ExpectedGatewaySid = 'S-1-5-21-1437352242-3184704396-2143392977-1014'
$ExpectedBinarySha256 = '0b4f534f87d8f4c6602f0bf935c2d1db5c701c5087b870efa7b91861d2cf6b75'
$BinaryPath = 'C:\Program Files\KammiV3ReaderGateway-v01\kammi-v3-reader-gateway.exe'
$StateRoot = 'C:\ProgramData\KammiV3ReaderGateway-v01'
$OutputPath = Join-Path $env:TEMP 'kammi-v3-reader-gateway-owner-denial-v10.json'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run Test-ReaderGatewayOwnerDenial-v10.ps1 from ordinary, non-elevated shuga PowerShell.'
}

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class KammiGatewayDenialV10
{
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr OpenProcess(uint desiredAccess, bool inheritHandle, int processId);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool CloseHandle(IntPtr handle);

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

function Test-ReadDenied([string]$Path) {
    try { $null = [IO.File]::ReadAllText($Path); return 'READ_ALLOWED' }
    catch [UnauthorizedAccessException] { return 'ACCESS_DENIED' }
    catch { return "ERR_$($_.Exception.GetType().Name)" }
}

$receipt = Get-Content -Raw -LiteralPath (Join-Path $StateRoot 'review\v3only-cutover-receipt-v10.json') -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
$listener = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4194 -State Listen -ErrorAction Stop)
if ($listener.Count -ne 1) { throw 'Expected one listener on 127.0.0.1:4194.' }
$gwPid = [int]$listener[0].OwningProcess
$health = Invoke-RestMethod -Uri 'http://127.0.0.1:4194/health' -TimeoutSec 3

$probes = [ordered]@{
    binary_read_denied = Test-ReadDenied $BinaryPath
    config_read_denied = Test-ReadDenied (Join-Path $StateRoot 'config\gateway-config.json')
    v3_reader_secret_denied = Test-ReadDenied (Join-Path $StateRoot 'secrets\v3-reader-token.txt')
    operator_secret_denied = Test-ReadDenied (Join-Path $StateRoot 'secrets\client-v3only-operator.secret')
    job_launcher_denied = Test-ReadDenied (Join-Path $StateRoot 'Run-ReaderGatewayJob-v01.ps1')
    audit_log_denied = Test-ReadDenied (Join-Path $StateRoot 'audit\reader-audit-v3only.jsonl')
    process_vm_read = [KammiGatewayDenialV10]::TestOpen($gwPid, 0x0010)
    process_vm_write = [KammiGatewayDenialV10]::TestOpen($gwPid, 0x0020)
    process_vm_operation = [KammiGatewayDenialV10]::TestOpen($gwPid, 0x0008)
    process_terminate = [KammiGatewayDenialV10]::TestOpen($gwPid, 0x0001)
}
$allPass = ($probes.Values | Where-Object { $_ -cne 'ACCESS_DENIED' }).Count -eq 0

$result = [ordered]@{
    schema = 'kammi.v3.reader_owner_denial_probe.v10'
    status = if ($allPass -and $health.status -ceq 'ok') { 'HOST_IDENTITY_V3ONLY_DENIAL_PASS' } else { 'HOST_IDENTITY_V3ONLY_DENIAL_FAIL' }
    observed_utc = [DateTime]::UtcNow.ToString('o')
    probe_user = $identity.Name
    gateway_pid = $gwPid
    expected_sid = $ExpectedGatewaySid
    receipt_binary_sha256 = [string]$receipt.binary_sha256
    expected_binary_sha256 = $ExpectedBinarySha256
    probes = $probes
}
$json = $result | ConvertTo-Json -Depth 6
[IO.File]::WriteAllText($OutputPath, $json, [Text.UTF8Encoding]::new($false))
Write-Output $json
if (-not $allPass) { exit 1 }
