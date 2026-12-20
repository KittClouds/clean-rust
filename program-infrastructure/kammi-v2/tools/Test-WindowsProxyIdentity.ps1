#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$CandidateSha256
)

$ErrorActionPreference = 'Stop'
$accountName = 'KammiV25Proxy'
$root = Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Kammi-V25-ProxyIdentity-v08'
$priorSid = 'S-1-5-21-1437352242-3184704396-2143392977-1012'
$taskName = 'Kammi-V25-ProxyIdentity-v08'
$sourceExe = 'D:\cargo-targets\kammi-v2\debug\kammi-v2.exe'
$expectedHash = $CandidateSha256.ToUpperInvariant()
$systemSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$adminSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$usersSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-545')
$utf8 = [Text.UTF8Encoding]::new($false)

function New-FixtureDirectory {
    param([string]$Path, [Security.Principal.SecurityIdentifier]$AdditionalSid,
        [Security.AccessControl.FileSystemRights]$AdditionalRights)

    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetAccessRuleProtection($true, $false)
    $acl.SetOwner($adminSid)
    foreach ($sid in @($systemSid, $adminSid)) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $sid, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    }
    if ($null -ne $AdditionalSid) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $AdditionalSid, $AdditionalRights, 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    }
    [void][IO.Directory]::CreateDirectory($Path, $acl)
}

function Write-NewFile {
    param([string]$Path, [byte[]]$Bytes)
    $file = [IO.File]::Open($Path, 'CreateNew', 'Write', 'None')
    try { $file.Write($Bytes, 0, $Bytes.Length) } finally { $file.Dispose() }
}

function Write-Receipt {
    param([string]$Name, $Value)
    $json = $Value | ConvertTo-Json -Depth 5
    Write-NewFile (Join-Path $review $Name) ($utf8.GetBytes($json))
}

function Invoke-FixtureRequest {
    param([Uri]$Uri, [string]$Body, [string]$Bearer)
    $request = [Net.HttpWebRequest]::CreateHttp($Uri)
    $request.Proxy = $null
    $request.Method = 'POST'
    $request.Timeout = 3000
    $request.ReadWriteTimeout = 3000
    $request.ContentType = 'application/json'
    if ($Bearer) { $request.Headers['Authorization'] = 'Bearer ' + $Bearer }
    $bytes = $utf8.GetBytes($Body)
    $request.ContentLength = $bytes.Length
    $stream = $request.GetRequestStream()
    try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
    try {
        $response = $request.GetResponse()
    } catch [Net.WebException] {
        $response = $_.Exception.Response
        if ($null -eq $response) { throw }
    }
    try { [int]$response.StatusCode } finally { $response.Dispose() }
}

