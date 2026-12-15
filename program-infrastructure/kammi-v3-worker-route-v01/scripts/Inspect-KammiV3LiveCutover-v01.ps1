#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [string]$OutputPath = (Join-Path $env:TEMP 'kammi-v3-live-cutover-preflight-v01.json'),
    [string]$CandidateExe = 'D:\kammi-local-agent-target\release\kammid.exe',
    [string]$InstalledExe = 'C:\Program Files\KammiV3\bin\kammid.exe'
)

$ErrorActionPreference = 'Stop'
$taskName = 'KammiV3LocalGraphDaemon'
$task = Get-ScheduledTask -TaskName $taskName
$taskInfo = Get-ScheduledTaskInfo -TaskName $taskName
$action = $task.Actions | Select-Object -First 1
$scriptMatch = [regex]::Match([string]$action.Arguments, '(?i)-File\s+"?([^"\s]+\.ps1)')
if (-not $scriptMatch.Success) { throw 'Could not identify the daemon startup script from the registered task.' }
$launcherPath = $scriptMatch.Groups[1].Value
$launcher = Get-Content -LiteralPath $launcherPath -Raw
$flagNames = @([regex]::Matches($launcher, '--[a-zA-Z0-9-]+') | ForEach-Object Value | Sort-Object -Unique)
$tokenPaths = @([regex]::Matches($launcher, '(?i)[A-Z]:\\[^"''\s,;]+\.token') | ForEach-Object Value | Sort-Object -Unique)
$settingLines = @($launcher -split '\r?\n' | Where-Object { $_ -match '(?i)--(bind|data-dir|artifact-allowlist-dir|owner-pubkey-file|require-auth|local-owner-sid)' } | ForEach-Object { ([regex]::Replace($_, '(?i)(--(?:reader|worker|reviewer|scorer|custody)-token(?:-file)?\s+)[^\s,;]+', '$1<REDACTED>')).Trim() })

function Get-HashOrNull([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

$candidateAcl = if (Test-Path -LiteralPath $CandidateExe -PathType Leaf) {
    (Get-Acl -LiteralPath $CandidateExe).Access |
        Where-Object { $_.IdentityReference -match 'KammiV3Worker|Everyone|SYSTEM|Administrators' } |
        ForEach-Object { [ordered]@{ identity = [string]$_.IdentityReference; rights = [string]$_.FileSystemRights; allow = [string]$_.AccessControlType } }
} else { @() }
$health = Invoke-RestMethod -Uri 'http://127.0.0.1:4193/health' -TimeoutSec 5
$listener = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen)
$taskAccount = [string]$task.Principal.UserId
$taskSid = (New-Object System.Security.Principal.NTAccount($taskAccount)).Translate([System.Security.Principal.SecurityIdentifier]).Value
$ownerSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value

$summary = [ordered]@{
    schema = 'kammi-v3-live-cutover-preflight/1'
    inspected_utc = [DateTime]::UtcNow.ToString('o')
    no_changes_made = $true
    task = [ordered]@{
        name = $taskName
        state = [string]$task.State
        last_run = $taskInfo.LastRunTime.ToUniversalTime().ToString('o')
        last_result = [long]$taskInfo.LastTaskResult
        principal = $taskAccount
        principal_sid = $taskSid
        logon_type = [string]$task.Principal.LogonType
        run_level = [string]$task.Principal.RunLevel
        startup_script = $launcherPath
        startup_script_sha256 = Get-HashOrNull $launcherPath
        startup_switch_names = $flagNames
        non_secret_settings_lines = $settingLines
        token_file_paths = $tokenPaths
    }
    live_v3 = [ordered]@{
        url = 'http://127.0.0.1:4193/health'
        status = $health.status
        data_dir = $health.graph.data_dir
        revision = $health.graph.revision
        identity_sha256 = $health.graph.identity_sha256
        listener_pid = $listener[0].OwningProcess
    }
    owner = [ordered]@{ user_sid = $ownerSid }
    candidate = [ordered]@{
        path = $CandidateExe
        sha256 = Get-HashOrNull $CandidateExe
        readable_by_service = [bool](@($candidateAcl | Where-Object { $_.identity -match 'KammiV3Worker|Everyone|SYSTEM' }).Count -gt 0)
        relevant_acl = @($candidateAcl)
    }
    installed_v02 = [ordered]@{ path = $InstalledExe; sha256 = Get-HashOrNull $InstalledExe }
    gateway_health = (Invoke-RestMethod -Uri 'http://127.0.0.1:4196/health' -TimeoutSec 5)
    cloudflare_task_state = [string](Get-ScheduledTask -TaskName 'KammiCloudflareTunnelV01').State
}

$parent = Split-Path -Parent $OutputPath
if ($parent -and -not (Test-Path -LiteralPath $parent -PathType Container)) {
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
}
[System.IO.File]::WriteAllText($OutputPath, ($summary | ConvertTo-Json -Depth 10), [System.Text.UTF8Encoding]::new($false))
Write-Output "READ_ONLY_PREFLIGHT_WRITTEN $OutputPath"
