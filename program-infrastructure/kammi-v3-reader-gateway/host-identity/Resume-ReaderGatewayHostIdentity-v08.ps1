[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$AccountName = 'KammiV3ReaderGateway'
$IdentitySid = 'S-1-5-21-1437352242-3184704396-2143392977-1014'
$TaskName = 'KammiV3ReaderGateway-Synthetic-v01'
$InstallRoot = 'C:\Program Files\KammiV3ReaderGateway-v01'
$StateRoot = 'C:\ProgramData\KammiV3ReaderGateway-v01'
$BinaryPath = Join-Path $InstallRoot 'kammi-v3-reader-gateway.exe'
$ConfigPath = Join-Path $StateRoot 'config\gateway-config.json'
$V3TokenPath = Join-Path $StateRoot 'secrets\synthetic-v3-token.txt'
$AuditPath = Join-Path $StateRoot 'audit\reader-audit.jsonl'
$V06ReceiptPath = Join-Path $StateRoot 'review\host-identity-install-receipt-v06.json'
$DiagnosticReceiptPath = Join-Path $StateRoot 'review\startup-diagnostic-v02.json'
$ReceiptPath = Join-Path $StateRoot 'review\host-identity-install-receipt-v08.json'
$ExpectedV06ReceiptSha256 = 'dda0f16c18fa46cb679e0913c6689b02c79241cb6bcb196131b98846f2918af9'
$ExpectedBinarySha256 = '44a11454be197b60c34c92558bbce89d09628a5628eb36f6f90584f370fd9208'
$GatewayPort = 4194
$FakeV3Port = 4197
$SyntheticClientToken = 'SYNTHETIC-ONLY-NOT-REUSE-READER-GATEWAY-CLIENT-TOKEN-2026'
$SyntheticV3Token = 'synthetic-v3-no-live-daemon-token'
$OriginalAuditMask = 0x0012008D
$AppendAuditMask = 0x0012019D
$TaskSddl = 'O:BAG:SYD:P(A;;FA;;;SY)(A;;FA;;;BA)'
$TaskXmlSha256Before = $null
$AuditSha256Before = $null
$AuditLengthBefore = $null
$DiagnosticReceiptSha256 = $null
$FailureStage = 'preflight'
$SafeToWriteReceipt = $false
$ReceiptWritten = $false

function Assert-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run this continuation from 64-bit Administrator Windows PowerShell 5.1.'
    }
}

function Get-Sha256Text {
    param([Parameter(Mandatory)][string]$Text)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)) | ForEach-Object { $_.ToString('x2') }) }
    finally { $sha.Dispose() }
}

function Invoke-Icacls {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$Arguments)
    & "$env:SystemRoot\System32\icacls.exe" $Path @Arguments | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls failed for $Path (exit $LASTEXITCODE)." }
}

function Set-SystemOwner {
    param([Parameter(Mandatory)][string]$Path)
    Invoke-Icacls -Path $Path -Arguments @('/setowner', '*S-1-5-18')
    $owner = (Get-Acl -LiteralPath $Path -ErrorAction Stop).GetOwner([Security.Principal.SecurityIdentifier]).Value
    if ($owner -ne 'S-1-5-18') { throw "SYSTEM ownership verification failed for $Path." }
}

function Set-AuditAppendAcl {
    Set-SystemOwner -Path $AuditPath
    Invoke-Icacls -Path $AuditPath -Arguments @(
        '/inheritance:r', '/grant:r',
        '*S-1-5-18:F', '*S-1-5-32-544:F', ('*' + $IdentitySid + ':(R,AD,WA,WEA)')
    )
}

