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

function Assert-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run this continuation from an Administrator PowerShell window.'
    }
}

function Invoke-Icacls {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$Rules)
    & "$env:SystemRoot\System32\icacls.exe" $Path /inheritance:r /grant:r $Rules | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not apply protected ACL to $Path (icacls exit $LASTEXITCODE)." }
}

function Set-ProtectedDirectory {
    param([string]$Path, [string]$IdentitySid, [string]$ServiceRights, [switch]$PublicRead, [switch]$PublicTraverse)
    $rules = @(
        '*S-1-5-18:(OI)(CI)F',
        '*S-1-5-32-544:(OI)(CI)F',
        "*$IdentitySid`:(OI)(CI)$ServiceRights"
    )
    if ($PublicRead) { $rules += '*S-1-5-32-545:(OI)(CI)RX' }
    if ($PublicTraverse) { $rules += '*S-1-5-32-545:RX' }
    Invoke-Icacls -Path $Path -Rules $rules
}

function Set-ProtectedFile {
    param([string]$Path, [string]$IdentitySid, [string]$ServiceRights)
    Invoke-Icacls -Path $Path -Rules @(
        '*S-1-5-18:F',
        '*S-1-5-32-544:F',
        "*$IdentitySid`:$ServiceRights"
    )
}

function Get-Sha256Text {
    param([string]$Text)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        return -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)) | ForEach-Object { $_.ToString('x2') })
    } finally {
        $sha.Dispose()
    }
}

function Invoke-McpDiscoveryProbe {
    param([string]$BearerToken)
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
        if ($null -ne $response) {
            return [pscustomobject]@{ StatusCode = [int]$response.StatusCode; Body = '' }
        }
        return [pscustomobject]@{ StatusCode = 0; Body = '' }
    }
}

function Test-AuditChain {
    param([string]$Path)
    $lines = @(Get-Content -LiteralPath $Path -ErrorAction Stop)
    $previous = '0' * 64
    $sequence = 1
    foreach ($raw in $lines) {
        if ([string]::IsNullOrWhiteSpace($raw)) { return $false }
        $entry = $raw | ConvertFrom-Json -ErrorAction Stop
        $keys = @($entry.PSObject.Properties.Name | Sort-Object)
        $expectedKeys = @('client_id', 'entry_sha256', 'operation', 'outcome', 'previous_sha256', 'sequence', 'timestamp_ms') | Sort-Object
        $keyDifferences = @(Compare-Object -ReferenceObject $expectedKeys -DifferenceObject $keys)
        if ($keyDifferences.Count -ne 0) { return $false }
        if ([int64]$entry.sequence -ne $sequence -or [string]$entry.previous_sha256 -cne $previous) { return $false }
        if ([string]$entry.client_id -cne 'anonymous' -or [string]$entry.operation -cne 'authenticate' -or [string]$entry.outcome -cne 'denied') { return $false }
        $canonical = '{"sequence":' + [string]$entry.sequence + ',"timestamp_ms":' + [string]$entry.timestamp_ms + ',"client_id":"' + [string]$entry.client_id + '","operation":"' + [string]$entry.operation + '","outcome":"' + [string]$entry.outcome + '","previous_sha256":"' + [string]$entry.previous_sha256 + '"}'
        $computed = Get-Sha256Text -Text $canonical
        if ($computed -cne [string]$entry.entry_sha256) { return $false }
        $previous = $computed
        $sequence++
    }
    return ($lines.Count -eq 2)
}

