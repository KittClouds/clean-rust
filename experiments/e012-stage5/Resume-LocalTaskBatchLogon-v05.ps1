#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = 'C:\ProgramData\Kammi-E012-Stage5-Local-v01'
$review = Join-Path $root 'review'
$previous = Join-Path $review 'setup-receipt-v04.json'
$receipt = Join-Path $review 'setup-receipt-v05.json'
$prior = Get-Content -Raw -LiteralPath $previous | ConvertFrom-Json
if ($prior.stage -ne 'SYNTHETIC_AUTHOR_PROBE' -or @($prior.scheduler_events | Where-Object result_code -eq '2147943785').Count -ne 1 -or
    $prior.protected_input_delivered -or (Test-Path -LiteralPath $receipt)) { throw 'Unexpected recovery identity.' }

$logName = 'Microsoft-Windows-TaskScheduler/Operational'
$log = [System.Diagnostics.Eventing.Reader.EventLogConfiguration]::new($logName)
$wasEnabled = $log.IsEnabled
$service = New-Object -ComObject 'Schedule.Service'
$service.Connect()
$folder = $service.GetFolder('\')
$worker = $folder.GetTask('E012-Stage5-Local-Synthetic-v03')
$probe = $folder.GetTask('E012-Stage5-Local-AuthorProbe-v03')
$workerAccount = Get-LocalUser -Name 'E012Stage5Worker'
$probeAccount = Get-LocalUser -Name 'E012Stage5AuthProbe'
$report = [ordered]@{
    status = 'SYNTHETIC_SETUP_INCOMPLETE'; stage = 'VERIFY_SYNTHETIC_TASKS'
    parent_receipt_sha256 = (Get-FileHash -LiteralPath $previous).Hash
    protected_input_delivered = $false; stage5_executed = $false
}

function Get-TaskEvents($Name, $Since) {
    $events = Get-WinEvent -FilterHashtable @{LogName=$logName; StartTime=$Since} -ErrorAction SilentlyContinue
    foreach ($event in $events) {
        $xml = [xml]$event.ToXml()
        $fields = @{}
        foreach ($field in $xml.SelectNodes('//*[local-name()="EventData"]/*[local-name()="Data"]')) {
            $fields[$field.GetAttribute('Name')] = $field.InnerText
        }
        if ($fields['TaskName'] -eq "\$Name") {
            [ordered]@{ id=$event.Id; result_code=$fields['ResultCode']; error_value=$fields['ErrorValue'] }
        }
    }
}

function Invoke-CheckedTask($Task, $Result, $Fault) {
    if (Test-Path -LiteralPath $Result) { throw 'Synthetic result already exists.' }
    $start = Get-Date
    Start-ScheduledTask -TaskName $Task.Name -TaskPath '\'
    $deadline = [datetime]::UtcNow.AddSeconds(35)
    do {
        Start-Sleep -Milliseconds 500
        $current = $folder.GetTask($Task.Name)
        if ($current.LastTaskResult -eq 0 -and $current.State -notin @(2,4) -and (Test-Path -LiteralPath $Result)) {
            return Get-Content -Raw -LiteralPath $Result | ConvertFrom-Json
        }
        if ((Test-Path -LiteralPath $Fault) -or (@(Get-TaskEvents $Task.Name $start | Where-Object id -in 101,103,104,203).Count -gt 0)) {
            break
        }
    } while ([datetime]::UtcNow -lt $deadline)
    $report.last_task_result = $current.LastTaskResult
    $report.task_state = $current.State
    $report.scheduler_events = @(Get-TaskEvents $Task.Name $start)
    if (Test-Path -LiteralPath $Fault) { $report.synthetic_task_error = [IO.File]::ReadAllText($Fault) }
    throw "Synthetic task did not return a successful receipt: $($Task.Name)"
}

try {
    foreach ($task in $worker,$probe) {
        $expectedDacl = if ($task.Name -eq $worker.Name) { $prior.worker_task_dacl } else { $prior.probe_task_dacl }
        if ($task.LastTaskResult -ne 267011 -or $task.Definition.Triggers.Count -ne 0 -or
            $task.Definition.Principal.RunLevel -ne 0 -or $task.Definition.Principal.LogonType -ne 1 -or
            $task.GetSecurityDescriptor(4) -ne $expectedDacl) { throw 'Synthetic task binding changed.' }
    }
    $report.stage = 'ENABLE_LAUNCH_DIAGNOSTICS'
    if (-not $wasEnabled) { $log.IsEnabled = $true; $log.SaveChanges() }
    $report.stage = 'GRANT_BATCH_LOGON_TO_SYNTHETIC_ACCOUNTS'
    $policyType = @"
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

public static class E012BatchLogon
{
    [StructLayout(LayoutKind.Sequential)]
    private struct ObjectAttributes
    {
        public uint Length;
        public IntPtr RootDirectory, ObjectName;
        public uint Attributes;
        public IntPtr SecurityDescriptor, SecurityQualityOfService;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct UnicodeString
    {
        public ushort Length, MaximumLength;
        public IntPtr Buffer;
    }

    [DllImport("advapi32.dll")]
    private static extern uint LsaOpenPolicy(IntPtr systemName, ref ObjectAttributes attributes,
        uint access, out IntPtr policy);

    [DllImport("advapi32.dll")]
    private static extern uint LsaAddAccountRights(IntPtr policy, byte[] sid,
        ref UnicodeString rights, uint count);

    [DllImport("advapi32.dll")]
    private static extern uint LsaNtStatusToWinError(uint status);

    [DllImport("advapi32.dll")]
    private static extern uint LsaClose(IntPtr policy);

    public static void Grant(byte[] sid)
    {
        var attributes = new ObjectAttributes { Length = (uint)Marshal.SizeOf(typeof(ObjectAttributes)) };
        IntPtr policy;
        uint status = LsaOpenPolicy(IntPtr.Zero, ref attributes, 0x810, out policy);
        if (status != 0)
            throw new Win32Exception((int)LsaNtStatusToWinError(status));
        const string name = "SeBatchLogonRight";
        var right = new UnicodeString {
            Length = (ushort)(name.Length * 2), MaximumLength = (ushort)((name.Length + 1) * 2),
            Buffer = Marshal.StringToHGlobalUni(name)
        };
        try
        {
            status = LsaAddAccountRights(policy, sid, ref right, 1);
            if (status != 0)
                throw new Win32Exception((int)LsaNtStatusToWinError(status));
        }
        finally
        {
            Marshal.FreeHGlobal(right.Buffer);
            LsaClose(policy);
        }
    }
}
"@
    Add-Type -TypeDefinition $policyType
    foreach ($account in $workerAccount,$probeAccount) {
        $bytes = [byte[]]::new($account.SID.BinaryLength)
        $account.SID.GetBinaryForm($bytes, 0)
        [E012BatchLogon]::Grant($bytes)
    }
    $report.batch_logon_granted = @($workerAccount.Name,$probeAccount.Name)
    $report.worker_task_dacl = $worker.GetSecurityDescriptor(4)
    $report.probe_task_dacl = $probe.GetSecurityDescriptor(4)
    $report.stage = 'SYNTHETIC_AUTHOR_PROBE'
    $report.author_probe = Invoke-CheckedTask $probe (Join-Path $root 'probe\author-v03.json') (Join-Path $root 'probe\failure-v03.txt')
    if (-not $report.author_probe.pass) { throw 'Synthetic author access probe failed.' }
    $report.stage = 'SYNTHETIC_WORKER_SMOKE'
    $report.worker_smoke = Invoke-CheckedTask $worker (Join-Path $root 'results\worker-v03.json') (Join-Path $root 'results\failure-v03.txt')
    $report.stage = 'COMPLETE'
    $report.status = 'SYNTHETIC_SCHEDULED_TASK_PASS'
} catch {
    $report.error = $_.Exception.Message
    $report.line = $_.InvocationInfo.ScriptLineNumber
    throw
} finally {
    try { if (-not $wasEnabled) { $log.IsEnabled = $false; $log.SaveChanges() } }
    finally {
        $report.utc = [datetime]::UtcNow.ToString('o')
        $file = [IO.File]::Open($receipt, 'CreateNew', 'Write', 'None')
        try {
            $bytes = [Text.Encoding]::UTF8.GetBytes(($report | ConvertTo-Json -Depth 7) + "`n")
            $file.Write($bytes, 0, $bytes.Length)
        } finally { $file.Dispose(); $log.Dispose() }
    }
}