function Get-ExactDaclResult {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$ExpectedOwnerSid,
        [Parameter(Mandatory)][hashtable]$ExpectedMasks
    )
    $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop
    $ownerSid = $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
    $descriptor = [Security.AccessControl.RawSecurityDescriptor]::new($acl.Sddl)
    $protected = (([int]$descriptor.ControlFlags -band [int][Security.AccessControl.ControlFlags]::DiscretionaryAclProtected) -ne 0)
    $actual = @{}
    $unexpected = $false
    foreach ($ace in $descriptor.DiscretionaryAcl) {
        if ($ace -isnot [Security.AccessControl.QualifiedAce] -or
            $ace.AceQualifier -ne [Security.AccessControl.AceQualifier]::AccessAllowed -or
            (([int]$ace.AceFlags -band [int][Security.AccessControl.AceFlags]::Inherited) -ne 0)) {
            $unexpected = $true
            continue
        }
        $sid = $ace.SecurityIdentifier.Value
        if ($actual.ContainsKey($sid)) { $unexpected = $true }
        $actual[$sid] = [int]$ace.AccessMask
    }
    $expected = @{}
    foreach ($key in $ExpectedMasks.Keys) { $expected[[string]$key] = [int]$ExpectedMasks[$key] }
    $same = $actual.Count -eq $expected.Count
    foreach ($key in $expected.Keys) {
        if (-not $actual.ContainsKey($key) -or $actual[$key] -ne $expected[$key]) { $same = $false }
    }
    return [pscustomobject]@{
        OwnerSid = $ownerSid
        ProtectedDacl = $protected
        Exact = ($ownerSid -eq $ExpectedOwnerSid -and $protected -and -not $unexpected -and $same)
        GatewayMask = if ($actual.ContainsKey($IdentitySid)) { '0x{0:X8}' -f $actual[$IdentitySid] } else { $null }
        Sddl = $acl.Sddl
    }
}

function Get-TaskDaclResult {
    param([Parameter(Mandatory)][string]$Sddl)
    $descriptor = [Security.AccessControl.RawSecurityDescriptor]::new($Sddl)
    $actual = @{}
    $unexpected = $false
    foreach ($ace in $descriptor.DiscretionaryAcl) {
        if ($ace -isnot [Security.AccessControl.QualifiedAce] -or
            $ace.AceQualifier -ne [Security.AccessControl.AceQualifier]::AccessAllowed -or
            (([int]$ace.AceFlags -band [int][Security.AccessControl.AceFlags]::Inherited) -ne 0)) {
            $unexpected = $true
            continue
        }
        $sid = $ace.SecurityIdentifier.Value
        if ($actual.ContainsKey($sid) -or [int]$ace.AccessMask -ne 0x001F01FF) { $unexpected = $true }
        $actual[$sid] = [int]$ace.AccessMask
    }
    $ownerSid = if ($null -eq $descriptor.Owner) { '' } else { $descriptor.Owner.Value }
    $protected = (([int]$descriptor.ControlFlags -band [int][Security.AccessControl.ControlFlags]::DiscretionaryAclProtected) -ne 0)
    $exact = $protected -and $ownerSid -eq 'S-1-5-32-544' -and -not $unexpected -and
        (@($actual.Keys | Sort-Object) -join ',') -ceq 'S-1-5-18,S-1-5-32-544'
    return [pscustomobject]@{ OwnerSid = $ownerSid; ProtectedDacl = $protected; Exact = $exact; Sddl = $Sddl }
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
        if ($null -ne $_.Exception.Response) { return [pscustomobject]@{ StatusCode = [int]$_.Exception.Response.StatusCode; Body = '' } }
        return [pscustomobject]@{ StatusCode = 0; Body = '' }
    }
}