function Get-ExpectedPaths {
    param([string]$Root)
    return @(
        Get-ChildItem -LiteralPath $Root -Force -Recurse -ErrorAction Stop |
            ForEach-Object { $_.FullName.TrimEnd('\') }
    )
}

function Write-Receipt {
    param([hashtable]$Data)
    $receipt = [ordered]@{
        receipt_id = 'KAMMI_V3_READER_HOST_IDENTITY_SYNTHETIC_V03'
        status = 'HOST_IDENTITY_SYNTHETIC_RUNNING_OWNER_DENIAL_PROBE_PENDING'
        observed_utc = [DateTime]::UtcNow.ToString('o')
        predecessor_attempts_preserved = @('v01 owner-elevation-run-02', 'v02 owner-elevation-run-03')
        v02_failure = 'icacls rejected unparenthesized R,AD file rights with exit 87; v02 remains unchanged'
    }
    foreach ($entry in $Data.GetEnumerator()) { $receipt[$entry.Key] = $entry.Value }
    $path = Join-Path $StateRoot 'review\host-identity-install-receipt-v03.json'
    if (Test-Path -LiteralPath $path) { throw 'The v03 receipt already exists; preserving it and refusing overwrite.' }
    [IO.File]::WriteAllText($path, ($receipt | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
}

Assert-Administrator

# Confirm the precise partial state left by v02. Never overwrite an unexpected file or task.
$user = Get-LocalUser -Name $AccountName -ErrorAction Stop
$identitySid = $user.SID.Value
if ($identitySid -ne $ExpectedAccountSid) { throw 'Existing gateway account SID differs from the preserved partial-install observation.' }
if (-not $user.Enabled) { throw 'Gateway account is disabled; refusing to register a task that cannot run.' }
$adminGroup = Get-LocalGroup -SID ([Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))
$adminMembers = Get-LocalGroupMember -Group $adminGroup.Name -ErrorAction Stop | ForEach-Object { $_.SID.Value }
if ($identitySid -in $adminMembers) { throw 'Existing gateway account is an administrator; refusing deployment.' }
$usersGroup = Get-LocalGroup -SID ([Security.Principal.SecurityIdentifier]::new('S-1-5-32-545'))
$usersMembers = Get-LocalGroupMember -Group $usersGroup.Name -ErrorAction Stop | ForEach-Object { $_.SID.Value }
if ($identitySid -notin $usersMembers) { throw 'Gateway account is not in the expected standard Users group.' }

if (-not (Test-Path -LiteralPath $InstallRoot -PathType Container) -or -not (Test-Path -LiteralPath $StateRoot -PathType Container)) {
    throw 'Expected partial-install roots are missing; do not rerun v01 or v02.'
}
$expectedDirectories = @(
    $InstallRoot,
    (Join-Path $StateRoot 'config'),
    (Join-Path $StateRoot 'secrets'),
    (Join-Path $StateRoot 'audit'),
    (Join-Path $StateRoot 'review')
)
foreach ($directory in $expectedDirectories) {
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) { throw "Expected partial-install directory is missing: $directory" }
}
if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) { throw 'Synthetic task already exists; preserve and review it instead of replacing it.' }
if (Get-NetTCPConnection -LocalPort $GatewayPort -State Listen -ErrorAction SilentlyContinue) { throw "Gateway port $GatewayPort is already listening." }
if (Get-NetTCPConnection -LocalPort $FakeV3Port -State Listen -ErrorAction SilentlyContinue) { throw "Synthetic backend port $FakeV3Port is already listening; refusing possible backend contact." }

$binaryDestination = Join-Path $InstallRoot 'kammi-v3-reader-gateway.exe'
$configPath = Join-Path $StateRoot 'config\gateway-config.json'
$v3TokenPath = Join-Path $StateRoot 'secrets\synthetic-v3-token.txt'
$auditPath = Join-Path $StateRoot 'audit\reader-audit.jsonl'
$receiptPath = Join-Path $StateRoot 'review\host-identity-install-receipt-v03.json'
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
    throw 'Install root does not match the exact expected v02 partial state; refusing to alter it.'
}
if (@(Compare-Object -ReferenceObject $expectedStatePaths -DifferenceObject $actualStatePaths).Count -ne 0) {
    throw 'State root does not match the exact expected v02 partial state; refusing to alter it.'
}
foreach ($path in @($actualInstallPaths) + @($actualStatePaths)) {
    $attributes = [IO.File]::GetAttributes($path)
    if (($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "Reparse point found in the partial-install roots: $path" }
}
if (Test-Path -LiteralPath $receiptPath) { throw 'The v03 receipt already exists; preserving it and refusing overwrite.' }

$sourceHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $BinarySource -ErrorAction Stop).Hash.ToLowerInvariant()
$installedHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $binaryDestination -ErrorAction Stop).Hash.ToLowerInvariant()
if ($sourceHash -ne $ExpectedBinarySha256 -or $installedHash -ne $ExpectedBinarySha256) {
    throw 'The staged binary does not match the accepted synthetic-boundary release identity.'
}
$tokenBytes = [IO.File]::ReadAllBytes($v3TokenPath)
$expectedTokenBytes = [Text.Encoding]::UTF8.GetBytes($SyntheticV3Token)
if ([Convert]::ToBase64String($tokenBytes) -cne [Convert]::ToBase64String($expectedTokenBytes)) {
    throw 'The staged V3 token is not the expected synthetic sentinel; refusing to start the gateway.'
}
if ((Get-Item -LiteralPath $auditPath -ErrorAction Stop).Length -ne 0) { throw 'Synthetic audit file is not empty; preserving it and refusing to start.' }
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
    throw 'Staged configuration differs from the exact loopback-only synthetic fixture; refusing to start.'
}

# Re-apply exact protected DACLs. Parenthesized advanced file rights are required by icacls.
Set-ProtectedDirectory -Path $InstallRoot -IdentitySid $identitySid -ServiceRights 'RX'
Set-ProtectedDirectory -Path $StateRoot -IdentitySid $identitySid -ServiceRights 'RX' -PublicTraverse
Set-ProtectedDirectory -Path (Join-Path $StateRoot 'config') -IdentitySid $identitySid -ServiceRights 'RX'
Set-ProtectedDirectory -Path (Join-Path $StateRoot 'secrets') -IdentitySid $identitySid -ServiceRights 'RX'
Set-ProtectedDirectory -Path (Join-Path $StateRoot 'audit') -IdentitySid $identitySid -ServiceRights 'RX'
Set-ProtectedDirectory -Path (Join-Path $StateRoot 'review') -IdentitySid $identitySid -ServiceRights 'M' -PublicRead
Set-ProtectedFile -Path $v3TokenPath -IdentitySid $identitySid -ServiceRights 'R'
Set-ProtectedFile -Path $auditPath -IdentitySid $identitySid -ServiceRights '(R,AD)'
Set-ProtectedFile -Path $configPath -IdentitySid $identitySid -ServiceRights 'R'
Set-ProtectedFile -Path $binaryDestination -IdentitySid $identitySid -ServiceRights 'RX'

