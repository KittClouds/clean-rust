[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$StateRoot = 'C:\ProgramData\KammiV3ReaderGateway-v01'
$InstallRoot = 'C:\Program Files\KammiV3ReaderGateway-v01'
$TaskName = 'KammiV3ReaderGateway-Synthetic-v01'
$Port = 4194
$ExpectedBinarySha256 = '44a11454be197b60c34c92558bbce89d09628a5628eb36f6f90584f370fd9208'

function Test-ReadDenied {
    param([string]$Path)
    try {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        $stream.Dispose()
        return 'UNEXPECTEDLY_ALLOWED'
    } catch [UnauthorizedAccessException] {
        return 'ACCESS_DENIED'
    } catch [IO.IOException] {
        if ($_.Exception.HResult -eq -2147024891) { return 'ACCESS_DENIED' }
        return "INCONCLUSIVE_IO_$($_.Exception.HResult)"
    } catch {
        return "UNEXPECTED_$($_.Exception.GetType().Name)"
    }
}

function Test-WriteDenied {
    param([string]$Path)
    try {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
        $stream.Dispose()
        return 'UNEXPECTEDLY_WRITE_OPENED'
    } catch [UnauthorizedAccessException] {
        return 'ACCESS_DENIED'
    } catch [IO.IOException] {
        if ($_.Exception.HResult -eq -2147024891) { return 'ACCESS_DENIED' }
        return "INCONCLUSIVE_IO_$($_.Exception.HResult)"
    } catch {
        return "UNEXPECTED_$($_.Exception.GetType().Name)"
    }
}

function Test-CreateDenied {
    param([string]$Directory)
    $probePath = Join-Path $Directory ('.owner-denial-probe-' + [Guid]::NewGuid().ToString('N'))
    try {
        $stream = [IO.File]::Open($probePath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        $stream.Dispose()
        return 'UNEXPECTEDLY_CREATED'
    } catch [UnauthorizedAccessException] {
        return 'ACCESS_DENIED'
    } catch [IO.IOException] {
        if ($_.Exception.HResult -eq -2147024891) { return 'ACCESS_DENIED' }
        return "INCONCLUSIVE_IO_$($_.Exception.HResult)"
    } catch {
        return "UNEXPECTED_$($_.Exception.GetType().Name)"
    }
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this probe from ordinary shuga, not Administrator PowerShell.'
}

$receiptPath = Join-Path $StateRoot 'review\host-identity-install-receipt-v03.json'
$receipt = Get-Content -Raw -LiteralPath $receiptPath -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
if ($receipt.receipt_id -cne 'KAMMI_V3_READER_HOST_IDENTITY_SYNTHETIC_V03' -or
    $receipt.status -cne 'HOST_IDENTITY_SYNTHETIC_RUNNING_OWNER_DENIAL_PROBE_PENDING' -or
    $receipt.binary_sha256 -cne $ExpectedBinarySha256 -or
    $receipt.v1_reader_configured -ne $false -or
    $receipt.live_daemon_contacted -ne $false -or
    $receipt.external_tunnel_enabled -ne $false) {
    throw 'The public v03 receipt does not match the expected synthetic-only qualification.'
}

$listener = @(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction Stop)
$health = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/health" -TimeoutSec 3
$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
$listenerOwnerSid = $null
if ($listener.Count -eq 1 -and $listener[0].LocalAddress -eq '127.0.0.1') {
    $process = Get-CimInstance Win32_Process -Filter "ProcessId=$($listener[0].OwningProcess)" -ErrorAction Stop
    $owner = $process.GetOwnerSid()
    if ($owner.ReturnValue -eq 0) { $listenerOwnerSid = $owner.Sid }
}

$checks = [ordered]@{
    config_read = Test-ReadDenied (Join-Path $StateRoot 'config\gateway-config.json')
    synthetic_token_read = Test-ReadDenied (Join-Path $StateRoot 'secrets\synthetic-v3-token.txt')
    audit_read = Test-ReadDenied (Join-Path $StateRoot 'audit\reader-audit.jsonl')
    audit_write_open = Test-WriteDenied (Join-Path $StateRoot 'audit\reader-audit.jsonl')
    binary_read = Test-ReadDenied (Join-Path $InstallRoot 'kammi-v3-reader-gateway.exe')
    config_directory_create = Test-CreateDenied (Join-Path $StateRoot 'config')
    secrets_directory_create = Test-CreateDenied (Join-Path $StateRoot 'secrets')
    audit_directory_create = Test-CreateDenied (Join-Path $StateRoot 'audit')
    install_directory_create = Test-CreateDenied $InstallRoot
}
$expectedSid = [string]$receipt.account_sid
$taskIdentityMatches = $task.Principal.UserId -eq "$env:COMPUTERNAME\KammiV3ReaderGateway" -and $task.Principal.LogonType -eq 'S4U'
$listenerIdentityMatches = $listener.Count -eq 1 -and $listener[0].LocalAddress -eq '127.0.0.1' -and $listenerOwnerSid -eq $expectedSid
$checksPass = @($checks.Values | Where-Object { $_ -ne 'ACCESS_DENIED' }).Count -eq 0
$overall = $health.status -eq 'ok' -and $task.State -eq 'Running' -and $taskIdentityMatches -and $listenerIdentityMatches -and $checksPass

$result = [ordered]@{
    receipt_id = 'KAMMI_V3_READER_OWNER_DENIAL_PROBE_V02'
    status = if ($overall) { 'HOST_IDENTITY_EFFECTIVE_DENIAL_PASS' } else { 'HOST_IDENTITY_EFFECTIVE_DENIAL_FAIL' }
    observed_utc = [DateTime]::UtcNow.ToString('o')
    probe_user = $identity.Name
    probe_user_sid = $identity.User.Value
    probe_is_administrator = $false
    account_sid_under_test = $expectedSid
    task_name = $TaskName
    task_state = [string]$task.State
    task_identity_matches = $taskIdentityMatches
    listener_count = $listener.Count
    listener_address = if ($listener.Count -eq 1) { $listener[0].LocalAddress } else { 'unexpected_count' }
    listener_owner_sid = $listenerOwnerSid
    listener_identity_matches = $listenerIdentityMatches
    health_status = [string]$health.status
    effective_denial_probes = $checks
    live_daemon_contacted = $false
    credential_contents_read = $false
    protected_evaluation_accessed = $false
}
$outputPath = Join-Path $env:TEMP 'kammi-v3-reader-gateway-owner-denial-v02.json'
[IO.File]::WriteAllText($outputPath, ($result | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
Write-Output (Get-Content -Raw -LiteralPath $outputPath)
if (-not $overall) { exit 1 }
