[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$AccountName = 'KammiV3ReaderGateway'
$ExpectedAccountSid = 'S-1-5-21-1437352242-3184704396-2143392977-1014'
$TaskName = 'KammiV3ReaderGateway-Synthetic-v01'
$InstallRoot = 'C:\Program Files\KammiV3ReaderGateway-v01'
$StateRoot = 'C:\ProgramData\KammiV3ReaderGateway-v01'
$BinarySource = 'D:\cargo-targets\kammi-v3-reader-gateway\release\kammi-v3-reader-gateway.exe'
$ExpectedBinarySha256 = '44a11454be197b60c34c92558bbce89d09628a5628eb36f6f90584f370fd9208'
$GatewayPort = 4194
$FakeV3Port = 4197
$SyntheticClientToken = 'SYNTHETIC-ONLY-NOT-REUSE-READER-GATEWAY-CLIENT-TOKEN-2026'
$SyntheticV3Token = 'synthetic-v3-no-live-daemon-token'
$ReceiptPath = Join-Path $StateRoot 'review\host-identity-install-receipt-v04.json'
$TaskSddl = 'O:SYG:SYD:P(A;;FA;;;SY)(A;;FA;;;BA)'
$FailureStage = 'initialization'
$ReceiptWritten = $false
$SafeToWriteFailureReceipt = $false
$PlainPassword = $null
$SecurePassword = $null
$RandomBytes = $null
$PasswordRotated = $false
$BatchRightAdded = $false

$lsaSource = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Security.Principal;

public static class KammiLsaRightsV04
{
    [StructLayout(LayoutKind.Sequential)]
    private struct LSA_OBJECT_ATTRIBUTES
    {
        public uint Length;
        public IntPtr RootDirectory;
        public IntPtr ObjectName;
        public uint Attributes;
        public IntPtr SecurityDescriptor;
        public IntPtr SecurityQualityOfService;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct LSA_UNICODE_STRING
    {
        public ushort Length;
        public ushort MaximumLength;
        public IntPtr Buffer;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct LSA_ENUMERATION_INFORMATION
    {
        public IntPtr Sid;
    }

    [DllImport("advapi32.dll")]
    private static extern uint LsaOpenPolicy(
        IntPtr SystemName,
        ref LSA_OBJECT_ATTRIBUTES ObjectAttributes,
        uint DesiredAccess,
        out IntPtr PolicyHandle);

    [DllImport("advapi32.dll")]
    private static extern uint LsaEnumerateAccountsWithUserRight(
        IntPtr PolicyHandle,
        ref LSA_UNICODE_STRING UserRight,
        out IntPtr Buffer,
        out uint CountReturned);

    [DllImport("advapi32.dll")]
    private static extern uint LsaAddAccountRights(
        IntPtr PolicyHandle,
        IntPtr AccountSid,
        ref LSA_UNICODE_STRING UserRights,
        uint CountOfRights);

    [DllImport("advapi32.dll")]
    private static extern uint LsaFreeMemory(IntPtr Buffer);

    [DllImport("advapi32.dll")]
    private static extern uint LsaClose(IntPtr PolicyHandle);

    [DllImport("advapi32.dll")]
    private static extern uint LsaNtStatusToWinError(uint Status);

    private const uint PolicyAccess = 0x00000801 | 0x00000010;
    private const uint NoMoreEntries = 0x8000001A;

    private static LSA_UNICODE_STRING MakeUnicodeString(string value, out IntPtr buffer)
    {
        buffer = Marshal.StringToHGlobalUni(value);
        return new LSA_UNICODE_STRING {
            Length = checked((ushort)(value.Length * 2)),
            MaximumLength = checked((ushort)((value.Length + 1) * 2)),
            Buffer = buffer
        };
    }

    private static IntPtr OpenPolicy()
    {
        LSA_OBJECT_ATTRIBUTES attributes = new LSA_OBJECT_ATTRIBUTES();
        attributes.Length = (uint)Marshal.SizeOf(typeof(LSA_OBJECT_ATTRIBUTES));
        IntPtr policy;
        uint status = LsaOpenPolicy(IntPtr.Zero, ref attributes, PolicyAccess, out policy);
        if (status != 0)
            throw new InvalidOperationException("LsaOpenPolicy failed; Win32=" + LsaNtStatusToWinError(status));
        return policy;
    }

    public static string[] AccountsWithRight(string right)
    {
        IntPtr policy = OpenPolicy();
        IntPtr rightBuffer = IntPtr.Zero;
        IntPtr resultBuffer = IntPtr.Zero;
        try
        {
            LSA_UNICODE_STRING nativeRight = MakeUnicodeString(right, out rightBuffer);
            uint count;
            uint status = LsaEnumerateAccountsWithUserRight(policy, ref nativeRight, out resultBuffer, out count);
            if (status == NoMoreEntries)
                return new string[0];
            if (status != 0)
                throw new InvalidOperationException("LsaEnumerateAccountsWithUserRight failed; Win32=" + LsaNtStatusToWinError(status));
            List<string> sids = new List<string>((int)count);
            int stride = Marshal.SizeOf(typeof(LSA_ENUMERATION_INFORMATION));
            for (int i = 0; i < count; i++)
            {
                IntPtr item = IntPtr.Add(resultBuffer, checked(i * stride));
                LSA_ENUMERATION_INFORMATION entry =
                    (LSA_ENUMERATION_INFORMATION)Marshal.PtrToStructure(item, typeof(LSA_ENUMERATION_INFORMATION));
                sids.Add(new SecurityIdentifier(entry.Sid).Value);
            }
            return sids.ToArray();
        }
        finally
        {
            if (resultBuffer != IntPtr.Zero) LsaFreeMemory(resultBuffer);
            if (rightBuffer != IntPtr.Zero) Marshal.FreeHGlobal(rightBuffer);
            LsaClose(policy);
        }
    }

    public static void AddRight(string sidText, string right)
    {
        IntPtr policy = OpenPolicy();
        IntPtr rightBuffer = IntPtr.Zero;
        SecurityIdentifier sid = new SecurityIdentifier(sidText);
        byte[] sidBytes = new byte[sid.BinaryLength];
        sid.GetBinaryForm(sidBytes, 0);
        GCHandle pinnedSid = GCHandle.Alloc(sidBytes, GCHandleType.Pinned);
        try
        {
            LSA_UNICODE_STRING nativeRight = MakeUnicodeString(right, out rightBuffer);
            uint status = LsaAddAccountRights(policy, pinnedSid.AddrOfPinnedObject(), ref nativeRight, 1);
            if (status != 0)
                throw new InvalidOperationException("LsaAddAccountRights failed; Win32=" + LsaNtStatusToWinError(status));
        }
        finally
        {
            Array.Clear(sidBytes, 0, sidBytes.Length);
            pinnedSid.Free();
            if (rightBuffer != IntPtr.Zero) Marshal.FreeHGlobal(rightBuffer);
            LsaClose(policy);
        }
    }
}
'@

function Assert-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run this successor from an Administrator PowerShell window.'
    }
}

function Get-Sha256Text {
    param([Parameter(Mandatory)][string]$Text)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        return -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)) | ForEach-Object { $_.ToString('x2') })
    } finally {
        $sha.Dispose()
    }
}

