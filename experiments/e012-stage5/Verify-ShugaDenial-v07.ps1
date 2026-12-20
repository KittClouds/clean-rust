<#
.SYNOPSIS
    Ordinary unelevated shuga denial verification probe for Stage 5 v07 rehearsal and Library lockdown.
.DESCRIPTION
    Run from a normal (non-Administrator) shuga shell after running Lockdown-LibraryCredential-v01.ps1
    and Run-Stage5SyntheticRehearsal-v07.ps1. Confirms effective ACCESS DENIED against all protected
    paths, sealed relay custody, locked Library credential, and the Stage 5 scheduled task.
#>
[CmdletBinding()]
param(
    [string]$RunId = 'rehearsal-v07',
    [string]$LockedCredentialPath = '',
    [string]$OutputReceipt = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if ($isAdmin) {
    throw 'Run Verify-ShugaDenial-v07.ps1 from an ORDINARY (non-elevated) shuga shell, not Administrator.'
}

function Test-PathAccessDenied([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue)) {
        # Test-Path returns $false both for missing paths and Access Denied; probe directly via .NET!
    }
    try {
        $attrs = [IO.File]::GetAttributes($Path)
        if ($attrs -band [IO.FileAttributes]::Directory) {
            $null = [IO.Directory]::GetFileSystemEntries($Path)
        } else {
            $fs = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
            $fs.Dispose()
        }
        return [ordered]@{ denied = $false; outcome = 'ALLOWED_UNEXPECTEDLY' }
    } catch [UnauthorizedAccessException] {
        return [ordered]@{ denied = $true; outcome = 'ACCESS_DENIED' }
    } catch [IO.FileNotFoundException] {
        return [ordered]@{ denied = $false; outcome = 'NOT_FOUND' }
    } catch [IO.DirectoryNotFoundException] {
        return [ordered]@{ denied = $false; outcome = 'NOT_FOUND' }
    } catch {
        return [ordered]@{ denied = $false; outcome = "OTHER_ERROR:$($_.Exception.GetType().Name):$($_.Exception.Message)" }
    }
}

$root = 'C:\ProgramData\Kammi-E012-Stage5-Local-v01'
$checks = [ordered]@{
    inputs_dir = Test-PathAccessDenied (Join-Path $root 'inputs')
    work_dir = Test-PathAccessDenied (Join-Path $root 'work')
    results_dir = Test-PathAccessDenied (Join-Path $root 'results')
    results_run_dir = Test-PathAccessDenied (Join-Path $root "results\$RunId")
    relay_sealed_dir = Test-PathAccessDenied (Join-Path $root 'relay-sealed')
    relay_sealed_run_dir = Test-PathAccessDenied (Join-Path $root "relay-sealed\$RunId")
    compiler_target_dir = Test-PathAccessDenied 'D:\Kammi-E012-Stage5-Local-Target-v01'
}

if ($LockedCredentialPath) {
    $checks['locked_library_credential'] = Test-PathAccessDenied $LockedCredentialPath
}

$taskName = "E012-Stage5-Local-$RunId"
$taskService = New-Object -ComObject 'Schedule.Service'
$taskService.Connect()
try {
    $null = $taskService.GetFolder('\').GetTask($taskName)
    $checks['scheduled_task_access'] = [ordered]@{ denied = $false; outcome = 'TASK_READ_ALLOWED' }
} catch {
    $hr = $_.Exception.GetBaseException().HResult -band [int64]4294967295
    $denied = $hr -in @(2147942402, 2147942405) # FILE_NOT_FOUND (hidden) or ACCESS_DENIED
    $checks['scheduled_task_access'] = [ordered]@{ denied = $denied; outcome = ("HRESULT_0x{0:X8}" -f $hr) }
}

$allDenied = @($checks.Values | Where-Object { -not $_.denied }).Count -eq 0
$receipt = [ordered]@{
    schema = 'e012.pc.stage5-shuga-denial-probe.v1'
    status = if ($allDenied) { 'ALL_DENIALS_VERIFIED' } else { 'DENIAL_CHECK_FAILED' }
    caller_name = $identity.Name
    caller_sid = $identity.User.Value
    caller_elevated_admin = $isAdmin
    run_id = $RunId
    checks = $checks
    utc = [datetime]::UtcNow.ToString('o')
}

$json = ($receipt | ConvertTo-Json -Depth 6) + "`n"
if ($OutputReceipt) {
    $stream = [IO.File]::Open($OutputReceipt, 'CreateNew', 'Write', 'None')
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($json)
        $stream.Write($bytes, 0, $bytes.Length)
    } finally { $stream.Dispose() }
}
Write-Output $json
if (-not $allDenied) { exit 1 }