function Write-Receipt {
    param([Parameter(Mandatory)][hashtable]$Data, [Parameter(Mandatory)][string]$Status)
    if (Test-Path -LiteralPath $ReceiptPath) { throw 'The v08 receipt already exists; preserving it.' }
    $receipt = [ordered]@{
        receipt_id = 'KAMMI_V3_READER_HOST_IDENTITY_SYNTHETIC_V08'
        status = $Status
        observed_utc = [DateTime]::UtcNow.ToString('o')
        v06_receipt_sha256 = $ExpectedV06ReceiptSha256
        scope = 'synthetic loopback startup repair only; no live V1/V3 credential, research vault, protected panel, or remote ingress'
    }
    foreach ($entry in $Data.GetEnumerator()) { $receipt[$entry.Key] = $entry.Value }
    [IO.File]::WriteAllText($ReceiptPath, ($receipt | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    Set-SystemOwner -Path $ReceiptPath
    Invoke-Icacls -Path $ReceiptPath -Arguments @('/inheritance:r', '/grant:r', '*S-1-5-18:F', '*S-1-5-32-544:F', ('*' + $IdentitySid + ':R'), '*S-1-5-32-545:R')
}

try {
    $FailureStage = 'administrator_and_predecessor_receipt'
    if ($PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or -not [Environment]::Is64BitProcess) {
        throw 'Use 64-bit Windows PowerShell 5.1 (Desktop edition).'
    }
    Assert-Administrator
    if (Test-Path -LiteralPath $ReceiptPath) { throw 'The v08 receipt already exists; preserve the prior attempt.' }
    if (-not (Test-Path -LiteralPath $V06ReceiptPath -PathType Leaf) -or
        (Get-FileHash -Algorithm SHA256 -LiteralPath $V06ReceiptPath).Hash.ToLowerInvariant() -cne $ExpectedV06ReceiptSha256) {
        throw 'The preserved v06 failure receipt is missing or changed.'
    }
    $v06 = Get-Content -LiteralPath $V06ReceiptPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if ($v06.receipt_id -cne 'KAMMI_V3_READER_HOST_IDENTITY_SYNTHETIC_V06' -or
        $v06.status -cne 'HOST_IDENTITY_V06_FAILED_PRESERVE_PARTIAL_STATE' -or
        $v06.failure_stage -cne 'task_start_and_synthetic_runtime_checks' -or
        $v06.failure_message -cne 'Synthetic gateway failed to become healthy on loopback.' -or
        $v06.live_daemon_contacted -ne $false -or $v06.v1_reader_configured -ne $false) {
        throw 'The predecessor receipt is not the expected v06 synthetic startup failure.'
    }
    if (-not (Test-Path -LiteralPath $DiagnosticReceiptPath -PathType Leaf)) {
        throw 'The protected startup diagnostic receipt (startup-diagnostic-v02.json) is missing; run Capture-ReaderGatewayStartupError-v02.ps1 first.'
    }
    $diagnostic = Get-Content -LiteralPath $DiagnosticReceiptPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if ($diagnostic.receipt_id -cne 'KAMMI_V3_READER_STARTUP_DIAGNOSTIC_V02' -or
        $diagnostic.status -cne 'GATEWAY_PROCESS_EXITED_1' -or
        $diagnostic.diagnostic_task_result -cne '0x00000001' -or
        $diagnostic.stderr_sha256 -notmatch '^[0-9a-f]{64}$' -or
        $diagnostic.live_daemon_contacted -ne $false -or
        $diagnostic.v1_reader_configured -ne $false -or
        $diagnostic.external_tunnel_enabled -ne $false) {
        throw 'The startup diagnostic receipt does not bind the reported synthetic exit-1 result.'
    }
    $DiagnosticReceiptSha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $DiagnosticReceiptPath).Hash.ToLowerInvariant()

    $FailureStage = 'fixture_and_identity_preflight'
    $user = Get-LocalUser -Name $AccountName -ErrorAction Stop
    if ($user.SID.Value -ne $IdentitySid -or -not $user.Enabled) { throw 'Dedicated gateway account identity or enabled state changed.' }
    $adminGroup = Get-LocalGroup -SID ([Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))
    $adminMembers = @(Get-LocalGroupMember -Group $adminGroup.Name -ErrorAction Stop | ForEach-Object { $_.SID.Value })
    if ($IdentitySid -in $adminMembers) { throw 'Gateway account is an Administrator; refusing the synthetic repair.' }
    foreach ($path in @($InstallRoot, $BinaryPath, $StateRoot, (Join-Path $StateRoot 'config'), $ConfigPath,
            (Join-Path $StateRoot 'secrets'), $V3TokenPath, (Join-Path $StateRoot 'audit'), $AuditPath)) {
        if (-not (Test-Path -LiteralPath $path) -or
            ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "Missing or reparse-point path in the pinned synthetic tree: $path"
        }
    }
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $BinaryPath).Hash.ToLowerInvariant() -cne $ExpectedBinarySha256) {
        throw 'Installed gateway binary no longer matches the frozen release identity.'
    }
    $config = Get-Content -LiteralPath $ConfigPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    $expectedClientHash = Get-Sha256Text -Text $SyntheticClientToken
    if ($config.bind -cne "127.0.0.1:$GatewayPort" -or
        $config.kammid_addr -cne "127.0.0.1:$FakeV3Port" -or
        $config.kammid_reader_token_file -cne $V3TokenPath -or
        $config.audit_log_file -cne $AuditPath -or
        @($config.clients).Count -ne 1 -or
        $config.clients[0].client_id -cne 'synthetic-host-check' -or
        $config.clients[0].token_sha256 -cne $expectedClientHash -or
        $null -ne $config.v1_reader) {
        throw 'Gateway config is not the exact synthetic loopback-only, V1-disabled fixture.'
    }
    $tokenBytes = [IO.File]::ReadAllBytes($V3TokenPath)
    try {
        $expectedTokenBytes = [Text.Encoding]::UTF8.GetBytes($SyntheticV3Token)
        try {
            if ([Convert]::ToBase64String($tokenBytes) -cne [Convert]::ToBase64String($expectedTokenBytes)) {
                throw 'Backend token is not the synthetic sentinel; refusing to run the gateway.'
            }
        } finally { [Array]::Clear($expectedTokenBytes, 0, $expectedTokenBytes.Length) }
    } finally { [Array]::Clear($tokenBytes, 0, $tokenBytes.Length) }
    $AuditLengthBefore = (Get-Item -LiteralPath $AuditPath -ErrorAction Stop).Length
    $AuditSha256Before = (Get-FileHash -Algorithm SHA256 -LiteralPath $AuditPath).Hash.ToLowerInvariant()
    if ($AuditLengthBefore -ne 0) { throw 'Synthetic audit log is nonempty; preserve it and do not replay probes.' }

    $FailureStage = 'existing_task_and_access_preflight'
    $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
    $taskInfo = Get-ScheduledTaskInfo -TaskName $TaskName -ErrorAction Stop
    $accountId = "$env:COMPUTERNAME\$AccountName"
    $taskUserId = [string]$task.Principal.UserId
    if (-not $task.Settings.Enabled -or [string]$task.State -eq 'Running' -or
        ($taskUserId -ne $AccountName -and $taskUserId -ne $accountId -and $taskUserId -ne $IdentitySid) -or
        [string]$task.Principal.LogonType -ne 'S4U' -or [string]$task.Principal.RunLevel -ne 'Limited' -or
        $taskInfo.LastTaskResult -ne 1) {
        throw ("Existing task is not the inspected v06 S4U/limited exit-1 state; preserving it (Settings.Enabled={0}, State={1}, LogonType={2}, RunLevel={3}, UserId={4}, LastTaskResult={5})." -f $task.Settings.Enabled, $task.State, $task.Principal.LogonType, $task.Principal.RunLevel, $taskUserId, $taskInfo.LastTaskResult)
    }
    if (@($task.Actions).Count -ne 1 -or
        [IO.Path]::GetFullPath([string]$task.Actions[0].Execute) -cne [IO.Path]::GetFullPath($BinaryPath) -or
        [string]$task.Actions[0].Arguments -cne ('--config "' + $ConfigPath + '"') -or
        [IO.Path]::GetFullPath([string]$task.Actions[0].WorkingDirectory) -cne [IO.Path]::GetFullPath($InstallRoot)) {
        throw 'Existing task action differs from the pinned binary/config/working-directory contract.'
    }
    $TaskService = New-Object -ComObject Schedule.Service
    $TaskService.Connect()
    $TaskFolder = $TaskService.GetFolder('\')
    $registeredTask = $TaskFolder.GetTask($TaskName)
    $taskDacl = Get-TaskDaclResult -Sddl ([string]$registeredTask.GetSecurityDescriptor(7))
    if (-not $taskDacl.Exact) { throw 'Existing task DACL is not the protected SYSTEM/Administrators descriptor.' }
    $TaskXmlSha256Before = Get-Sha256Text -Text (Export-ScheduledTask -TaskName $TaskName)
    if (@(Get-CimInstance Win32_Process -Filter "Name='kammi-v3-reader-gateway.exe'" -ErrorAction SilentlyContinue).Count -gt 0) {
        throw 'A gateway process is already present; refusing to start a second copy.'
    }
    foreach ($port in @($GatewayPort, $FakeV3Port)) {
        if (@(Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue).Count -gt 0) {
            throw "Port $port already has a listener; refusing the controlled synthetic restart."
        }
    }
    $oldAuditAcl = Get-ExactDaclResult -Path $AuditPath -ExpectedOwnerSid 'S-1-5-18' -ExpectedMasks @{
        'S-1-5-18' = 0x001F01FF
        'S-1-5-32-544' = 0x001F01FF
        $IdentitySid = $OriginalAuditMask
    }
    if (-not $oldAuditAcl.Exact) { throw "Audit file DACL is not the exact preserved v06 read-plus-append ACL (observed gateway mask=$($oldAuditAcl.GatewayMask))." }

    $SafeToWriteReceipt = $true
    $FailureStage = 'append_only_audit_acl_repair'
    Set-AuditAppendAcl
    $newAuditAcl = Get-ExactDaclResult -Path $AuditPath -ExpectedOwnerSid 'S-1-5-18' -ExpectedMasks @{
        'S-1-5-18' = 0x001F01FF
        'S-1-5-32-544' = 0x001F01FF
        $IdentitySid = $AppendAuditMask
    }
    if (-not $newAuditAcl.Exact) { throw "Repaired audit DACL does not exactly equal read, append, and write-attributes rights (observed gateway mask=$($newAuditAcl.GatewayMask))." }
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $AuditPath).Hash.ToLowerInvariant() -cne $AuditSha256Before -or
        (Get-Item -LiteralPath $AuditPath).Length -ne $AuditLengthBefore) {
        throw 'Audit file bytes changed during the ACL-only repair.'
    }

    $FailureStage = 'start_existing_task_and_synthetic_runtime_checks'
    $null = $registeredTask.Run($null)
    $health = $null
    for ($attempt = 0; $attempt -lt 45; $attempt++) {
        Start-Sleep -Seconds 1
        try { $health = Invoke-RestMethod -Uri "http://127.0.0.1:$GatewayPort/health" -TimeoutSec 2; break } catch { }
    }
    if ($null -eq $health -or $health.status -ne 'ok') { throw 'Gateway did not become healthy on its configured loopback listener after the append-only ACL repair.' }
    $listener = @(Get-NetTCPConnection -LocalPort $GatewayPort -State Listen -ErrorAction Stop)
    if ($listener.Count -ne 1 -or $listener[0].LocalAddress -ne '127.0.0.1') { throw 'Gateway listener is not exactly one IPv4 loopback socket.' }
    $processId = [int]$listener[0].OwningProcess
    $process = Get-CimInstance Win32_Process -Filter "ProcessId=$processId" -ErrorAction Stop
    $processOwner = Invoke-CimMethod -InputObject $process -MethodName GetOwnerSid -ErrorAction Stop
    if ($processOwner.ReturnValue -ne 0 -or $processOwner.Sid -ne $IdentitySid) {
        throw "Gateway listener process is not owned by the dedicated standard identity (RV=$($processOwner.ReturnValue), Sid=$($processOwner.Sid))."
    }
    if (@(Get-NetTCPConnection -LocalPort $FakeV3Port -State Listen -ErrorAction SilentlyContinue).Count -gt 0) {
        throw 'Synthetic fake-backend port unexpectedly acquired a listener.'
    }
    $missingAuth = Invoke-McpDiscoveryProbe -BearerToken $null
    $invalidAuth = Invoke-McpDiscoveryProbe -BearerToken 'synthetic-invalid-token-never-authorized'
    $validAuth = Invoke-McpDiscoveryProbe -BearerToken $SyntheticClientToken
    if ($missingAuth.StatusCode -ne 401 -or $invalidAuth.StatusCode -ne 401) { throw 'Missing or invalid synthetic bearer was not rejected with HTTP 401.' }
    if ($validAuth.StatusCode -ne 200) { throw "Valid synthetic bearer did not receive HTTP 200 (got $($validAuth.StatusCode))." }
    $discovery = $validAuth.Body | ConvertFrom-Json -ErrorAction Stop
    if ($discovery.result.resultType -ne 'complete') { throw 'Authenticated synthetic discovery response was incomplete.' }
    if (-not (Test-AuditChain -Path $AuditPath)) { throw 'Expected two-entry synthetic denial audit chain failed verification.' }
    $newAuditAcl = Get-ExactDaclResult -Path $AuditPath -ExpectedOwnerSid 'S-1-5-18' -ExpectedMasks @{
        'S-1-5-18' = 0x001F01FF
        'S-1-5-32-544' = 0x001F01FF
        $IdentitySid = $AppendAuditMask
    }
    if (-not $newAuditAcl.Exact) { throw 'Gateway startup or probes changed the append-only audit ACL.' }
    $taskAfter = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
    $TaskXmlSha256After = Get-Sha256Text -Text (Export-ScheduledTask -TaskName $TaskName)
    $registeredTaskAfter = $TaskFolder.GetTask($TaskName)
    $taskDaclAfter = Get-TaskDaclResult -Sddl ([string]$registeredTaskAfter.GetSecurityDescriptor(7))
    if ([string]$taskAfter.State -ne 'Running' -or -not $taskDaclAfter.Exact -or $TaskXmlSha256After -cne $TaskXmlSha256Before) {
        throw 'Existing task identity, DACL, state, or task XML changed unexpectedly.'
    }

    $FailureStage = 'write_v08_receipt'
    Write-Receipt -Status 'HOST_IDENTITY_SYNTHETIC_RUNNING_OWNER_DENIAL_PROBE_PENDING' -Data @{
        v06_failure_receipt_sha256 = $ExpectedV06ReceiptSha256
        startup_diagnostic_receipt_path = $DiagnosticReceiptPath
        startup_diagnostic_receipt_sha256 = $DiagnosticReceiptSha256
        startup_error_class = 'audit append open denied; exact diagnostic captured in protected startup receipt v02'
        binary_sha256 = $ExpectedBinarySha256
        config_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $ConfigPath).Hash.ToLowerInvariant()
        account_name = $accountId
        account_sid = $IdentitySid
        account_is_administrator = $false
        task_name = $TaskName
        task_logon_type = 'S4U'
        task_run_level = 'Limited'
        task_dacl_exact = $taskDaclAfter.Exact
        task_dacl_owner_sid = $taskDaclAfter.OwnerSid
        task_dacl_sddl = $taskDaclAfter.Sddl
        task_xml_sha256_before = $TaskXmlSha256Before
        task_xml_sha256_after = $TaskXmlSha256After
        task_xml_unchanged = ($TaskXmlSha256After -ceq $TaskXmlSha256Before)
        audit_file_owner_sid = $newAuditAcl.OwnerSid
        audit_dacl_protected = $newAuditAcl.ProtectedDacl
        audit_dacl_exact = $newAuditAcl.Exact
        audit_gateway_mask_before = '0x{0:X8}' -f $OriginalAuditMask
        audit_gateway_mask_after = '0x{0:X8}' -f $AppendAuditMask
        audit_file_sha256_before = $AuditSha256Before
        audit_file_bytes_before = $AuditLengthBefore
        audit_append_chain_verified = $true
        audit_entry_count = 2
        health_status = [string]$health.status
        listener_address = [string]$listener[0].LocalAddress
        listener_port = [int]$listener[0].LocalPort
        listener_process_id = $processId
        listener_process_creation_date = ([DateTime]$process.CreationDate).ToUniversalTime().ToString('o')
        listener_owner_sid = $processOwner.Sid
        missing_auth_status = $missingAuth.StatusCode
        invalid_auth_status = $invalidAuth.StatusCode
        valid_synthetic_auth_status = $validAuth.StatusCode
        valid_discovery_result_type = [string]$discovery.result.resultType
        synthetic_backend_listener = 'absent'
        v1_reader_configured = $false
        live_daemon_contacted = $false
        external_tunnel_enabled = $false
        protected_evaluation_accessed = $false
        owner_denial_probe = 'pending; run from ordinary non-elevated shuga account'
        process_handle_denial = 'not tested by this continuation'
        outbound_egress_isolation = 'not established'
    }
    $ReceiptWritten = $true
    Write-Host "Synthetic gateway started and auth probes passed. v08 receipt: $ReceiptPath"
    Write-Host 'Run Test-ReaderGatewayOwnerDenial-v08.ps1 from ordinary, non-elevated shuga PowerShell next.'
}
catch {
    $caught = $_
    Write-Error ("v08 stopped at {0}: {1}; HRESULT 0x{2:X8}" -f $FailureStage, $caught.Exception.Message, ($caught.Exception.HResult -band 0xffffffff))
    if ($SafeToWriteReceipt -and -not $ReceiptWritten -and -not (Test-Path -LiteralPath $ReceiptPath)) {
        try {
            Write-Receipt -Status 'HOST_IDENTITY_V08_FAILED_PRESERVE_PARTIAL_STATE' -Data @{
                failure_stage = $FailureStage
                failure_type = $caught.Exception.GetType().FullName
                failure_message = [string]$caught.Exception.Message
                failure_hresult = '0x{0:X8}' -f ($caught.Exception.HResult -band 0xffffffff)
                v06_failure_receipt_sha256 = $ExpectedV06ReceiptSha256
                startup_diagnostic_receipt_sha256 = $DiagnosticReceiptSha256
                binary_sha256 = $ExpectedBinarySha256
                audit_file_sha256_before = $AuditSha256Before
                audit_file_bytes_before = $AuditLengthBefore
                live_daemon_contacted = $false
                v1_reader_configured = $false
                external_tunnel_enabled = $false
            }
        } catch { Write-Warning 'Could not write the create-only v08 failure receipt; preserve console output and all partial state.' }
    }
    throw
}