function Invoke-Icacls {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$Arguments)
    & "$env:SystemRoot\System32\icacls.exe" $Path @Arguments | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls failed for $Path (exit $LASTEXITCODE)." }
}

function Set-SystemOwner {
    param([Parameter(Mandatory)][string]$Path)
    Invoke-Icacls -Path $Path -Arguments @('/setowner', '*S-1-5-18')
    $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop
    $ownerSid = $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
    if ($ownerSid -ne 'S-1-5-18') { throw "SYSTEM ownership verification failed for $Path." }
}

function Set-ProtectedDirectory {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$IdentitySid,
        [Parameter(Mandatory)][string]$ServiceRights,
        [switch]$PublicRead,
        [switch]$PublicTraverse
    )
    Set-SystemOwner -Path $Path
    $rules = @(
        '*S-1-5-18:(OI)(CI)F',
        '*S-1-5-32-544:(OI)(CI)F',
        ('*' + $IdentitySid + ':(OI)(CI)' + $ServiceRights)
    )
    if ($PublicRead) { $rules += '*S-1-5-32-545:(OI)(CI)RX' }
    if ($PublicTraverse) { $rules += '*S-1-5-32-545:RX' }
    Invoke-Icacls -Path $Path -Arguments (@('/inheritance:r', '/grant:r') + $rules)
}

function Set-ProtectedFile {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$IdentitySid,
        [Parameter(Mandatory)][string]$ServiceRights,
        [switch]$PublicRead
    )
    Set-SystemOwner -Path $Path
    $rules = @('*S-1-5-18:F', '*S-1-5-32-544:F', ('*' + $IdentitySid + ':' + $ServiceRights))
    if ($PublicRead) { $rules += '*S-1-5-32-545:R' }
    Invoke-Icacls -Path $Path -Arguments (@('/inheritance:r', '/grant:r') + $rules)
}

