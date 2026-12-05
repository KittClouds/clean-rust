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

function Write-Receipt {
    param([string]$Status, [hashtable]$Data)
    $receipt = [ordered]@{
        receipt_id = 'KAMMI_V3_READER_HOST_IDENTITY_SYNTHETIC_V02'
        status = $Status
        observed_utc = [DateTime]::UtcNow.ToString('o')
        resumed_from = 'owner-elevation-run-01 / icacls invalid standalone X permission'
    }
    foreach ($entry in $Data.GetEnumerator()) { $receipt[$entry.Key] = $entry.Value }
    $path = Join-Path $StateRoot 'review\host-identity-install-receipt-v02.json'
    [IO.File]::WriteAllText($path, ($receipt | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
}

Assert-Administrator

$user = Get-LocalUser -Name $AccountName -ErrorAction Stop
$identitySid = $user.SID.Value
if ($identitySid -ne $ExpectedAccountSid) { throw 'Existing gateway account SID differs from the preserved partial-install observation.' }
$adminGroup = Get-LocalGroup -SID ([Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))
$adminMembers = Get-LocalGroupMember -Group $adminGroup.Name -ErrorAction Stop | ForEach-Object { $_.SID.Value }
if ($identitySid -in $adminMembers) { throw 'Existing gateway account is an administrator; refusing deployment.' }
$usersGroup = Get-LocalGroup -SID ([Security.Principal.SecurityIdentifier]::new('S-1-5-32-545'))
$usersMembers = Get-LocalGroupMember -Group $usersGroup.Name -ErrorAction Stop | ForEach-Object { $_.SID.Value }
if ($identitySid -notin $usersMembers) { Add-LocalGroupMember -Group $usersGroup.Name -Member $user }

if (-not (Test-Path -LiteralPath $InstallRoot -PathType Container)) { throw 'Expected partial-install binary directory is missing.' }
if (-not (Test-Path -LiteralPath $StateRoot -PathType Container)) { throw 'Expected partial-install state directory is missing.' }
foreach ($name in @('config', 'secrets', 'audit', 'review')) {
    if (-not (Test-Path -LiteralPath (Join-Path $StateRoot $name) -PathType Container)) { throw "Expected partial-install directory is missing: $name" }
}
if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) { throw 'Synthetic task already exists; preserve and review it instead of replacing it.' }
$unexpectedFiles = @(
    Get-ChildItem -LiteralPath $InstallRoot -File -Force -Recurse -ErrorAction Stop
    Get-ChildItem -LiteralPath $StateRoot -File -Force -Recurse -ErrorAction Stop
)
if ($unexpectedFiles.Count -ne 0) { throw 'Unexpected files exist in the partial-install roots; refusing to overwrite or inspect them.' }
if (Get-NetTCPConnection -LocalPort $GatewayPort -State Listen -ErrorAction SilentlyContinue) { throw "Gateway port $GatewayPort is already listening." }
if (Get-NetTCPConnection -LocalPort $FakeV3Port -State Listen -ErrorAction SilentlyContinue) { throw "Synthetic backend port $FakeV3Port is already listening; refusing possible backend contact." }

$binaryItem = Get-Item -LiteralPath $BinarySource -ErrorAction Stop
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $binaryItem.FullName).Hash.ToLowerInvariant() -ne $ExpectedBinarySha256) {
    throw 'Release binary hash differs from the accepted synthetic-boundary build receipt.'
}

# Repair the partial, still-empty roots before creating any credential or config file.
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
$taskXmlHash = Get-Sha256Text -Text (Export-ScheduledTask -TaskName $TaskName)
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
Write-Host "Synthetic identity continuation complete. Receipt: $StateRoot\review\host-identity-install-receipt-v02.json"
Write-Host 'No V1 Reader or live V3 endpoint is configured.'
