#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$ServerDir = "C:\ProgramData\KammiV3\server",
    [string]$LauncherPath = "C:\ProgramData\KammiV3\Run-KammiV3.ps1",
    [string]$BackupRoot = "C:\ProgramData\KammiV3\backups",
    [string]$WorkerUser = "$env:COMPUTERNAME\$env:USERNAME",
    [string]$ServiceIdentity = "DESKTOP-N8K3I16\KammiV3Worker",
    [string]$UserTokenDir = "",
    [switch]$WriteUserEnvVar,
    [switch]$Rollback,
    [string]$RollbackBackupDir = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-StringSha256 {
    param([Parameter(Mandatory = $true)][string]$Text)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
        $hash = $sha.ComputeHash($bytes)
        return ([System.BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
    }
    finally {
        $sha.Dispose()
    }
}

function Set-StrictFileAcl {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][hashtable]$AccessMap
    )
    $acl = [System.Security.AccessControl.FileSecurity]::new()
    $acl.SetAccessRuleProtection($true, $false)
    $systemAccount = [System.Security.Principal.NTAccount]::new("NT AUTHORITY\SYSTEM")
    $acl.SetOwner($systemAccount)

    foreach ($accountName in $AccessMap.Keys) {
        $rights = $AccessMap[$accountName]
        $rule = [System.Security.AccessControl.FileSystemAccessRule]::new(
            $accountName,
            $rights,
            "None",
            "None",
            "Allow"
        )
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function Set-StrictDirectoryAcl {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][hashtable]$AccessMap
    )
    if (-not (Test-Path -LiteralPath $Path)) {
        $null = New-Item -ItemType Directory -Path $Path -Force
    }
    $acl = [System.Security.AccessControl.DirectorySecurity]::new()
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($accountName in $AccessMap.Keys) {
        $rights = $AccessMap[$accountName]
        $rule = [System.Security.AccessControl.FileSystemAccessRule]::new(
            $accountName,
            $rights,
            "ContainerInherit,ObjectInherit",
            "None",
            "Allow"
        )
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
}

if (-not (Test-IsAdministrator)) {
    throw "Split-KammiV3TrustBoundaryTokens-v01.ps1 must run in an elevated Administrator session."
}

function Resolve-UserProfileLocalAppDataKammiDir {
    param([Parameter(Mandatory = $true)][string]$AccountName)
    $nt = [System.Security.Principal.NTAccount]::new($AccountName)
    $sid = $nt.Translate([System.Security.Principal.SecurityIdentifier]).Value
    $regPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid"
    if (-not (Test-Path -LiteralPath $regPath)) {
        throw "ProfileList registry key missing for '$AccountName' ($sid); pass -UserTokenDir explicitly."
    }
    $rawProfile = (Get-ItemProperty -LiteralPath $regPath -Name ProfileImagePath -ErrorAction Stop).ProfileImagePath
    $profilePath = [Environment]::ExpandEnvironmentVariables([string]$rawProfile)
    if ([string]::IsNullOrWhiteSpace($profilePath) -or -not (Test-Path -LiteralPath $profilePath)) {
        throw "Resolved profile directory '$profilePath' for '$AccountName' ($sid) does not exist; pass -UserTokenDir explicitly."
    }
    return (Join-Path (Join-Path $profilePath "AppData\Local") "KammiV3")
}

if ([string]::IsNullOrWhiteSpace($UserTokenDir)) {
    $UserTokenDir = Resolve-UserProfileLocalAppDataKammiDir -AccountName $WorkerUser
}

$tokensJsonPath = Join-Path $ServerDir "tokens.json"
$custodyTokenPath = Join-Path $ServerDir "custody.token"
$serverWorkerTokenPath = Join-Path $ServerDir "worker.token"
$serverReaderTokenPath = Join-Path $ServerDir "reader.token"
$userWorkerTokenPath = Join-Path $UserTokenDir "worker.token"

