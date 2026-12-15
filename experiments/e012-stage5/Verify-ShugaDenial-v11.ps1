<#
.SYNOPSIS
    Ordinary unelevated shuga denial verification probe for Stage 5 v11 disposable synthetic rehearsal.
.DESCRIPTION
    Run from a normal (non-Administrator) shuga shell after Run-Stage5SyntheticRehearsal-v11.ps1.
    Confirms effective ACCESS DENIED against all private v11 rehearsal paths, synthetic credential
    canary, sealed relay custody, retained scratch/inputs, compiler target, and both v11 tasks.
#>
[CmdletBinding()]
param(
    [string]$RunId = 'rehearsal-v11',
    [string]$OutputReceipt = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if ($isAdmin) {
    throw 'Run Verify-ShugaDenial-v11.ps1 from an ORDINARY (non-elevated) shuga shell, not Administrator.'
}

function Test-PathAccessDenied([string]$Path) {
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

$root = 'C:\ProgramData\Kammi-E012-Stage5-Rehearsal-v11'
$checks = [ordered]@{
    inputs_run_dir = Test-PathAccessDenied (Join-Path $root "inputs\$RunId")
    work_run_dir = Test-PathAccessDenied (Join-Path $root "work\$RunId")
    results_run_dir = Test-PathAccessDenied (Join-Path $root "results\$RunId")
    relay_custody_run_dir = Test-PathAccessDenied (Join-Path $root "relay-custody\$RunId")
    synthetic_credential_canary = Test-PathAccessDenied (Join-Path $root "relay-custody\$RunId\synthetic-credential-canary.txt")
    relay_sealed_run_dir = Test-PathAccessDenied (Join-Path $root "relay-sealed\$RunId")
    compiler_target_run_dir = Test-PathAccessDenied "D:\Kammi-E012-Stage5-Rehearsal-Target-v11\$RunId"
}

$taskService = New-Object -ComObject 'Schedule.Service'
$taskService.Connect()
foreach ($taskName in @("E012-Stage5-RehearsalV11-Worker-$RunId", "E012-Stage5-RehearsalV11-Probe-$RunId")) {
    try {
        $null = $taskService.GetFolder('\').GetTask($taskName)
        $checks["task:$taskName"] = [ordered]@{ denied = $false; outcome = 'TASK_READ_ALLOWED' }
    } catch {
        $hr = $_.Exception.GetBaseException().HResult -band [int64]4294967295
        $denied = $hr -in @(2147942402, 2147942405)
        $checks["task:$taskName"] = [ordered]@{ denied = $denied; outcome = ("HRESULT_0x{0:X8}" -f $hr) }
    }
}

$allDenied = @($checks.Values | Where-Object { -not $_.denied }).Count -eq 0
$receipt = [ordered]@{
    schema = 'e012.pc.stage5-shuga-denial-probe-v11.v1'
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