$principal = New-ScheduledTaskPrincipal -UserId "$env:COMPUTERNAME\$AccountName" -LogonType S4U -RunLevel Limited
$action = New-ScheduledTaskAction -Execute $binaryDestination -Argument "--config `"$configPath`""
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 8) -RestartCount 2 -RestartInterval (New-TimeSpan -Minutes 1)
Register-ScheduledTask -TaskName $TaskName -Action $action -Principal $principal -Settings $settings -Description 'Manual-start synthetic gateway identity qualification.' | Out-Null
Start-ScheduledTask -TaskName $TaskName

$health = $null
for ($attempt = 0; $attempt -lt 30; $attempt++) {
    Start-Sleep -Seconds 1
    try {
        $health = Invoke-RestMethod -Uri "http://127.0.0.1:$GatewayPort/health" -TimeoutSec 2
        break
    } catch { }
}
if ($health.status -ne 'ok') { throw 'Synthetic gateway did not become healthy on the configured loopback listener.' }
$listener = @(Get-NetTCPConnection -LocalPort $GatewayPort -State Listen -ErrorAction Stop)
if ($listener.Count -ne 1 -or $listener[0].LocalAddress -ne '127.0.0.1') { throw 'Gateway listener was not exactly one IPv4 loopback socket.' }
$processId = [int]$listener[0].OwningProcess
$process = Get-CimInstance Win32_Process -Filter "ProcessId=$processId" -ErrorAction Stop
$owner = $process.GetOwnerSid()
if ($owner.ReturnValue -ne 0 -or $owner.Sid -ne $identitySid) { throw 'Gateway process owner SID did not match the dedicated non-admin identity.' }
$missingAuth = Invoke-McpDiscoveryProbe -BearerToken $null
$invalidAuth = Invoke-McpDiscoveryProbe -BearerToken 'synthetic-invalid-token-never-authorized'
$validAuth = Invoke-McpDiscoveryProbe -BearerToken $SyntheticClientToken
if ($missingAuth.StatusCode -ne 401 -or $invalidAuth.StatusCode -ne 401) { throw 'Synthetic gateway did not reject missing and invalid connector credentials with HTTP 401.' }
if ($validAuth.StatusCode -ne 200) { throw 'Synthetic connector credential did not authenticate for the discovery probe.' }
$validDiscovery = $validAuth.Body | ConvertFrom-Json -ErrorAction Stop
if ($validDiscovery.result.resultType -ne 'complete') { throw 'Authenticated discovery response did not satisfy the frozen synthetic protocol assertion.' }
if (-not (Test-AuditChain -Path $auditPath)) { throw 'Synthetic audit did not contain the expected two-entry intact hash chain without request content.' }
$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
if ($task.State -ne 'Running' -or $task.Principal.UserId -ne "$env:COMPUTERNAME\$AccountName" -or $task.Principal.LogonType -ne 'S4U') {
    throw 'Registered task principal, logon type or running state differs from the synthetic contract.'
}
$taskXmlHash = Get-Sha256Text -Text (Export-ScheduledTask -TaskName $TaskName)
Write-Receipt -Data @{
    account_name = "$env:COMPUTERNAME\$AccountName"
    account_sid = $identitySid
    admin_group_membership = 'absent'
    task_name = $TaskName
    task_logon_type = 'S4U'
    task_run_level = 'Limited'
    task_xml_sha256 = $taskXmlHash
    binary_sha256 = $installedHash
    binary_path = $binaryDestination
    config_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $configPath).Hash.ToLowerInvariant()
    audit_file_length_at_launch = 0
    listener_address = $listener[0].LocalAddress
    listener_port = $listener[0].LocalPort
    listener_process_id = $processId
    listener_owner_sid = $owner.Sid
    health_status = $health.status
    missing_auth_status = $missingAuth.StatusCode
    invalid_auth_status = $invalidAuth.StatusCode
    valid_synthetic_auth_status = $validAuth.StatusCode
    valid_discovery_result_type = [string]$validDiscovery.result.resultType
    audit_entry_count = 2
    audit_hash_chain_verified = $true
    audit_content_policy = 'identity, operation, outcome and hashes only; no query, artifact text or bearer values'
    audit_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $auditPath).Hash.ToLowerInvariant()
    synthetic_v3_endpoint = "127.0.0.1:$FakeV3Port"
    v1_reader_configured = $false
    live_daemon_contacted = $false
    external_tunnel_enabled = $false
    owner_denial_probe = 'pending'
}
Write-Host "Synthetic identity continuation complete. Receipt: $receiptPath"
Write-Host 'No V1 Reader or live V3 endpoint is configured; v01 and v02 attempts remain preserved.'