function Set-FixtureBatchLogon {
    param([Security.Principal.SecurityIdentifier]$Sid, [bool]$Enabled)
    if (-not ('KammiFixtureBatchLogon' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

public static class KammiFixtureBatchLogon {
    [StructLayout(LayoutKind.Sequential)]
    private struct ObjectAttributes {
        public uint Length;
        public IntPtr RootDirectory, ObjectName;
        public uint Attributes;
        public IntPtr SecurityDescriptor, SecurityQualityOfService;
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct UnicodeString {
        public ushort Length, MaximumLength;
        public IntPtr Buffer;
    }
    [DllImport("advapi32.dll")]
    private static extern uint LsaOpenPolicy(IntPtr system, ref ObjectAttributes attributes, uint access, out IntPtr policy);
    [DllImport("advapi32.dll")]
    private static extern uint LsaAddAccountRights(IntPtr policy, byte[] sid, ref UnicodeString right, uint count);
    [DllImport("advapi32.dll")]
    private static extern uint LsaRemoveAccountRights(IntPtr policy, byte[] sid, byte all, ref UnicodeString right, uint count);
    [DllImport("advapi32.dll")]
    private static extern uint LsaNtStatusToWinError(uint status);
    [DllImport("advapi32.dll")]
    private static extern uint LsaClose(IntPtr policy);
    public static void Set(byte[] sid, bool enabled) {
        var attributes = new ObjectAttributes { Length = (uint)Marshal.SizeOf(typeof(ObjectAttributes)) };
        IntPtr policy;
        uint status = LsaOpenPolicy(IntPtr.Zero, ref attributes, 0x810, out policy);
        if (status != 0) throw new Win32Exception((int)LsaNtStatusToWinError(status));
        const string name = "SeBatchLogonRight";
        var right = new UnicodeString {
            Length = (ushort)(name.Length * 2), MaximumLength = (ushort)((name.Length + 1) * 2),
            Buffer = Marshal.StringToHGlobalUni(name)
        };
        try {
            status = enabled ? LsaAddAccountRights(policy, sid, ref right, 1)
                             : LsaRemoveAccountRights(policy, sid, 0, ref right, 1);
            if (status != 0) throw new Win32Exception((int)LsaNtStatusToWinError(status));
        } finally {
            Marshal.FreeHGlobal(right.Buffer);
            LsaClose(policy);
        }
    }
}
'@
    }
    $sidBytes = [byte[]]::new($Sid.BinaryLength)
    $Sid.GetBinaryForm($sidBytes, 0)
    [KammiFixtureBatchLogon]::Set($sidBytes, $Enabled)
}

Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Principal;

public static class KammiFixtureWriter {
    private const uint DaclInformation = 4;
    [DllImport("kernel32.dll")]
    private static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetProcessTimes(IntPtr handle, out long creation, out long exit, out long kernel, out long user);
    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool GetKernelObjectSecurity(IntPtr handle, uint info, byte[] descriptor, int size, out int needed);
    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool SetKernelObjectSecurity(IntPtr handle, uint info, byte[] descriptor);

    public static long CreationTime() {
        long creation, exit, kernel, user;
        if (!GetProcessTimes(GetCurrentProcess(), out creation, out exit, out kernel, out user))
            throw new Win32Exception(Marshal.GetLastWin32Error());
        return creation;
    }

    public static byte[] GrantQuery(string sid) {
        IntPtr process = GetCurrentProcess();
        int size;
        GetKernelObjectSecurity(process, DaclInformation, null, 0, out size);
        if (size <= 0) throw new Win32Exception(Marshal.GetLastWin32Error());
        var original = new byte[size];
        if (!GetKernelObjectSecurity(process, DaclInformation, original, original.Length, out size))
            throw new Win32Exception(Marshal.GetLastWin32Error());
        var updated = new RawSecurityDescriptor(original, 0);
        var dacl = updated.DiscretionaryAcl;
        if (dacl == null) throw new InvalidOperationException("Fixture writer has a null DACL.");
        int position = 0;
        while (position < dacl.Count && (dacl[position].AceFlags & AceFlags.Inherited) == 0) position++;
        dacl.InsertAce(position, new CommonAce(AceFlags.None, AceQualifier.AccessAllowed, 0x1000,
            new SecurityIdentifier(sid), false, null));
        var bytes = new byte[updated.BinaryLength];
        updated.GetBinaryForm(bytes, 0);
        Restore(bytes);
        return original;
    }

    public static void Restore(byte[] descriptor) {
        if (!SetKernelObjectSecurity(GetCurrentProcess(), DaclInformation, descriptor))
            throw new Win32Exception(Marshal.GetLastWin32Error());
    }
}
'@

if (Test-Path -LiteralPath $root) {
    throw 'The fixture directory already exists.'
}
if ((Get-Item -LiteralPath (Split-Path $root -Parent) -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
    throw 'The fixture parent is a reparse point.'
}
$imageBytes = [IO.File]::ReadAllBytes($sourceExe)
$hash = [Security.Cryptography.SHA256]::Create()
try { $actualHash = [BitConverter]::ToString($hash.ComputeHash($imageBytes)).Replace('-', '') }
finally { $hash.Dispose() }
if ($actualHash -cne $expectedHash) { throw 'The candidate executable differs from the handoff binary.' }

New-FixtureDirectory $root
$review = Join-Path $root 'review'
New-FixtureDirectory $review $usersSid ReadAndExecute
$report = [ordered]@{
    schema = 'kammi.v25.windows-proxy-identity-fixture.v1'
    status = 'FAILED'
    account = $accountName
    sid = $null
    binary_sha256 = $actualHash.ToLowerInvariant()
    phase = 'enable_fixture_account'
    failure_type = $null
    failure_hresult = $null
    process_exited = $false
    task_removed = $false
    batch_logon_removed = $false
    writer_acl_restored = $false
    account_disabled = $false
}
$fixtureUser = Get-LocalUser -Name $accountName
if ($fixtureUser.SID.Value -cne $priorSid -or $fixtureUser.Enabled -or
    $fixtureUser.Description -cne 'Kammi v2.5 proxy synthetic fixture') {
    throw 'The prior disabled synthetic identity did not match.'
}
$userEnabled = $false
$batchLogon = $false
$task = $null
$taskFolder = $null
$proxyPid = $null
$sink = $null
$password = $null
$writerDacl = $null
try {
    $password = ConvertTo-SecureString ('Aa7!' + [Guid]::NewGuid().ToString('N') + [Guid]::NewGuid().ToString('N')) -AsPlainText -Force
    $report.sid = $fixtureUser.SID.Value
    if (Get-LocalGroupMember -SID $adminSid | Where-Object SID -EQ $fixtureUser.SID) {
        throw 'The proxy account is in Administrators.'
    }
    Set-LocalUser -SID $fixtureUser.SID -Password $password
    Enable-LocalUser -SID $fixtureUser.SID
    $userEnabled = $true
    Set-FixtureBatchLogon $fixtureUser.SID $true
    $batchLogon = $true

    $report.phase = 'stage_fixture'
    $writerDacl = [KammiFixtureWriter]::GrantQuery($fixtureUser.SID.Value)
    $private = Join-Path $root 'private'
    $state = Join-Path $root 'state'
    New-FixtureDirectory $private $fixtureUser.SID ReadAndExecute
    New-FixtureDirectory $state $fixtureUser.SID Modify
    $exe = Join-Path $private 'kammi-v2.exe'
    Write-NewFile $exe $imageBytes
    Write-NewFile (Join-Path $private 'custody-canary.txt') ($utf8.GetBytes('Synthetic fixture only.'))
    $stateFile = Join-Path $state 'proxy-state.json'

    # Give the proxy a reserved local fixture address. No live endpoint is used.
    $sink = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $sink.Start()
    $session = [Guid]::NewGuid().ToString('N')
    $bootstrap = @{
        upstream_v1_addr = $sink.LocalEndpoint.ToString()
        upstream_process = @{
            pid = $PID
            creation_filetime = [KammiFixtureWriter]::CreationTime()
        }
        custodian_token = 'synthetic-' + [Guid]::NewGuid().ToString('N')
        proxy_session_token = $session
        lab = 'synthetic-identity-fixture'
        grants = @()
        approvals = @()
        state_file = $stateFile
    } | ConvertTo-Json -Compress

    $bootstrapPath = Join-Path $private 'synthetic-bootstrap.json'
    Write-NewFile $bootstrapPath ($utf8.GetBytes($bootstrap))
    $report.phase = 'register_fixture_task'
    $runner = @'
$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
if ($identity -cne '__SID__') { exit 2 }
[IO.File]::WriteAllText('__MARKER__', 'identity_verified')
Add-Type -TypeDefinition @"
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Security.Principal;
public static class KammiFixtureToken {
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);
    [DllImport("kernel32.dll")]
    private static extern bool CloseHandle(IntPtr handle);
    public static string GetSid(IntPtr process) {
        IntPtr token;
        if (!OpenProcessToken(process, 8, out token)) throw new Win32Exception(Marshal.GetLastWin32Error());
        try { using (var identity = new WindowsIdentity(token)) return identity.User.Value; }
        finally { CloseHandle(token); }
    }
    public static int CheckWriterAccess(int pid, uint access) {
        var handle = OpenProcess(access, false, pid);
        if (handle == IntPtr.Zero) return Marshal.GetLastWin32Error();
        CloseHandle(handle);
        return 0;
    }
}
"@
$start = [Diagnostics.ProcessStartInfo]::new('__EXE__', 'authority-proxy')
$start.WorkingDirectory = '__PRIVATE__'
$start.UseShellExecute = $false
$start.CreateNoWindow = $true
$start.RedirectStandardInput = $true
$start.RedirectStandardOutput = $true
$start.RedirectStandardError = $true
$start.EnvironmentVariables.Clear()
$start.EnvironmentVariables['SYSTEMROOT'] = Split-Path ([Environment]::SystemDirectory) -Parent
$process = $null
try {
    if ([KammiFixtureToken]::CheckWriterAccess(__WRITER_PID__, 0x1000) -ne 0 -or
        [KammiFixtureToken]::CheckWriterAccess(__WRITER_PID__, 0x10) -ne 5) {
        [IO.File]::WriteAllText('__MARKER__', 'writer_query_scope_mismatch')
        exit 8
    }
    $process = [Diagnostics.Process]::Start($start)
    [IO.File]::WriteAllText('__MARKER__', 'proxy_started')
    $process.StandardInput.WriteLine([IO.File]::ReadAllText('__BOOT__'))
    $process.StandardInput.Close()
    $ready = $process.StandardOutput.ReadLineAsync()
    if (-not $ready.Wait(10000)) { exit 3 }
    if (-not $ready.Result) {
        if ($process.WaitForExit(1000)) {
            [IO.File]::WriteAllText('__MARKER__', ('proxy_exit_{0}' -f $process.ExitCode))
        }
        exit 7
    }
    $readyInfo = $ready.Result | ConvertFrom-Json
    if ($readyInfo.pid -ne $process.Id) { exit 5 }
    $observedSid = [KammiFixtureToken]::GetSid($process.Handle)
    if ($observedSid -cne $identity) { exit 6 }
    $readyInfo | Add-Member -NotePropertyName owner_sid -NotePropertyValue $observedSid
    [IO.File]::WriteAllText('__READY__', ($readyInfo | ConvertTo-Json -Compress))
    $end = [DateTime]::UtcNow.AddSeconds(50)
    while (-not $process.WaitForExit(250) -and [DateTime]::UtcNow -lt $end -and -not [IO.File]::Exists('__STOP__')) {}
} catch {
    [IO.File]::WriteAllText('__MARKER__', ('runner_error_0x{0:X8}' -f $_.Exception.HResult))
    exit 4
} finally {
    if ($null -ne $process) {
        if (-not $process.HasExited) { $process.Kill(); [void]$process.WaitForExit(5000) }
        $process.Dispose()
    }
}
'@
    $taskReady = Join-Path $state 'proxy-ready.json'
    $taskMarker = Join-Path $state 'phase.txt'
    $taskStop = Join-Path $private 'stop-fixture'
    $runner = $runner.Replace('__SID__', $fixtureUser.SID.Value).Replace('__EXE__', $exe).
        Replace('__PRIVATE__', $private).Replace('__BOOT__', $bootstrapPath).Replace('__READY__', $taskReady).
        Replace('__MARKER__', $taskMarker).Replace('__STOP__', $taskStop).Replace('__WRITER_PID__', [string]$PID)
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($runner))
    $scheduler = New-Object -ComObject 'Schedule.Service'
    $scheduler.Connect()
    $taskFolder = $scheduler.GetFolder('\')
    $definition = $scheduler.NewTask(0)
    $definition.RegistrationInfo.Description = 'One-shot synthetic Kammi v2.5 proxy identity check.'
    $definition.Settings.ExecutionTimeLimit = 'PT90S'
    $definition.Settings.DisallowStartIfOnBatteries = $false
    $definition.Settings.StopIfGoingOnBatteries = $false
    $definition.Settings.AllowDemandStart = $true
    $taskUser = [Environment]::MachineName + '\' + $accountName
    $definition.Principal.UserId = $taskUser
    $definition.Principal.RunLevel = 0
    $definition.Principal.LogonType = 1
    $action = $definition.Actions.Create(0)
    $action.Path = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $action.WorkingDirectory = [Environment]::SystemDirectory
    $action.Arguments = '-NoProfile -NonInteractive -EncodedCommand ' + $encoded
    $temporaryCredential = [Management.Automation.PSCredential]::new($taskUser, $password)
    $task = $taskFolder.RegisterTaskDefinition($taskName, $definition, 18, $taskUser,
        $temporaryCredential.GetNetworkCredential().Password, 1,
        "D:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;$priorSid)")
    $temporaryCredential = $null
    $report.phase = 'launch_proxy'
    Start-ScheduledTask -TaskName $taskName -TaskPath '\'
    $deadline = [DateTime]::UtcNow.AddSeconds(15)
    do {
        Start-Sleep -Milliseconds 200
        $ready = if (Test-Path -LiteralPath $taskReady) {
            try { Get-Content -LiteralPath $taskReady -Raw | ConvertFrom-Json } catch { $null }
        }
    } until ($null -ne $ready -or [DateTime]::UtcNow -ge $deadline)
    if ($null -eq $ready -or -not $ready.ready -or -not $ready.process_dacl_hardened -or
        $ready.pid -isnot [ValueType] -or
        $ready.addr -notmatch '^127\.0\.0\.1:[1-9][0-9]{0,4}$') {
        throw 'The proxy did not report the expected local listener.'
    }
    if ($ready.owner_sid -cne $fixtureUser.SID.Value) { throw 'The running proxy owner SID did not match.' }
    $proxyPid = [int]$ready.pid
    $report.process_owner_sid = $ready.owner_sid
    $report.process_dacl_hardened = $ready.process_dacl_hardened
    $report.phase = 'exercise_private_state'
    $uri = 'http://' + $ready.addr + '/proxy/v1/fences/advance'
    if ((Invoke-FixtureRequest $uri '{}') -ne 401) { throw 'The unauthenticated request did not return 401.' }
    $body = '{"fence_scope":"synthetic-identity","fencing_token":1}'
    if ((Invoke-FixtureRequest $uri $body $session) -ne 200) { throw 'The fixture request did not return 200.' }
    $persisted = Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json
    if ($persisted.active_fences.'synthetic-identity' -ne 1) { throw 'The proxy did not persist fixture state.' }
    $report.authenticated_fixture_state_written = $true
    $report.unauthenticated_status_code = 401
    $report.phase = 'verify_bound_upstream'
    $health = [Net.HttpWebRequest]::CreateHttp([Uri]('http://' + $ready.addr + '/proxy/v1/health'))
    $health.Proxy = $null
    $health.Headers['Authorization'] = 'Bearer ' + $session
    $accept = $sink.AcceptTcpClientAsync()
    $pendingHealth = $health.GetResponseAsync()
    try {
        if (-not $accept.Wait(5000)) { throw 'The proxy did not connect to the synthetic writer.' }
        $peer = $accept.Result
        try {
            $peer.ReceiveTimeout = 3000
            $peer.SendTimeout = 3000
            $stream = $peer.GetStream()
            $headers = [Collections.Generic.List[byte]]::new()
            while ($headers.Count -lt 2048) {
                $b = $stream.ReadByte()
                if ($b -lt 0) { break }
                $headers.Add([byte]$b)
                $n = $headers.Count
                if ($n -ge 4 -and $headers[$n - 4] -eq 13 -and $headers[$n - 3] -eq 10 -and
                    $headers[$n - 2] -eq 13 -and $headers[$n - 1] -eq 10) { break }
            }
            $lines = [Text.Encoding]::ASCII.GetString($headers.ToArray()) -split "`r`n"
            if ($lines[0] -cne 'GET /v1/status HTTP/1.1' -or
                $lines -cnotcontains ('Authorization: Bearer ' + (($bootstrap | ConvertFrom-Json).custodian_token))) {
                throw 'The verified synthetic writer did not receive the expected request.'
            }
            $body = '{"fixture":true}'
            $response = "HTTP/1.1 200 OK`r`nContent-Length: $($body.Length)`r`nConnection: close`r`n`r`n$body"
            $bytes = [Text.Encoding]::ASCII.GetBytes($response)
            $stream.Write($bytes, 0, $bytes.Length)
        } finally { $peer.Dispose() }
        if (-not $pendingHealth.Wait(5000)) { throw 'The proxy health response timed out.' }
        $healthResponse = $pendingHealth.Result
        try {
            if ([int]$healthResponse.StatusCode -ne 200) { throw 'Bound upstream health did not return 200.' }
        } finally { $healthResponse.Dispose() }
    } finally { $health.Abort() }
    $report.bound_upstream_health_status_code = 200
    $report.writer_query_scope = 'QUERY_LIMITED_WITH_VM_READ_DENIED'
    $report.phase = 'ordinary_user_probe_window'
    Write-Receipt 'proxy-ready.json' @{ pid = $proxyPid; sid = $fixtureUser.SID.Value; probe_window_seconds = 30 }
    Start-Sleep -Seconds 30
    if (-not (Get-Process -Id $proxyPid -ErrorAction SilentlyContinue)) {
        throw 'The proxy stopped before the probe window ended.'
    }
    $report.status = 'SYNTHETIC_PROXY_IDENTITY_VERIFIED'
} catch {
    $report.failure_type = $_.Exception.GetType().FullName
    $report.failure_hresult = ('0x{0:X8}' -f $_.Exception.HResult)
    if ($null -ne $task) {
        $report.task_last_result = ('0x{0:X8}' -f [int]$task.LastTaskResult)
        $report.task_state = [int]$task.State
    }
    if ($taskMarker -and (Test-Path -LiteralPath $taskMarker)) {
        $phaseValue = [IO.File]::ReadAllText($taskMarker)
        if ($phaseValue -cmatch '^(identity_verified|proxy_started|writer_query_scope_mismatch|runner_error_0x[0-9A-F]{8}|proxy_exit_[0-9]{1,4})$') {
            $report.worker_phase = $phaseValue
        }
    }
} finally {
    if ($null -ne $task) {
        try {
            Write-NewFile $taskStop ([byte[]]@())
            $end = [DateTime]::UtcNow.AddSeconds(6)
            while ($task.State -in @(2, 4) -and [DateTime]::UtcNow -lt $end) {
                Start-Sleep -Milliseconds 250
            }
            $report.process_exited = $null -ne $proxyPid -and
                -not (Get-Process -Id $proxyPid -ErrorAction SilentlyContinue)
        } catch { $report.process_exited = $false }
        try { $task.Stop(0) } catch {}
        try {
            $taskFolder.DeleteTask($taskName, 0)
            $report.task_removed = $true
        } catch { $report.task_removed = $false }
    }
    if ($null -ne $sink) { $sink.Stop() }
    if ($null -ne $writerDacl) {
        try {
            [KammiFixtureWriter]::Restore($writerDacl)
            $report.writer_acl_restored = $true
        } catch { $report.writer_acl_restored = $false }
    }
    if ($batchLogon) {
        try {
            Set-FixtureBatchLogon $fixtureUser.SID $false
            $report.batch_logon_removed = $true
        } catch { $report.batch_logon_removed = $false }
    }
    if ($userEnabled) {
        try {
            Disable-LocalUser -SID $fixtureUser.SID
            $report.account_disabled = -not (Get-LocalUser -SID $fixtureUser.SID).Enabled
        } catch { $report.account_disabled = $false }
    }
    if ($null -ne $password) { $password.Dispose() }
    if (-not $report.account_disabled -or -not $report.process_exited -or -not $report.task_removed -or
        -not $report.batch_logon_removed -or -not $report.writer_acl_restored) {
        $report.status = 'FAILED'
    }
    Write-Receipt 'identity-receipt.json' $report
}
if ($report.status -eq 'FAILED') { exit 1 }
