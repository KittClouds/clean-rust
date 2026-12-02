#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$AccountName = 'KammiV3ReaderGateway'
$IdentitySid = 'S-1-5-21-1437352242-3184704396-2143392977-1014'
$OldTaskName = 'KammiV3ReaderGateway-Synthetic-v01'
$TaskName = 'KammiV3ReaderGateway-Live-V3Only-v01'
$InstallRoot = 'C:\Program Files\KammiV3ReaderGateway-v01'
$StateRoot = 'C:\ProgramData\KammiV3ReaderGateway-v01'
$ReleaseSourceBinary = 'D:\cargo-targets\kammi-v3-reader-gateway\release\kammi-v3-reader-gateway.exe'
$ExpectedBinarySha256 = '0b4f534f87d8f4c6602f0bf935c2d1db5c701c5087b870efa7b91861d2cf6b75'
$BinaryPath = Join-Path $InstallRoot 'kammi-v3-reader-gateway.exe'
$JobLauncherPath = Join-Path $StateRoot 'Run-ReaderGatewayJob-v01.ps1'
$ConfigPath = Join-Path $StateRoot 'config\gateway-config.json'
$OldConfigBackupPath = Join-Path $StateRoot 'config\gateway-config.synthetic-v08.json.bak'
$V3TokenDestPath = Join-Path $StateRoot 'secrets\v3-reader-token.txt'
$OperatorSecretPath = Join-Path $StateRoot 'secrets\client-v3only-operator.secret'
$AuditPath = Join-Path $StateRoot 'audit\reader-audit-v3only.jsonl'
$ReceiptPath = Join-Path $StateRoot 'review\v3only-cutover-receipt-v10.json'
$WorkspaceReceiptPath = Join-Path $PSScriptRoot 'v3only-cutover-receipt-v10.json'

$V3TokensJsonPath = 'C:\ProgramData\KammiV3\server\tokens.json'
$ExpectedV3ReaderTokenSha256 = '750bbad93518745518f29733399075f842f3c6e4b24cc5f41f1a0314305e2b98'
$KammidAddr = '127.0.0.1:4193'
$GatewayPort = 4194
$TaskSddl = 'O:BAG:SYD:P(A;;FA;;;SY)(A;;FA;;;BA)'
$FirewallRuleIPv4 = 'KammiV3ReaderGateway-V3Only-IPv4-NonLoopback-Outbound-Block'
$FirewallRuleIPv6 = 'KammiV3ReaderGateway-V3Only-IPv6-NonLoopback-Outbound-Block'

$NativeJobCheckSource = @'
using System;
using System.Runtime.InteropServices;

public static class KammiJobProbeNativeV10
{
    private const uint ProcessQueryLimitedInformation = 0x1000;

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr OpenProcess(uint desiredAccess, bool inheritHandle, int processId);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool IsProcessInJob(IntPtr processHandle, IntPtr jobHandle, [MarshalAs(UnmanagedType.Bool)] out bool result);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CloseHandle(IntPtr handle);

    public static bool CheckProcessInAnyJob(int pid)
    {
        IntPtr h = OpenProcess(ProcessQueryLimitedInformation, false, pid);
        if (h == IntPtr.Zero) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        try
        {
            bool inJob = false;
            if (!IsProcessInJob(h, IntPtr.Zero, out inJob))
                throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            return inJob;
        }
        finally { CloseHandle(h); }
    }
}
'@

function Assert-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run Deploy-ReaderGatewayV3Only-v10.ps1 from 64-bit Administrator Windows PowerShell 5.1.'
    }
}

function Get-Sha256Text {
    param([Parameter(Mandatory)][string]$Text)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)) | ForEach-Object { $_.ToString('x2') }) }
    finally { $sha.Dispose() }
}

function New-RandomToken {
    $raw = [byte[]]::new(36)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($raw) } finally { $rng.Dispose() }
    try { return [Convert]::ToBase64String($raw).TrimEnd('=').Replace('+', '-').Replace('/', '_') }
    finally { [Array]::Clear($raw, 0, $raw.Length) }
}

function Invoke-Icacls {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$Rules)
    & "$env:SystemRoot\System32\icacls.exe" $Path /setowner '*S-1-5-18' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls /setowner failed for $Path (exit $LASTEXITCODE)." }
    & "$env:SystemRoot\System32\icacls.exe" $Path /inheritance:r /grant:r $Rules | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls /grant failed for $Path (exit $LASTEXITCODE)." }
}

