[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$AccountName = 'KammiV3ReaderGateway'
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
        throw 'Run this one-time host setup from an Administrator PowerShell window.'
    }
}

function Invoke-Icacls {
    param([string]$Path, [string[]]$Rules)
    & "$env:SystemRoot\System32\icacls.exe" $Path /inheritance:r /grant:r $Rules | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not apply protected ACL to $Path (icacls exit $LASTEXITCODE)." }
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

function Set-ProtectedDirectory {
    param([string]$Path, [string]$IdentitySid, [string]$ServiceRights, [switch]$PublicRead, [switch]$PublicTraverse)
    $rules = @(
        '*S-1-5-18:(OI)(CI)F',
        '*S-1-5-32-544:(OI)(CI)F',
        "*$IdentitySid`:(OI)(CI)$ServiceRights"
    )
    if ($PublicRead) { $rules += '*S-1-5-32-545:(OI)(CI)RX' }
    if ($PublicTraverse) { $rules += '*S-1-5-32-545:X' }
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

function Write-Receipt {
    param([string]$Status, [hashtable]$Data)
    $receipt = [ordered]@{
        receipt_id = 'KAMMI_V3_READER_HOST_IDENTITY_SYNTHETIC_V01'
        status = $Status
        observed_utc = [DateTime]::UtcNow.ToString('o')
    }
    foreach ($entry in $Data.GetEnumerator()) { $receipt[$entry.Key] = $entry.Value }
    $path = Join-Path $StateRoot 'review\host-identity-install-receipt-v01.json'
    [IO.File]::WriteAllText($path, ($receipt | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
}

Assert-Administrator

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$adminSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$adminGroup = Get-LocalGroup -SID $adminSid
$binaryItem = Get-Item -LiteralPath $BinarySource -ErrorAction Stop
$binaryHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $binaryItem.FullName).Hash.ToLowerInvariant()
if ($binaryHash -ne $ExpectedBinarySha256) { throw 'Release binary hash differs from the accepted synthetic-boundary build receipt.' }
if (Get-LocalUser -Name $AccountName -ErrorAction SilentlyContinue) { throw "$AccountName already exists; preserve and review it instead of replacing it." }
if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) { throw "$TaskName already exists; preserve and review it instead of replacing it." }
if (Test-Path -LiteralPath $InstallRoot) { throw "Install destination already exists: $InstallRoot" }
if (Test-Path -LiteralPath $StateRoot) { throw "State destination already exists: $StateRoot" }
if (Get-NetTCPConnection -LocalPort $GatewayPort -State Listen -ErrorAction SilentlyContinue) { throw "Gateway port $GatewayPort is already listening." }
if (Get-NetTCPConnection -LocalPort $FakeV3Port -State Listen -ErrorAction SilentlyContinue) { throw "Synthetic backend port $FakeV3Port is already listening; refusing possible backend contact." }

$randomBytes = New-Object byte[] 48
$rng = [Security.Cryptography.RandomNumberGenerator]::Create()
$rng.GetBytes($randomBytes)
$passwordText = [Convert]::ToBase64String($randomBytes)
$password = ConvertTo-SecureString $passwordText -AsPlainText -Force
[Array]::Clear($randomBytes, 0, $randomBytes.Length)
$passwordText = $null
$rng.Dispose()

$user = New-LocalUser -Name $AccountName -Password $password -Description 'Kammi V3 Reader Gateway service identity' -PasswordNeverExpires -AccountNeverExpires -UserMayNotChangePassword
$password = $null
$identitySid = $user.SID.Value
$adminMembers = Get-LocalGroupMember -Group $adminGroup.Name -ErrorAction Stop | ForEach-Object { $_.SID.Value }
if ($identitySid -in $adminMembers) { throw 'New gateway identity unexpectedly belongs to Administrators.' }
$usersGroup = Get-LocalGroup -SID ([Security.Principal.SecurityIdentifier]::new('S-1-5-32-545'))
$usersMembers = Get-LocalGroupMember -Group $usersGroup.Name -ErrorAction Stop | ForEach-Object { $_.SID.Value }
if ($identitySid -notin $usersMembers) { Add-LocalGroupMember -Group $usersGroup.Name -Member $user }

New-Item -ItemType Directory -Path $InstallRoot -Force:$false | Out-Null
New-Item -ItemType Directory -Path $StateRoot -Force:$false | Out-Null
foreach ($name in @('config', 'secrets', 'audit', 'review')) {
    New-Item -ItemType Directory -Path (Join-Path $StateRoot $name) -Force:$false | Out-Null
}

Set-ProtectedDirectory -Path $InstallRoot -IdentitySid $identitySid -ServiceRights 'RX'
Set-ProtectedDirectory -Path $StateRoot -IdentitySid $identitySid -ServiceRights 'RX' -PublicTraverse
Set-ProtectedDirectory -Path (Join-Path $StateRoot 'config') -IdentitySid $identitySid -ServiceRights 'RX'
Set-ProtectedDirectory -Path (Join-Path $StateRoot 'secrets') -IdentitySid $identitySid -ServiceRights 'RX'
Set-ProtectedDirectory -Path (Join-Path $StateRoot 'audit') -IdentitySid $identitySid -ServiceRights 'RX'
Set-ProtectedDirectory -Path (Join-Path $StateRoot 'review') -IdentitySid $identitySid -ServiceRights 'M' -PublicRead

$binaryDestination = Join-Path $InstallRoot 'kammi-v3-reader-gateway.exe'
Copy-Item -LiteralPath $binaryItem.FullName -Destination $binaryDestination
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $binaryDestination).Hash.ToLowerInvariant() -ne $ExpectedBinarySha256) {
    throw 'Copied release binary did not preserve the accepted SHA-256 identity.'
}

