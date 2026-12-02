#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Updates staged stage_b_preflight_probe_v03.py, re-runs JevStageB-V03-Preflight-Compute,
    and writes the Phase 2/3 install & admission gate receipt.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$FlightRoot = 'D:\kammi-stageb-flight-v03'
$PreservationDir = 'D:\kammi-preservation\jev-l1-stage-b-v03'
$AuthorityDir = Join-Path $FlightRoot 'authority'
$ReceiptsDir = Join-Path $FlightRoot 'receipts'
$ProbeSrc = Join-Path $PSScriptRoot 'stage_b_preflight_probe_v03.py'
$ProbeDst = Join-Path $AuthorityDir 'stage_b_preflight_probe_v03.py'
$PolicyPath = Join-Path $AuthorityDir 'jev-l1-stage-b-custody-policy-v03.json'
$RegFull = 'HKLM:\SOFTWARE\Kammi\JEV-L1-StageB'
$TaskName = 'JevStageB-V03-Preflight-Compute'
$TaskReceipt = Join-Path $ReceiptsDir 'task-preflight-probe-v03.json'
$GateReceipt = Join-Path $ReceiptsDir 'phase3-compute-preflight-v03.json'

$admins = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$shugaSid = ([Security.Principal.NTAccount]::new("$env:COMPUTERNAME\shuga")).Translate([Security.Principal.SecurityIdentifier])
$policy = Get-Content -Raw -LiteralPath $PolicyPath | ConvertFrom-Json
$custodySid = [Security.Principal.SecurityIdentifier]::new([string]$policy.actor_sids.BuildDevPanel)
$computeSid = [Security.Principal.SecurityIdentifier]::new([string]$policy.actor_sids.PredictOnly)

Copy-Item -LiteralPath $ProbeSrc -Destination $ProbeDst -Force
$facl = [Security.AccessControl.FileSecurity]::new()
$facl.SetOwner($admins)
$facl.SetAccessRuleProtection($true, $false)
foreach ($p in @($system, $admins)) {
    $facl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($p, 'FullControl', 'None', 'None', 'Allow'))
}
foreach ($r in @($custodySid, $computeSid, $shugaSid)) {
    $facl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($r, 'ReadAndExecute', 'None', 'None', 'Allow'))
}
Set-Acl -LiteralPath $ProbeDst -AclObject $facl

$svc = New-Object -ComObject 'Schedule.Service'
$svc.Connect()
$fld = $svc.GetFolder('\')
$tsk = $fld.GetTask($TaskName)
$prevRun = $tsk.LastRunTime
$null = $tsk.Run($null)
$deadline = [DateTime]::UtcNow.AddMinutes(3)
while ([DateTime]::UtcNow -lt $deadline) {
    Start-Sleep -Seconds 1
    $cur = $fld.GetTask($TaskName)
    if ($cur.LastRunTime -ne $prevRun -and $cur.State -notin @(2, 4)) { break }
}
$final = $fld.GetTask($TaskName)
if ([int]$final.LastTaskResult -ne 0) {
    throw "JevStageB-V03-Preflight-Compute exited with $($final.LastTaskResult). Inspect $TaskReceipt"
}

$hklm64 = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
try {
    $sub64 = $hklm64.OpenSubKey('SOFTWARE\Kammi\JEV-L1-StageB', $false)
    try {
        $hklmSddl = $sub64.GetAccessControl([Security.AccessControl.AccessControlSections]::Access).GetSecurityDescriptorSddlForm('Access')
    } finally { $sub64.Dispose() }
} finally { $hklm64.Dispose() }

$buildGrantPath = [string]$policy.grants.BuildDevPanel.path
$buildGrant = Get-Content -Raw -LiteralPath $buildGrantPath | ConvertFrom-Json
$installReceipt = [ordered]@{
    schema = 'jev-l1-stage-b-phase2-install-receipt-v01'
    status = 'PHASE_2_LOCKED_AND_PHASE_3_COMPUTE_GATE_PASS'
    observed_utc = [DateTime]::UtcNow.ToString('o')
    flight_id = [string]$policy.flight_id
    flight_root = [string]$policy.flight_root
    python_exe = 'D:\kammi-stageb-runtime\Python313\python.exe'
    custody_account = "$env:COMPUTERNAME\JevStageBCustody"
    custody_sid = $custodySid.Value
    compute_account = "$env:COMPUTERNAME\JevStageBCompute"
    compute_sid = $computeSid.Value
    custody_canary_sha256 = [string]$policy.custody_canary_sha256
    exclusion_projection_sha256 = [string]$buildGrant.exclusion_projection_sha256
    v3_grant_node_key = 'custody:jev-l1-stage-b-v03-admission-grant-build-dev-panel'
    v3_library_event = [string]$policy.grants.BuildDevPanel.library_event
    policy_path = $PolicyPath
    policy_sha256 = (Get-FileHash -LiteralPath $PolicyPath -Algorithm SHA256).Hash.ToLowerInvariant()
    build_dev_panel_grant_sha256 = [string]$policy.grants.BuildDevPanel.sha256
    hklm_key = 'HKLM\SOFTWARE\Kammi\JEV-L1-StageB'
    hklm_acl_sddl = $hklmSddl
    compute_preflight_task_result = [int]$final.LastTaskResult
    compute_preflight_receipt = $GateReceipt
}
$installReceiptPath = Join-Path $PreservationDir 'phase2-install-receipt-v01.json'
[IO.File]::WriteAllText($installReceiptPath, ($installReceipt | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
Write-Output "PHASE_3_COMPUTE_PREFLIGHT_PASS receipt=$installReceiptPath gate=$GateReceipt"