function Invoke-GatewayMcp {
    param([AllowNull()][string]$Token, [Parameter(Mandatory)][int]$Id, [Parameter(Mandatory)][string]$Method, [Parameter(Mandatory)]$Params)
    $headers = @{
        Accept = 'application/json, text/event-stream'
        'MCP-Protocol-Version' = '2026-07-28'
        'Mcp-Method' = $Method
    }
    if ($Method -ceq 'tools/call') { $headers['Mcp-Name'] = [string]$Params.name }
    if (-not [string]::IsNullOrEmpty($Token)) { $headers['Authorization'] = "Bearer $Token" }
    $body = ([ordered]@{ jsonrpc = '2.0'; id = $Id; method = $Method; params = $Params } | ConvertTo-Json -Depth 12 -Compress)
    $code = 0; $content = ''
    try {
        $resp = Invoke-WebRequest -UseBasicParsing -Uri "http://127.0.0.1:$GatewayPort/mcp" -Method Post `
            -ContentType 'application/json' -Headers $headers -Body $body -TimeoutSec 10
        $code = [int]$resp.StatusCode; $content = [string]$resp.Content
    } catch {
        if ($null -eq $_.Exception.Response) { throw }
        $code = [int]$_.Exception.Response.StatusCode
        $reader = [IO.StreamReader]::new($_.Exception.Response.GetResponseStream())
        try { $content = $reader.ReadToEnd() } finally { $reader.Dispose() }
    }
    $json = if ($content) { $content | ConvertFrom-Json -ErrorAction Stop } else { $null }
    return [pscustomobject]@{ StatusCode = $code; Json = $json; Raw = $content }
}

Assert-Administrator
Add-Type -TypeDefinition $NativeJobCheckSource

if ((Get-FileHash -Algorithm SHA256 -LiteralPath $ReleaseSourceBinary).Hash.ToLowerInvariant() -cne $ExpectedBinarySha256) {
    throw "Release binary SHA-256 mismatch at $ReleaseSourceBinary"
}
$user = Get-LocalUser -Name $AccountName -ErrorAction Stop
if ($user.SID.Value -cne $IdentitySid -or -not $user.Enabled) {
    throw "Gateway account mismatch or disabled: $($user.SID.Value)"
}
$kammidHealth = Invoke-RestMethod -Uri "http://$KammidAddr/health" -TimeoutSec 5
if ($kammidHealth.status -cne 'ok' -or $kammidHealth.server -cne 'kammi-v3') {
    throw "Live Kammi V3 daemon is not healthy at http://$KammidAddr/health"
}

$v3Tokens = Get-Content -Raw -LiteralPath $V3TokensJsonPath -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
$v3ReaderToken = [string]$v3Tokens.reader_token
if ([string]::IsNullOrWhiteSpace($v3ReaderToken) -or (Get-Sha256Text -Text $v3ReaderToken) -cne $ExpectedV3ReaderTokenSha256) {
    throw 'C:\ProgramData\KammiV3\server\tokens.json reader_token digest mismatch.'
}

$clientToken = New-RandomToken
$clientTokenHash = Get-Sha256Text -Text $clientToken

try {
    # Stop existing synthetic gateway before upgrading binary & config
    Stop-ScheduledTask -TaskName $OldTaskName -ErrorAction SilentlyContinue
    Disable-ScheduledTask -TaskName $OldTaskName -ErrorAction SilentlyContinue | Out-Null
    Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    foreach ($proc in @(Get-CimInstance Win32_Process -Filter "Name='kammi-v3-reader-gateway.exe'" -ErrorAction SilentlyContinue)) {
        Stop-Process -Id ([int]$proc.ProcessId) -Force -ErrorAction SilentlyContinue
    }
    for ($i = 0; $i -lt 20; $i++) {
        if (@(Get-NetTCPConnection -LocalPort $GatewayPort -State Listen -ErrorAction SilentlyContinue).Count -eq 0) { break }
        Start-Sleep -Milliseconds 250
    }
    if (@(Get-NetTCPConnection -LocalPort $GatewayPort -State Listen -ErrorAction SilentlyContinue).Count -gt 0) {
        throw "Port $GatewayPort is still bound after stopping old gateway."
    }

    # Install hardened binary
    Copy-Item -LiteralPath $ReleaseSourceBinary -Destination $BinaryPath -Force -ErrorAction Stop
    Invoke-Icacls -Path $BinaryPath -Rules @('*S-1-5-18:F', '*S-1-5-32-544:F', "*$($IdentitySid):RX")
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $BinaryPath).Hash.ToLowerInvariant() -cne $ExpectedBinarySha256) {
        throw 'Installed binary hash mismatch after copy.'
    }

    # Preserve synthetic config backup and stage protected V3-only secret/config/audit
    if ((Test-Path -LiteralPath $ConfigPath) -and -not (Test-Path -LiteralPath $OldConfigBackupPath)) {
        Copy-Item -LiteralPath $ConfigPath -Destination $OldConfigBackupPath -ErrorAction Stop
    }

    [IO.File]::WriteAllText($V3TokenDestPath, $v3ReaderToken, [Text.UTF8Encoding]::new($false))
    Invoke-Icacls -Path $V3TokenDestPath -Rules @('*S-1-5-18:F', '*S-1-5-32-544:F', "*$($IdentitySid):R")

    [IO.File]::WriteAllText($OperatorSecretPath, $clientToken, [Text.UTF8Encoding]::new($false))
    # Client credential stays restricted to SYSTEM & Administrators only (unreadable by gateway account or shuga)
    Invoke-Icacls -Path $OperatorSecretPath -Rules @('*S-1-5-18:F', '*S-1-5-32-544:F')

    if (-not (Test-Path -LiteralPath $AuditPath -PathType Leaf)) {
        [IO.File]::WriteAllBytes($AuditPath, [byte[]]@())
    }
    Invoke-Icacls -Path $AuditPath -Rules @('*S-1-5-18:F', '*S-1-5-32-544:F', "*$($IdentitySid):(R,AD,WA,WEA)")

    $gatewayConfig = [ordered]@{
        bind = "127.0.0.1:$GatewayPort"
        kammid_addr = $KammidAddr
        kammid_reader_token_file = $V3TokenDestPath
        audit_log_file = $AuditPath
        clients = @(
            [ordered]@{
                client_id = 'v3-only-local-operator'
                token_sha256 = $clientTokenHash
            }
        )
        v3_only = $true
        max_concurrent_requests = 16
        rate_limit_per_minute = 120
        rate_limit_burst = 30
    }
    [IO.File]::WriteAllText($ConfigPath, ($gatewayConfig | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
    Invoke-Icacls -Path $ConfigPath -Rules @('*S-1-5-18:F', '*S-1-5-32-544:F', "*$($IdentitySid):R")

    # Stage #7 Windows Job Object launcher (KILL_ON_JOB_CLOSE | ACTIVE_PROCESS=1 | JOB_MEMORY=256 MiB)
    $jobScript = @'
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

public static class KammiGatewayJobRunner {
    private const int JobObjectExtendedLimitInformation = 9;
    private const uint JOB_OBJECT_LIMIT_ACTIVE_PROCESS = 0x00000008;
    private const uint JOB_OBJECT_LIMIT_JOB_MEMORY = 0x00000200;
    private const uint JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x00002000;
    private const uint CREATE_SUSPENDED = 0x00000004;
    private const uint CREATE_NO_WINDOW = 0x08000000;
    private const uint INFINITE = 0xFFFFFFFF;

    [StructLayout(LayoutKind.Sequential)]
    struct IO_COUNTERS {
        public ulong ReadOperationCount; public ulong WriteOperationCount; public ulong OtherOperationCount;
        public ulong ReadTransferCount; public ulong WriteTransferCount; public ulong OtherTransferCount;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct JOBOBJECT_BASIC_LIMIT_INFORMATION {
        public long PerProcessUserTimeLimit; public long PerJobUserTimeLimit;
        public uint LimitFlags; public UIntPtr MinimumWorkingSetSize; public UIntPtr MaximumWorkingSetSize;
        public uint ActiveProcessLimit; public UIntPtr Affinity; public uint PriorityClass; public uint SchedulingClass;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct JOBOBJECT_EXTENDED_LIMIT_INFORMATION {
        public JOBOBJECT_BASIC_LIMIT_INFORMATION BasicLimitInformation;
        public IO_COUNTERS IoInfo;
        public UIntPtr ProcessMemoryLimit;
        public UIntPtr JobMemoryLimit;
        public UIntPtr PeakProcessMemoryUsed;
        public UIntPtr PeakJobMemoryUsed;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct STARTUPINFO {
        public uint cb; public string lpReserved; public string lpDesktop; public string lpTitle;
        public uint dwX; public uint dwY; public uint dwXSize; public uint dwYSize;
        public uint dwXCountChars; public uint dwYCountChars; public uint dwFillAttribute;
        public uint dwFlags; public short wShowWindow; public short cbReserved2;
        public IntPtr lpReserved2; public IntPtr hStdInput; public IntPtr hStdOutput; public IntPtr hStdError;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct PROCESS_INFORMATION {
        public IntPtr hProcess; public IntPtr hThread; public uint dwProcessId; public uint dwThreadId;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr CreateJobObjectW(IntPtr lpJobAttributes, string lpName);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool SetInformationJobObject(IntPtr hJob, int infoClass, ref JOBOBJECT_EXTENDED_LIMIT_INFORMATION info, uint len);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool CreateProcessW(string app, string cmdLine, IntPtr procAttr, IntPtr threadAttr,
        bool inheritHandles, uint creationFlags, IntPtr env, string currentDir,
        ref STARTUPINFO si, out PROCESS_INFORMATION pi);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool AssignProcessToJobObject(IntPtr hJob, IntPtr hProcess);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern uint ResumeThread(IntPtr hThread);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern uint WaitForSingleObject(IntPtr hHandle, uint dwMilliseconds);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool GetExitCodeProcess(IntPtr hProcess, out uint lpExitCode);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool CloseHandle(IntPtr handle);

    public static int RunContained(string exePath, string cmdLine, string workDir, ulong jobMemoryBytes) {
        IntPtr job = CreateJobObjectW(IntPtr.Zero, null);
        if (job == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
        try {
            var info = new JOBOBJECT_EXTENDED_LIMIT_INFORMATION();
            info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_ACTIVE_PROCESS | JOB_OBJECT_LIMIT_JOB_MEMORY;
            info.BasicLimitInformation.ActiveProcessLimit = 1;
            info.JobMemoryLimit = (UIntPtr)jobMemoryBytes;
            if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, ref info, (uint)Marshal.SizeOf(typeof(JOBOBJECT_EXTENDED_LIMIT_INFORMATION))))
                throw new Win32Exception(Marshal.GetLastWin32Error());

            var si = new STARTUPINFO();
            si.cb = (uint)Marshal.SizeOf(typeof(STARTUPINFO));
            PROCESS_INFORMATION pi;
            if (!CreateProcessW(exePath, cmdLine, IntPtr.Zero, IntPtr.Zero, false, CREATE_SUSPENDED | CREATE_NO_WINDOW, IntPtr.Zero, workDir, ref si, out pi))
                throw new Win32Exception(Marshal.GetLastWin32Error());

            try {
                if (!AssignProcessToJobObject(job, pi.hProcess))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                if (ResumeThread(pi.hThread) == unchecked((uint)-1))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                WaitForSingleObject(pi.hProcess, INFINITE);
                uint exitCode = 1;
                GetExitCodeProcess(pi.hProcess, out exitCode);
                return unchecked((int)exitCode);
            } finally {
                CloseHandle(pi.hThread);
                CloseHandle(pi.hProcess);
            }
        } finally {
            CloseHandle(job);
        }
    }
}
"@

$exe = 'C:\Program Files\KammiV3ReaderGateway-v01\kammi-v3-reader-gateway.exe'
$cfg = 'C:\ProgramData\KammiV3ReaderGateway-v01\config\gateway-config.json'
$wd = 'C:\Program Files\KammiV3ReaderGateway-v01'
$code = [KammiGatewayJobRunner]::RunContained($exe, "`"$exe`" --config `"$cfg`"", $wd, 268435456UL)
exit $code
'@
    [IO.File]::WriteAllText($JobLauncherPath, $jobScript, [Text.UTF8Encoding]::new($false))
    Invoke-Icacls -Path $JobLauncherPath -Rules @('*S-1-5-18:F', '*S-1-5-32-544:F', "*$($IdentitySid):RX")

    # Apply #4 OS Firewall non-loopback outbound blocks scoped to KammiV3ReaderGateway SID
    foreach ($ruleName in @($FirewallRuleIPv4, $FirewallRuleIPv6)) {
        Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue
    }
    $localUserSddl = "O:LSD:(A;;CC;;;$IdentitySid)"
    New-NetFirewallRule -DisplayName $FirewallRuleIPv4 -Direction Outbound -Action Block -Enabled True -Profile Any `
        -RemoteAddress @('0.0.0.1-126.255.255.255', '128.0.0.0-255.255.255.255') -LocalUser $localUserSddl | Out-Null
    New-NetFirewallRule -DisplayName $FirewallRuleIPv6 -Direction Outbound -Action Block -Enabled True -Profile Any `
        -RemoteAddress @('::2-ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff') -LocalUser $localUserSddl | Out-Null

    # Register & run protected S4U Scheduled Task using Job Object wrapper
    $TaskService = New-Object -ComObject Schedule.Service
    $TaskService.Connect()
    $TaskFolder = $TaskService.GetFolder('\')
    try { $TaskFolder.DeleteTask($TaskName, 0) } catch { }

    $action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
        -Argument ('-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $JobLauncherPath + '"') `
        -WorkingDirectory $InstallRoot
    $principal = New-ScheduledTaskPrincipal -UserId "$env:COMPUTERNAME\$AccountName" -LogonType S4U -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
    $taskDef = New-ScheduledTask -Action $action -Principal $principal -Settings $settings -Description 'Kammi V3 Reader Gateway V3-only hardened S4U task inside Windows Job Object'
    $taskXml = Export-ScheduledTask -InputObject $taskDef
    # Reset gateway account password briefly only in memory if S4U registration requires credentials
    $ephemeral = New-RandomToken
    $sec = ConvertTo-SecureString $ephemeral -AsPlainText -Force
    try {
        Set-LocalUser -Name $AccountName -Password $sec
        $null = $TaskFolder.RegisterTask($TaskName, $taskXml, 6, "$env:COMPUTERNAME\$AccountName", $ephemeral, 2, $TaskSddl)
    } finally {
        $ephemeral = $null
        $sec.Dispose()
    }

    $registered = $TaskFolder.GetTask($TaskName)
    $null = $registered.Run($null)

    $health = $null
    for ($i = 0; $i -lt 45; $i++) {
        Start-Sleep -Seconds 1
        try { $health = Invoke-RestMethod -Uri "http://127.0.0.1:$GatewayPort/health" -TimeoutSec 2; break } catch { }
    }
    if ($null -eq $health -or $health.status -cne 'ok') { throw 'Hardened V3-only gateway failed to become healthy on 127.0.0.1:4194.' }

    $listener = @(Get-NetTCPConnection -LocalPort $GatewayPort -State Listen -ErrorAction Stop)
    if ($listener.Count -ne 1 -or $listener[0].LocalAddress -cne '127.0.0.1') { throw 'Gateway listener mismatch.' }
    $gwPid = [int]$listener[0].OwningProcess
    $gwProc = Get-CimInstance Win32_Process -Filter "ProcessId=$gwPid" -ErrorAction Stop
    $gwOwner = (Invoke-CimMethod -InputObject $gwProc -MethodName GetOwnerSid -ErrorAction Stop).Sid
    if ($gwOwner -cne $IdentitySid) { throw "Gateway running under unexpected owner SID: $gwOwner" }
    $inJob = [KammiJobProbeNativeV10]::CheckProcessInAnyJob($gwPid)
    if (-not $inJob) { throw 'Gateway process is NOT running inside a Windows Job Object.' }

    # Live V3-only integration probes
    $unauth = Invoke-GatewayMcp -Token $null -Id 1 -Method 'server/discover' -Params @{ _meta = @{ 'io.modelcontextprotocol/protocolVersion' = '2026-07-28'; 'io.modelcontextprotocol/clientCapabilities' = @{} } }
    $listResp = Invoke-GatewayMcp -Token $clientToken -Id 2 -Method 'tools/list' -Params @{ _meta = @{ 'io.modelcontextprotocol/protocolVersion' = '2026-07-28'; 'io.modelcontextprotocol/clientCapabilities' = @{} } }
    $searchResp = Invoke-GatewayMcp -Token $clientToken -Id 3 -Method 'tools/call' -Params @{
        name = 'search_library'; arguments = @{ query = 'BANK-06' }
        _meta = @{ 'io.modelcontextprotocol/protocolVersion' = '2026-07-28'; 'io.modelcontextprotocol/clientCapabilities' = @{} }
    }
    $custodyDenied = Invoke-GatewayMcp -Token $clientToken -Id 4 -Method 'tools/call' -Params @{
        name = 'get_experiment'; arguments = @{ key = 'custody:v1-terminal-freeze-grant-v01' }
        _meta = @{ 'io.modelcontextprotocol/protocolVersion' = '2026-07-28'; 'io.modelcontextprotocol/clientCapabilities' = @{} }
    }

    $custodyBlocked = ($null -ne $custodyDenied.Json.PSObject.Properties['error']) -or
        ($null -ne $custodyDenied.Json.PSObject.Properties['result'] -and [bool]$custodyDenied.Json.result.isError)
    if ($unauth.StatusCode -ne 401) { throw "Unauthenticated call was not 401: $($unauth.StatusCode)" }
    if ($listResp.StatusCode -ne 200 -or @($listResp.Json.result.tools).Count -ne 10) { throw 'Live gateway tools/list did not return 10 tools.' }
    if ($searchResp.StatusCode -ne 200 -or $searchResp.Json.result.structuredContent.count -lt 1) { throw 'Live search_library failed to return indexed BANK-06 node from V3.' }
    if (-not $custodyBlocked) { throw 'Gateway failed to deny custody-namespace read in live V3 probe!' }

    $fw4 = Get-NetFirewallRule -DisplayName $FirewallRuleIPv4 -ErrorAction Stop
    $fw6 = Get-NetFirewallRule -DisplayName $FirewallRuleIPv6 -ErrorAction Stop

    $receipt = [ordered]@{
        schema = 'kammi.v3.reader_gateway_v3only_cutover_receipt.v10'
        status = 'READER_GATEWAY_V3ONLY_HARDENED_AND_LIVE'
        observed_utc = [DateTime]::UtcNow.ToString('o')
        account_name = "$env:COMPUTERNAME\$AccountName"
        account_sid = $IdentitySid
        task_name = $TaskName
        old_synthetic_task_disabled = $OldTaskName
        binary_path = $BinaryPath
        binary_sha256 = $ExpectedBinarySha256
        config_path = $ConfigPath
        audit_path = $AuditPath
        v3_only = $true
        v1_reader_configured = $false
        live_kammid_addr = $KammidAddr
        gateway_pid = $gwPid
        job_object_containment = [ordered]@{
            active = $inJob
            active_process_limit = 1
            job_memory_limit_bytes = 268435456
            kill_on_job_close = $true
            launcher_path = $JobLauncherPath
        }
        firewall_egress_isolation = [ordered]@{
            ipv4_rule = $fw4.DisplayName
            ipv4_enabled = [string]$fw4.Enabled
            ipv4_action = [string]$fw4.Action
            ipv6_rule = $fw6.DisplayName
            ipv6_enabled = [string]$fw6.Enabled
            ipv6_action = [string]$fw6.Action
            loopback_v3_roundtrip_verified = $true
        }
        request_limits = [ordered]@{
            max_concurrent_requests = 16
            rate_limit_per_minute = 120
            rate_limit_burst = 30
        }
        live_probes = [ordered]@{
            unauthenticated_401 = ($unauth.StatusCode -eq 401)
            tools_count = @($listResp.Json.result.tools).Count
            search_bank06_hits = [int]$searchResp.Json.result.structuredContent.count
            custody_namespace_blocked = $custodyBlocked
        }
        raw_tokens_recorded = $false
    }
    $jsonOut = ($receipt | ConvertTo-Json -Depth 10) + [Environment]::NewLine
    [IO.File]::WriteAllText($ReceiptPath, $jsonOut, [Text.UTF8Encoding]::new($false))
    Invoke-Icacls -Path $ReceiptPath -Rules @('*S-1-5-18:F', '*S-1-5-32-544:F', "*$($IdentitySid):R", '*S-1-5-32-545:R')
    [IO.File]::WriteAllText($WorkspaceReceiptPath, $jsonOut, [Text.UTF8Encoding]::new($false))
    Write-Output "GATEWAY_V3ONLY_OK pid=$gwPid job=$inJob search_hits=$($searchResp.Json.result.structuredContent.count) receipt=$WorkspaceReceiptPath"
} finally {
    $v3ReaderToken = $null
    $clientToken = $null
}