if ($Rollback) {
    if ([string]::IsNullOrWhiteSpace($RollbackBackupDir)) {
        $latest = Get-ChildItem -LiteralPath $BackupRoot -Directory -Filter "token-split-*" |
            Sort-Object Name -Descending |
            Select-Object -First 1
        if ($null -eq $latest) {
            throw "No token-split-* backup directory found under $BackupRoot"
        }
        $RollbackBackupDir = $latest.FullName
    }
    $bakTokens = Join-Path $RollbackBackupDir "tokens.json"
    $bakLauncher = Join-Path $RollbackBackupDir "Run-KammiV3.ps1"
    if (-not (Test-Path -LiteralPath $bakTokens)) {
        throw "Backup missing tokens.json: $bakTokens"
    }
    if (-not (Test-Path -LiteralPath $bakLauncher)) {
        throw "Backup missing Run-KammiV3.ps1: $bakLauncher"
    }
    if ($PSCmdlet.ShouldProcess($ServerDir, "Restore tokens.json and Run-KammiV3.ps1 from $RollbackBackupDir")) {
        Copy-Item -LiteralPath $bakTokens -Destination $tokensJsonPath -Force
        Set-StrictFileAcl -Path $tokensJsonPath -AccessMap @{
            "NT AUTHORITY\SYSTEM"     = "FullControl"
            "BUILTIN\Administrators"  = "FullControl"
            $ServiceIdentity          = "Read"
        }
        Copy-Item -LiteralPath $bakLauncher -Destination $LauncherPath -Force
        Set-StrictFileAcl -Path $LauncherPath -AccessMap @{
            "NT AUTHORITY\SYSTEM"     = "FullControl"
            "BUILTIN\Administrators"  = "FullControl"
            $ServiceIdentity          = "Read"
        }
        Write-Output "Rollback restored from $RollbackBackupDir. Restart KammiV3LocalGraphDaemon to reload."
    }
    return
}

if (-not (Test-Path -LiteralPath $tokensJsonPath)) {
    throw "Expected monolithic token file not found at $tokensJsonPath. If already migrated, pass -Rollback first or verify server state."
}
if (-not (Test-Path -LiteralPath $LauncherPath)) {
    throw "Expected launcher script not found at $LauncherPath"
}

$rawJson = Get-Content -LiteralPath $tokensJsonPath -Raw -Encoding UTF8
$parsed = $rawJson | ConvertFrom-Json

$custodyToken = [string]$parsed.custody_token
$workerToken  = [string]$parsed.worker_token
$readerToken  = [string]$parsed.reader_token

if ([string]::IsNullOrWhiteSpace($custodyToken) -or [string]::IsNullOrWhiteSpace($workerToken) -or [string]::IsNullOrWhiteSpace($readerToken)) {
    throw "tokens.json must contain non-empty custody_token, worker_token, and reader_token."
}

$stamp = (Get-Date).ToUniversalTime().ToString("yyyyMMddTHHmmssZ")
$backupDir = Join-Path $BackupRoot ("token-split-" + $stamp)