function Get-ExpectedPaths {
    param([Parameter(Mandatory)][string]$Root)
    return @(Get-ChildItem -LiteralPath $Root -Force -Recurse -ErrorAction Stop |
        ForEach-Object { $_.FullName.TrimEnd('\') })
}

function Test-AuditChain {
    param([Parameter(Mandatory)][string]$Path)
    $lines = @(Get-Content -LiteralPath $Path -ErrorAction Stop)
    $previous = '0' * 64
    $sequence = 1
    foreach ($raw in $lines) {
        if ([string]::IsNullOrWhiteSpace($raw)) { return $false }
        $entry = $raw | ConvertFrom-Json -ErrorAction Stop
        $keys = @($entry.PSObject.Properties.Name | Sort-Object)
        $expectedKeys = @('client_id', 'entry_sha256', 'operation', 'outcome', 'previous_sha256', 'sequence', 'timestamp_ms') | Sort-Object
        if (@(Compare-Object -ReferenceObject $expectedKeys -DifferenceObject $keys).Count -ne 0) { return $false }
        if ([int64]$entry.sequence -ne $sequence -or [string]$entry.previous_sha256 -cne $previous) { return $false }
        if ([string]$entry.client_id -cne 'anonymous' -or [string]$entry.operation -cne 'authenticate' -or [string]$entry.outcome -cne 'denied') { return $false }
        $canonical = '{"sequence":' + [string]$entry.sequence + ',"timestamp_ms":' + [string]$entry.timestamp_ms +
            ',"client_id":"' + [string]$entry.client_id + '","operation":"' + [string]$entry.operation +
            '","outcome":"' + [string]$entry.outcome + '","previous_sha256":"' + [string]$entry.previous_sha256 + '"}'
        $computed = Get-Sha256Text -Text $canonical
        if ($computed -cne [string]$entry.entry_sha256) { return $false }
        $previous = $computed
        $sequence++
    }
    return ($lines.Count -eq 2)
}

function Invoke-McpDiscoveryProbe {
    param([AllowNull()][string]$BearerToken)
    $headers = @{
        Accept = 'application/json, text/event-stream'
        'MCP-Protocol-Version' = '2026-07-28'
        'Mcp-Method' = 'server/discover'
    }
    if ($null -ne $BearerToken) { $headers.Authorization = "Bearer $BearerToken" }
    $body = '{"jsonrpc":"2.0","id":1,"method":"server/discover","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}'
    try {
        $response = Invoke-WebRequest -UseBasicParsing -Uri "http://127.0.0.1:$GatewayPort/mcp" -Method Post -ContentType 'application/json' -Headers $headers -Body $body -TimeoutSec 5
        return [pscustomobject]@{ StatusCode = [int]$response.StatusCode; Body = [string]$response.Content }
    } catch {
        $response = $_.Exception.Response
        if ($null -ne $response) { return [pscustomobject]@{ StatusCode = [int]$response.StatusCode; Body = '' } }
        return [pscustomobject]@{ StatusCode = 0; Body = '' }
    }
}

function Get-TaskDefinition {
    param([string]$UserId, [string]$BinaryPath, [string]$ConfigPath)
    $definition = $script:TaskService.NewTask(0)
    $definition.RegistrationInfo.Description = 'Manual-start synthetic gateway identity qualification; loopback fixture only.'
    $definition.Principal.UserId = $UserId
    $definition.Principal.LogonType = 2
    $definition.Principal.RunLevel = 0
    $definition.Settings.Enabled = $true
    $definition.Settings.AllowDemandStart = $true
    $definition.Settings.MultipleInstances = 2
    $definition.Settings.ExecutionTimeLimit = 'PT8H'
    $definition.Settings.RestartCount = 2
    $definition.Settings.RestartInterval = 'PT1M'
    $definition.Settings.DisallowStartIfOnBatteries = $false
    $definition.Settings.StopIfGoingOnBatteries = $false
    $action = $definition.Actions.Create(0)
    $action.Path = $BinaryPath
    $action.Arguments = '--config "' + $ConfigPath + '"'
    $action.WorkingDirectory = $InstallRoot
    return $definition
}

function Get-TaskDescriptorSummary {
    param([Parameter(Mandatory)][string]$Sddl)
    $descriptor = [Security.AccessControl.RawSecurityDescriptor]::new($Sddl)
    $owner = if ($null -eq $descriptor.Owner) { '' } else { $descriptor.Owner.Value }
    $allowed = @()
    $otherAce = $false
    foreach ($ace in $descriptor.DiscretionaryAcl) {
        if ($ace -is [Security.AccessControl.QualifiedAce] -and
            $ace.AceQualifier -eq [Security.AccessControl.AceQualifier]::AccessAllowed) {
            $allowed += $ace.SecurityIdentifier.Value
            if ($ace.AccessMask -ne 0x001F01FF) { $otherAce = $true }
        } else { $otherAce = $true }
    }
    $protected = (($descriptor.ControlFlags -band [Security.AccessControl.ControlFlags]::DiscretionaryAclProtected) -ne 0)
    $exact = $protected -and $owner -eq 'S-1-5-18' -and -not $otherAce -and
        (@($allowed | Sort-Object) -join ',') -ceq 'S-1-5-18,S-1-5-32-544'
    return [pscustomobject]@{ OwnerSid = $owner; ProtectedDacl = $protected; AllowedSids = @($allowed); Exact = $exact }
}

function Write-Receipt {
    param([Parameter(Mandatory)][hashtable]$Data, [Parameter(Mandatory)][string]$Status)
    if (Test-Path -LiteralPath $ReceiptPath) { throw 'The v04 receipt path already exists; preserving it and refusing overwrite.' }
    $receipt = [ordered]@{
        receipt_id = 'KAMMI_V3_READER_HOST_IDENTITY_SYNTHETIC_V04'
        status = $Status
        observed_utc = [DateTime]::UtcNow.ToString('o')
        predecessor_attempts_preserved = @(
            'v01 owner-elevation-run-01/02',
            'v02 owner-elevation-run-03',
            'v03 Register-ScheduledTask HRESULT 0x80070005; no task or listener'
        )
        scope = 'synthetic Stage A only; no live V1/V3 credentials, no research vault, no protected panels, no remote ingress'
    }
    foreach ($entry in $Data.GetEnumerator()) { $receipt[$entry.Key] = $entry.Value }
    [IO.File]::WriteAllText($ReceiptPath, ($receipt | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    Set-ProtectedFile -Path $ReceiptPath -IdentitySid $ExpectedAccountSid -ServiceRights 'R' -PublicRead
}

function Get-HttpStatus {
    param([string]$Url)
    try {
        $response = Invoke-WebRequest -UseBasicParsing -Uri $Url -TimeoutSec 3
        return [int]$response.StatusCode
    } catch {
        if ($null -ne $_.Exception.Response) { return [int]$_.Exception.Response.StatusCode }
        return 0
    }
}

if (-not ('KammiLsaRightsV04' -as [type])) {
    Add-Type -TypeDefinition $lsaSource -Language CSharp
}

try {
    $FailureStage = 'administrator_and_partial_state_preflight'
    if ($PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5) {
        throw 'Use 64-bit Windows PowerShell 5.1 (Desktop edition), not PowerShell 7.'
    }
    if (-not [Environment]::Is64BitProcess) { throw 'Use 64-bit Windows PowerShell 5.1.' }
    Assert-Administrator
    $user = Get-LocalUser -Name $AccountName -ErrorAction Stop
    $identitySid = $user.SID.Value
    if ($identitySid -ne $ExpectedAccountSid) { throw 'Dedicated account SID differs from the preserved host identity.' }
    if (-not $user.Enabled) { throw 'Dedicated account is disabled.' }
    $adminGroup = Get-LocalGroup -SID ([Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))
    $adminMembers = @(Get-LocalGroupMember -Group $adminGroup.Name -ErrorAction Stop | ForEach-Object { $_.SID.Value })
    if ($identitySid -in $adminMembers) { throw 'Dedicated account is a member of Administrators.' }
    $usersGroup = Get-LocalGroup -SID ([Security.Principal.SecurityIdentifier]::new('S-1-5-32-545'))
    $usersMembers = @(Get-LocalGroupMember -Group $usersGroup.Name -ErrorAction Stop | ForEach-Object { $_.SID.Value })
    if ($identitySid -notin $usersMembers) { throw 'Dedicated account is not a member of standard Users.' }
    $dependentTasks = @(Get-ScheduledTask -ErrorAction Stop | Where-Object {
        [string]$_.Principal.UserId -match ('(^|\\)' + [regex]::Escape($AccountName) + '$')
    })
    $dependentServices = @(Get-CimInstance Win32_Service -ErrorAction Stop | Where-Object {
        [string]$_.StartName -match ('(^|\\)' + [regex]::Escape($AccountName) + '$')
    })
    if ($dependentTasks.Count -gt 0 -or $dependentServices.Count -gt 0) {
        throw 'Dedicated identity is already bound to another task or service; refusing to rotate its password.'
    }
    if (-not (Test-Path -LiteralPath $InstallRoot -PathType Container) -or -not (Test-Path -LiteralPath $StateRoot -PathType Container)) {
        throw 'The v03 partial-install roots are missing; do not rerun an earlier installer.'
    }
    if (Test-Path -LiteralPath $ReceiptPath) { throw 'The v04 receipt already exists; preserve it and prepare a successor.' }
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
        throw 'A task with the target name already exists; preserve it for inspection instead of replacing it.'
    }
    if (Get-NetTCPConnection -LocalPort $GatewayPort -State Listen -ErrorAction SilentlyContinue) {
        throw "Gateway port $GatewayPort is already listening."
    }
    if (Get-NetTCPConnection -LocalPort $FakeV3Port -State Listen -ErrorAction SilentlyContinue) {
        throw "Synthetic downstream port $FakeV3Port has a listener; refusing possible unintended backend contact."
    }

    $binaryDestination = Join-Path $InstallRoot 'kammi-v3-reader-gateway.exe'
    $configPath = Join-Path $StateRoot 'config\gateway-config.json'
    $v3TokenPath = Join-Path $StateRoot 'secrets\synthetic-v3-token.txt'
    $auditPath = Join-Path $StateRoot 'audit\reader-audit.jsonl'
    $expectedInstallPaths = @($InstallRoot, $binaryDestination) | ForEach-Object { $_.TrimEnd('\') }
    $expectedStatePaths = @(
        $StateRoot,
        (Join-Path $StateRoot 'config'), $configPath,
        (Join-Path $StateRoot 'secrets'), $v3TokenPath,
        (Join-Path $StateRoot 'audit'), $auditPath,
        (Join-Path $StateRoot 'review')
    ) | ForEach-Object { $_.TrimEnd('\') }
    $actualInstallPaths = @($InstallRoot.TrimEnd('\')) + @(Get-ExpectedPaths -Root $InstallRoot)
    $actualStatePaths = @($StateRoot.TrimEnd('\')) + @(Get-ExpectedPaths -Root $StateRoot)
    if (@(Compare-Object -ReferenceObject $expectedInstallPaths -DifferenceObject $actualInstallPaths).Count -ne 0) {
        throw 'Install tree differs from exact staged v03 state; refusing to alter it.'
    }
    if (@(Compare-Object -ReferenceObject $expectedStatePaths -DifferenceObject $actualStatePaths).Count -ne 0) {
        throw 'State tree differs from exact staged v03 state; refusing to alter it.'
    }
    foreach ($path in @($actualInstallPaths) + @($actualStatePaths)) {
        if (([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "Reparse point in staged tree: $path"
        }
    }
    $SafeToWriteFailureReceipt = $true
    $installedHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $binaryDestination -ErrorAction Stop).Hash.ToLowerInvariant()
    $sourceHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $BinarySource -ErrorAction Stop).Hash.ToLowerInvariant()
    if ($installedHash -ne $ExpectedBinarySha256 -or $sourceHash -ne $ExpectedBinarySha256) {
        throw 'Staged binary does not match the accepted synthetic-boundary release.'
    }
    $tokenBytes = [IO.File]::ReadAllBytes($v3TokenPath)
    try {
        $expectedBytes = [Text.Encoding]::UTF8.GetBytes($SyntheticV3Token)
        try {
            if ([Convert]::ToBase64String($tokenBytes) -cne [Convert]::ToBase64String($expectedBytes)) {
                throw 'Staged downstream token is not the synthetic sentinel.'
            }
        } finally { [Array]::Clear($expectedBytes, 0, $expectedBytes.Length) }
    } finally { [Array]::Clear($tokenBytes, 0, $tokenBytes.Length) }
    if ((Get-Item -LiteralPath $auditPath -ErrorAction Stop).Length -ne 0) {
        throw 'Synthetic audit file is not empty; preserving it and refusing startup.'
    }
    $config = Get-Content -LiteralPath $configPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    $expectedClientHash = Get-Sha256Text -Text $SyntheticClientToken
    if ($config.bind -cne "127.0.0.1:$GatewayPort" -or
        $config.kammid_addr -cne "127.0.0.1:$FakeV3Port" -or
        $config.kammid_reader_token_file -cne $v3TokenPath -or
        $config.audit_log_file -cne $auditPath -or
        @($config.clients).Count -ne 1 -or
        $config.clients[0].client_id -cne 'synthetic-host-check' -or
        $config.clients[0].token_sha256 -cne $expectedClientHash -or
        $null -ne $config.v1_reader) {
        throw 'Staged config differs from exact synthetic loopback fixture.'
    }

    $FailureStage = 'scheduler_and_logon_policy_preflight'
    $scheduleService = Get-Service -Name Schedule -ErrorAction Stop
    if ($scheduleService.Status -ne 'Running') { throw 'Task Scheduler service is not running.' }
    $script:TaskService = New-Object -ComObject Schedule.Service
    $script:TaskService.Connect()
    $taskFolder = $script:TaskService.GetFolder('\')
    $rootDescriptor = $taskFolder.GetSecurityDescriptor(7)
    if ([string]::IsNullOrWhiteSpace([string]$rootDescriptor)) { throw 'Task Scheduler root security descriptor query returned empty data.' }
    $allLocalGroups = @(Get-LocalGroup -ErrorAction Stop)
    $memberGroupSids = @()
    foreach ($group in $allLocalGroups) {
        $members = @(Get-LocalGroupMember -Group $group.Name -ErrorAction Stop)
        if (@($members | Where-Object { $_.SID.Value -eq $identitySid }).Count -gt 0) {
            $memberGroupSids += $group.SID.Value
        }
    }
    $expectedGroupSids = @('S-1-5-32-545')
    if (@(Compare-Object -ReferenceObject ($memberGroupSids | Sort-Object) -DifferenceObject ($expectedGroupSids | Sort-Object)).Count -ne 0) {
        throw 'Dedicated account has unexpected direct local-group membership; refusing to guess effective batch-logon policy.'
    }
    $denyAccounts = @([KammiLsaRightsV04]::AccountsWithRight('SeDenyBatchLogonRight'))
    $policySids = @($identitySid, 'S-1-5-32-545', 'S-1-5-11', 'S-1-1-0') + $memberGroupSids
    $denyIntersection = @($policySids | Where-Object { $_ -in $denyAccounts } | Sort-Object -Unique)
    if ($denyIntersection.Count -gt 0) {
        throw ('SeDenyBatchLogonRight applies through SID(s): ' + ($denyIntersection -join ','))
    }
    $batchAccountsBefore = @([KammiLsaRightsV04]::AccountsWithRight('SeBatchLogonRight'))
    $batchRightInitiallyPresent = $identitySid -in $batchAccountsBefore
    if (-not $batchRightInitiallyPresent) {
        [KammiLsaRightsV04]::AddRight($identitySid, 'SeBatchLogonRight')
        $BatchRightAdded = $true
    }
    $batchAccountsAfter = @([KammiLsaRightsV04]::AccountsWithRight('SeBatchLogonRight'))
    if ($identitySid -notin $batchAccountsAfter) { throw 'SeBatchLogonRight did not verify for the dedicated SID.' }

    $FailureStage = 'protected_ownership_and_acl'
    Set-ProtectedDirectory -Path $InstallRoot -IdentitySid $identitySid -ServiceRights 'RX'
    Set-ProtectedDirectory -Path $StateRoot -IdentitySid $identitySid -ServiceRights 'RX' -PublicTraverse
    Set-ProtectedDirectory -Path (Join-Path $StateRoot 'config') -IdentitySid $identitySid -ServiceRights 'RX'
    Set-ProtectedDirectory -Path (Join-Path $StateRoot 'secrets') -IdentitySid $identitySid -ServiceRights 'RX'
    Set-ProtectedDirectory -Path (Join-Path $StateRoot 'audit') -IdentitySid $identitySid -ServiceRights 'RX'
    Set-ProtectedDirectory -Path (Join-Path $StateRoot 'review') -IdentitySid $identitySid -ServiceRights 'M' -PublicRead
    Set-ProtectedFile -Path $binaryDestination -IdentitySid $identitySid -ServiceRights 'RX'
    Set-ProtectedFile -Path $configPath -IdentitySid $identitySid -ServiceRights 'R'
    Set-ProtectedFile -Path $v3TokenPath -IdentitySid $identitySid -ServiceRights 'R'
    Set-ProtectedFile -Path $auditPath -IdentitySid $identitySid -ServiceRights '(R,AD)'
    $ownerPaths = @($actualInstallPaths) + @($actualStatePaths)
    foreach ($path in $ownerPaths) {
        $ownerSid = (Get-Acl -LiteralPath $path -ErrorAction Stop).GetOwner([Security.Principal.SecurityIdentifier]).Value
        if ($ownerSid -ne 'S-1-5-18') { throw "SYSTEM ownership mismatch at $path." }
    }

    $FailureStage = 'task_definition_validation'
    $accountId = "$env:COMPUTERNAME\$AccountName"
    $definition = Get-TaskDefinition -UserId $accountId -BinaryPath $binaryDestination -ConfigPath $configPath
    $RandomBytes = New-Object byte[] 48
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($RandomBytes); $PlainPassword = [Convert]::ToBase64String($RandomBytes) }
    finally { $rng.Dispose(); [Array]::Clear($RandomBytes, 0, $RandomBytes.Length) }
    $SecurePassword = ConvertTo-SecureString $PlainPassword -AsPlainText -Force
    Set-LocalUser -Name $AccountName -Password $SecurePassword -ErrorAction Stop
    $PasswordRotated = $true
    $sddlSummary = Get-TaskDescriptorSummary -Sddl $TaskSddl
    if (-not $sddlSummary.Exact) { throw 'Protected task SDDL failed local validation.' }
    try {
        $null = $taskFolder.RegisterTaskDefinition($TaskName, $definition, 1, $accountId, $PlainPassword, 2, $TaskSddl)
    } catch {
        $hr = $_.Exception.HResult
        throw ("Task Scheduler validate-only failed; HRESULT 0x{0:X8}." -f ($hr -band 0xffffffff))
    }

    $FailureStage = 'task_registration'
    try {
        $registeredTask = $taskFolder.RegisterTaskDefinition($TaskName, $definition, 18, $accountId, $PlainPassword, 2, $TaskSddl)
    } catch {
        $hr = $_.Exception.HResult
        throw ("Task Scheduler create failed; HRESULT 0x{0:X8}. No task replacement was attempted." -f ($hr -band 0xffffffff))
    }
    $PlainPassword = $null
    $SecurePassword.Dispose()
    $SecurePassword = $null

    $FailureStage = 'task_start_and_synthetic_runtime_checks'
    $taskSddlObserved = [string]$registeredTask.GetSecurityDescriptor(7)
    $taskDescriptor = Get-TaskDescriptorSummary -Sddl $taskSddlObserved
    if (-not $taskDescriptor.Exact) { throw 'Registered task owner/DACL differs from SYSTEM+Administrators.' }
    $null = $registeredTask.Run($null)
    $health = $null
    for ($attempt = 0; $attempt -lt 30; $attempt++) {
        Start-Sleep -Seconds 1
        try { $health = Invoke-RestMethod -Uri "http://127.0.0.1:$GatewayPort/health" -TimeoutSec 2; break } catch { }
    }
    if ($health.status -ne 'ok') { throw 'Synthetic gateway failed to become healthy on loopback.' }
    $listener = @(Get-NetTCPConnection -LocalPort $GatewayPort -State Listen -ErrorAction Stop)
    if ($listener.Count -ne 1 -or $listener[0].LocalAddress -ne '127.0.0.1') {
        throw 'Gateway listener was not exactly one IPv4 loopback socket.'
    }
    $processId = [int]$listener[0].OwningProcess
    $process = Get-CimInstance Win32_Process -Filter "ProcessId=$processId" -ErrorAction Stop
    $owner = $process.GetOwnerSid()
    if ($owner.ReturnValue -ne 0 -or $owner.Sid -ne $identitySid) {
        throw 'Gateway process owner SID differs from dedicated standard identity.'
    }
    if ((Get-HttpStatus -Url "http://127.0.0.1:$FakeV3Port/") -ne 0) {
        throw 'Synthetic downstream endpoint unexpectedly responded; stopping qualification.'
    }
    $missingAuth = Invoke-McpDiscoveryProbe -BearerToken $null
    $invalidAuth = Invoke-McpDiscoveryProbe -BearerToken 'synthetic-invalid-token-never-authorized'
    $validAuth = Invoke-McpDiscoveryProbe -BearerToken $SyntheticClientToken
    if ($missingAuth.StatusCode -ne 401 -or $invalidAuth.StatusCode -ne 401) {
        throw 'Gateway failed missing/invalid synthetic bearer rejection.'
    }
    if ($validAuth.StatusCode -ne 200) { throw 'Valid synthetic bearer failed discovery probe.' }
    $discovery = $validAuth.Body | ConvertFrom-Json -ErrorAction Stop
    if ($discovery.result.resultType -ne 'complete') { throw 'Authenticated synthetic discovery response is incomplete.' }
    if (-not (Test-AuditChain -Path $auditPath)) { throw 'Two-entry synthetic denial audit chain failed verification.' }
    $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
    if ($task.State -ne 'Running' -or $task.Principal.UserId -ne $accountId -or
        $task.Principal.LogonType -ne 'S4U' -or $task.Principal.RunLevel -ne 'Limited') {
        throw 'Registered task principal, S4U logon, run level, or running state mismatch.'
    }
    $taskXmlHash = Get-Sha256Text -Text (Export-ScheduledTask -TaskName $TaskName)

    $FailureStage = 'success_receipt'
    Write-Receipt -Status 'HOST_IDENTITY_SYNTHETIC_RUNNING_OWNER_DENIAL_PROBE_PENDING' -Data @{
        account_name = $accountId
        account_sid = $identitySid
        account_is_administrator = $false
        task_name = $TaskName
        task_logon_type = 'S4U'
        task_run_level = 'Limited'
        task_dacl_sddl = $taskSddlObserved
        task_dacl_owner_sid = $taskDescriptor.OwnerSid
        task_dacl_protected = $taskDescriptor.ProtectedDacl
        task_dacl_exact = $taskDescriptor.Exact
        task_xml_sha256 = $taskXmlHash
        batch_logon_right_present_before = $batchRightInitiallyPresent
        batch_logon_right_present_after = ($identitySid -in $batchAccountsAfter)
        batch_logon_right_added_by_v04 = $BatchRightAdded
        account_password_rotated_by_v04 = $PasswordRotated
        batch_logon_deny_sid_intersection = @()
        task_scheduler_service = 'Running'
        task_scheduler_root_descriptor_query = 'PASS'
        task_definition_validate_only = 'PASS'
        binary_sha256 = $installedHash
        binary_path = $binaryDestination
        config_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $configPath).Hash.ToLowerInvariant()
        system_owner_verified_for_all_staged_paths = $true
        staged_path_count = $ownerPaths.Count
        listener_address = $listener[0].LocalAddress
        listener_port = $listener[0].LocalPort
        listener_process_id = $processId
        listener_owner_sid = $owner.Sid
        health_status = [string]$health.status
        missing_auth_status = $missingAuth.StatusCode
        invalid_auth_status = $invalidAuth.StatusCode
        valid_synthetic_auth_status = $validAuth.StatusCode
        valid_discovery_result_type = [string]$discovery.result.resultType
        audit_entry_count = 2
        audit_hash_chain_verified = $true
        audit_content_policy = 'identity, operation, outcome and hashes only; no query, artifact text, or bearer values'
        audit_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $auditPath).Hash.ToLowerInvariant()
        synthetic_downstream_listener = 'absent'
        v1_reader_configured = $false
        live_daemon_contacted = $false
        external_tunnel_enabled = $false
        owner_denial_probe = 'pending'
    }
    $ReceiptWritten = $true
    Write-Host "Synthetic v04 identity qualification ran. Receipt: $ReceiptPath"
    Write-Host 'Run Test-ReaderGatewayOwnerDenial-v03.ps1 from ordinary shuga PowerShell next.'
}
catch {
    $caught = $_
    $hr = $caught.Exception.HResult
    $data = @{
        failure_stage = $FailureStage
        failure_hresult = ('0x{0:X8}' -f ($hr -band 0xffffffff))
        failure_type = $caught.Exception.GetType().FullName
        failure_message = [string]$caught.Exception.Message
        account_sid = $ExpectedAccountSid
        task_name = $TaskName
        batch_logon_right_added_by_v04 = $BatchRightAdded
        account_password_rotated_by_v04 = $PasswordRotated
        task_created_or_running_may_be_partial = ($FailureStage -in @('task_registration', 'task_start_and_synthetic_runtime_checks', 'success_receipt'))
        live_daemon_contacted = $false
        v1_reader_configured = $false
        external_tunnel_enabled = $false
    }
    if (-not $ReceiptWritten -and $SafeToWriteFailureReceipt -and
        (Test-Path -LiteralPath (Join-Path $StateRoot 'review'))) {
        try {
            if (-not (Test-Path -LiteralPath $ReceiptPath)) {
                Write-Receipt -Status 'HOST_IDENTITY_V04_FAILED_PRESERVE_PARTIAL_STATE' -Data $data
                $ReceiptWritten = $true
            }
        } catch { Write-Warning 'Could not write create-only v04 failure receipt; preserve the console error and partial state.' }
    }
    throw
}
finally {
    if ($null -ne $RandomBytes -and $RandomBytes.Length -gt 0) { [Array]::Clear($RandomBytes, 0, $RandomBytes.Length) }
    if ($null -ne $SecurePassword) { $SecurePassword.Dispose() }
    $PlainPassword = $null
}
