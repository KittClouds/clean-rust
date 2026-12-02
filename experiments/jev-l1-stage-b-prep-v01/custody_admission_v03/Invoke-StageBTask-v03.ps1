#Requires -Version 5.1
<#
.SYNOPSIS
    Non-admin Task Scheduler entrypoint for JEV-L1 Stage B v03/v04 phases and preflight probe.
    Honors an Admin-owned read-only active-target-v04.json redirect in the same authority directory
    so versioned attempt-02 flights reuse non-admin batch credentials without password rotation.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('PreflightProbe', 'BuildDevPanel', 'ExtractFeatures', 'PredictOnly', 'ScoreAndReplay')]
    [string]$Phase,
    [Parameter(Mandatory = $true)]
    [string]$PythonExe,
    [Parameter(Mandatory = $true)]
    [string]$TargetScript,
    [Parameter(Mandatory = $true)]
    [string]$ReceiptPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw "STAGE_B_TASK_REFUSED_ADMIN: Phase '$Phase' must execute as non-admin."
}

$redirectCfg = Join-Path $PSScriptRoot 'active-target-v04.json'
if ($Phase -ne 'PreflightProbe' -and (Test-Path -LiteralPath $redirectCfg -PathType Leaf)) {
    $cfg = Get-Content -Raw -LiteralPath $redirectCfg | ConvertFrom-Json
    $TargetScript = [string]$cfg.driver_script
    $ReceiptPath = Join-Path ([string]$cfg.receipts_dir) ("task-$Phase.json")
}

$receiptDir = Split-Path -Parent $ReceiptPath
if (-not (Test-Path -LiteralPath $receiptDir -PathType Container)) {
    throw "Missing receipt directory: $receiptDir"
}

$argList = @('-I', '-B', $TargetScript)
if ($Phase -ne 'PreflightProbe') {
    $argList += $Phase
}

$psi = [Diagnostics.ProcessStartInfo]::new()
$psi.FileName = $PythonExe
$psi.Arguments = (($argList | ForEach-Object {
    if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ }
}) -join ' ')
$psi.UseShellExecute = $false
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
$psi.CreateNoWindow = $true
$psi.WorkingDirectory = Split-Path -Parent $TargetScript

$proc = [Diagnostics.Process]::new()
$proc.StartInfo = $psi
$startedUtc = [DateTime]::UtcNow.ToString('o')
$null = $proc.Start()
$stdoutTask = $proc.StandardOutput.ReadToEndAsync()
$stderrTask = $proc.StandardError.ReadToEndAsync()
$proc.WaitForExit()
$stdout = $stdoutTask.GetAwaiter().GetResult()
$stderr = $stderrTask.GetAwaiter().GetResult()
$exitCode = [int]$proc.ExitCode
$finishedUtc = [DateTime]::UtcNow.ToString('o')
$proc.Dispose()

$record = [ordered]@{
    schema = 'jev-l1-stage-b-task-execution-v03'
    phase = $Phase
    actor_user = $identity.Name
    actor_sid = $identity.User.Value
    is_admin = $false
    python_exe = $PythonExe
    target_script = $TargetScript
    started_utc = $startedUtc
    finished_utc = $finishedUtc
    exit_code = $exitCode
    stdout = $stdout
    stderr = $stderr
}
[IO.File]::WriteAllText($ReceiptPath, ($record | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
if ($exitCode -ne 0) {
    throw "Stage B task '$Phase' failed with exit code ${exitCode}: $stderr $stdout"
}