$v3TokenPath = Join-Path $StateRoot 'secrets\synthetic-v3-token.txt'
$auditPath = Join-Path $StateRoot 'audit\reader-audit.jsonl'
$configPath = Join-Path $StateRoot 'config\gateway-config.json'
[IO.File]::WriteAllText($v3TokenPath, $SyntheticV3Token, [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllBytes($auditPath, [byte[]]@())
$clientHash = Get-Sha256Text -Text $SyntheticClientToken
$config = [ordered]@{
    bind = "127.0.0.1:$GatewayPort"
    kammid_addr = "127.0.0.1:$FakeV3Port"
    kammid_reader_token_file = $v3TokenPath
    audit_log_file = $auditPath
    clients = @(@{ client_id = 'synthetic-host-check'; token_sha256 = $clientHash })
}
[IO.File]::WriteAllText($configPath, ($config | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
Set-ProtectedFile -Path $v3TokenPath -IdentitySid $identitySid -ServiceRights 'R'
Set-ProtectedFile -Path $auditPath -IdentitySid $identitySid -ServiceRights 'R,AD'
Set-ProtectedFile -Path $configPath -IdentitySid $identitySid -ServiceRights 'R'
Set-ProtectedFile -Path $binaryDestination -IdentitySid $identitySid -ServiceRights 'RX'

$principal = New-ScheduledTaskPrincipal -UserId "$env:COMPUTERNAME\$AccountName" -LogonType S4U -RunLevel Limited
$action = New-ScheduledTaskAction -Execute $binaryDestination -Argument "--config `"$configPath`""
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 8) -RestartCount 2 -RestartInterval (New-TimeSpan -Minutes 1)
Register-ScheduledTask -TaskName $TaskName -Action $action -Principal $principal -Settings $settings -Description 'Manual-start synthetic identity qualification; no V1 Reader and no live V3 endpoint.' | Out-Null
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

$taskXml = Export-ScheduledTask -TaskName $TaskName
$taskXmlHash = Get-Sha256Text -Text $taskXml
Write-Receipt -Status 'HOST_IDENTITY_SYNTHETIC_RUNNING_OWNER_DENIAL_PROBE_PENDING' -Data @{
    account_name = "$env:COMPUTERNAME\$AccountName"
    account_sid = $identitySid
    admin_group_membership = 'absent'
    task_name = $TaskName
    task_logon_type = 'S4U'
    task_run_level = 'Limited'
    task_xml_sha256 = $taskXmlHash
    binary_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $binaryDestination).Hash.ToLowerInvariant()
    binary_path = $binaryDestination
    config_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $configPath).Hash.ToLowerInvariant()
    listener_address = $listener[0].LocalAddress
    listener_port = $listener[0].LocalPort
    listener_process_id = $processId
    listener_owner_sid = $owner.Sid
    health_status = $health.status
    synthetic_v3_endpoint = "127.0.0.1:$FakeV3Port"
    v1_reader_configured = $false
    live_daemon_contacted = $false
    external_tunnel_enabled = $false
    owner_denial_probe = 'pending'
}
Write-Host "Synthetic host identity installed and running. Receipt: $StateRoot\review\host-identity-install-receipt-v01.json"
Write-Host 'The gateway uses a fake V3 port, no V1 Reader, and synthetic-only credentials.'