if ($PSCmdlet.ShouldProcess($ServerDir, "Split tokens.json by trust boundary and write custody.token / reader.token / worker.token")) {
    Set-StrictDirectoryAcl -Path $backupDir -AccessMap @{
        "NT AUTHORITY\SYSTEM"    = "FullControl"
        "BUILTIN\Administrators" = "FullControl"
    }
    Copy-Item -LiteralPath $tokensJsonPath -Destination (Join-Path $backupDir "tokens.json") -Force
    Copy-Item -LiteralPath $LauncherPath -Destination (Join-Path $backupDir "Run-KammiV3.ps1") -Force

    # 1. Server split token files (NO normal user read access on custody.token / reader.token)
    [System.IO.File]::WriteAllText($custodyTokenPath, $custodyToken.Trim(), [System.Text.UTF8Encoding]::new($false))
    Set-StrictFileAcl -Path $custodyTokenPath -AccessMap @{
        "NT AUTHORITY\SYSTEM"    = "FullControl"
        "BUILTIN\Administrators" = "FullControl"
        $ServiceIdentity         = "Read"
    }

    [System.IO.File]::WriteAllText($serverReaderTokenPath, $readerToken.Trim(), [System.Text.UTF8Encoding]::new($false))
    Set-StrictFileAcl -Path $serverReaderTokenPath -AccessMap @{
        "NT AUTHORITY\SYSTEM"    = "FullControl"
        "BUILTIN\Administrators" = "FullControl"
        $ServiceIdentity         = "Read"
    }

    [System.IO.File]::WriteAllText($serverWorkerTokenPath, $workerToken.Trim(), [System.Text.UTF8Encoding]::new($false))
    Set-StrictFileAcl -Path $serverWorkerTokenPath -AccessMap @{
        "NT AUTHORITY\SYSTEM"    = "FullControl"
        "BUILTIN\Administrators" = "FullControl"
        $ServiceIdentity         = "Read"
        $WorkerUser              = "Read"
    }

    # 2. User-scoped worker.token copy under %LOCALAPPDATA%\KammiV3\worker.token (Worker role ONLY)
    Set-StrictDirectoryAcl -Path $UserTokenDir -AccessMap @{
        "NT AUTHORITY\SYSTEM"    = "FullControl"
        "BUILTIN\Administrators" = "FullControl"
        $WorkerUser              = "FullControl"
    }
    [System.IO.File]::WriteAllText($userWorkerTokenPath, $workerToken.Trim(), [System.Text.UTF8Encoding]::new($false))
    Set-StrictFileAcl -Path $userWorkerTokenPath -AccessMap @{
        "NT AUTHORITY\SYSTEM"    = "FullControl"
        "BUILTIN\Administrators" = "FullControl"
        $WorkerUser              = "FullControl"
    }

    # 3. Update Run-KammiV3.ps1 to read split files instead of monolithic tokens.json
    $launcherOriginal = Get-Content -LiteralPath $LauncherPath -Raw -Encoding UTF8
    $splitLoaderBlock = @"
# Trust-boundary split token loader (Phase 1 zero-elevation package)
`$custodyTokenFile = Join-Path '$ServerDir' 'custody.token'
`$readerTokenFile  = Join-Path '$ServerDir' 'reader.token'
`$workerTokenFile  = Join-Path '$ServerDir' 'worker.token'
`$env:KAMMI_V3_CUSTODY_TOKEN = (Get-Content -LiteralPath `$custodyTokenFile -Raw -Encoding UTF8).Trim()
`$env:KAMMI_V3_READER_TOKEN  = (Get-Content -LiteralPath `$readerTokenFile -Raw -Encoding UTF8).Trim()
`$env:KAMMI_V3_WORKER_TOKEN  = (Get-Content -LiteralPath `$workerTokenFile -Raw -Encoding UTF8).Trim()
"@

    # Replace existing tokens.json read block if present, otherwise prepend cleanly before kammid invocation
    if ($launcherOriginal -match '(?s)\$secret\s*=.*?tokens\.json.*?KAMMI_V3_CUSTODY_TOKEN[^\r\n]*') {
        $launcherUpdated = [regex]::Replace(
            $launcherOriginal,
            '(?s)\$secret\s*=.*?tokens\.json[^\r\n]*(?:\r?\n.*?KAMMI_V3_(?:READER|WORKER|REVIEWER|CUSTODY)_TOKEN[^\r\n]*)*',
            $splitLoaderBlock.TrimEnd()
        )
    }
    else {
        $launcherUpdated = $splitLoaderBlock + "`r`n" + $launcherOriginal
    }
    [System.IO.File]::WriteAllText($LauncherPath, $launcherUpdated, [System.Text.UTF8Encoding]::new($false))
    Set-StrictFileAcl -Path $LauncherPath -AccessMap @{
        "NT AUTHORITY\SYSTEM"    = "FullControl"
        "BUILTIN\Administrators" = "FullControl"
        $ServiceIdentity         = "Read"
    }

    # 4. Retire monolithic tokens.json cleanly (backup remains Admin/SYSTEM only in $backupDir)
    Remove-Item -LiteralPath $tokensJsonPath -Force

    if ($WriteUserEnvVar) {
        [Environment]::SetEnvironmentVariable("KAMMI_V3_WORKER_TOKEN", $workerToken.Trim(), "User")
    }

    $receipt = [ordered]@{
        schema                = "kammi-v3-token-split-receipt/v1"
        applied_utc           = $stamp
        backup_dir            = $backupDir
        custody_token_file    = $custodyTokenPath
        reader_token_file     = $serverReaderTokenPath
        worker_token_file     = $userWorkerTokenPath
        custody_token_sha256  = Get-StringSha256 -Text $custodyToken.Trim()
        worker_token_sha256   = Get-StringSha256 -Text $workerToken.Trim()
        reader_token_sha256   = Get-StringSha256 -Text $readerToken.Trim()
        worker_user           = $WorkerUser
        service_identity      = $ServiceIdentity
        monolith_removed      = $true
        next_step             = "Run Stop-ScheduledTask KammiV3LocalGraphDaemon (wait for kammid.exe exit), Start-ScheduledTask KammiV3LocalGraphDaemon (as Admin), then run Test-KammiV3TokenSplit-v01.ps1 as normal user $WorkerUser."
    }
    $receiptJson = $receipt | ConvertTo-Json -Depth 4
    Write-Output $receiptJson
}
