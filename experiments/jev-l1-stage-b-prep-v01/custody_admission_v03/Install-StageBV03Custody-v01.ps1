#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Phase 2 & Phase 3 elevated setup for JEV-L1 Stage B v03 under Kammi V3 sole custody.
.DESCRIPTION
    Run from 64-bit Administrator Windows PowerShell 5.1.
    - Backs up HKLM\SOFTWARE\Kammi if present (records absence otherwise).
    - Creates two fresh dedicated non-admin local standard accounts:
        JevStageBCustody (BuildDevPanel, ScoreAndReplay)
        JevStageBCompute (ExtractFeatures, PredictOnly)
      and grants SeBatchLogonRight without touching Administrators membership or shuga.
    - Locks D:\kammi-stageb-runtime\Python313 (ReadAndExecute for non-admins; Admin/SYSTEM FullControl).
    - Creates protected flight root D:\kammi-stageb-flight-v03 with segregated ACLs, staging:
        inputs\l1-field-exclusion-domain-hashes-v01.json (via build_l1_exclusion_sets_v01.py)
        inputs\blind-comparison-receipt-v01.json (pinned 674a3af4...)
        custody\compute-denial-canary.bin (DENY JevStageBCompute, DENY shuga/Users)
    - Registers JEV-L1 Stage B admission grant node in Kammi V3 (127.0.0.1:4193) using custody_token.
    - Writes BuildDevPanel-grant-v03.json and jev-l1-stage-b-custody-policy-v03.json, writes
      HKLM\SOFTWARE\Kammi\JEV-L1-StageB Binding, and hardens HKLM key ACLs to Users:ReadKey.
    - Registers 5 static non-admin Scheduled Tasks and executes JevStageB-V03-Preflight-Compute.
#>
[CmdletBinding()]
param(
    [string]$FlightId = 'jev-l1-stage-b-dev-v03-20261126',
    [string]$FlightRoot = 'D:\kammi-stageb-flight-v03',
    [string]$PythonDir = 'D:\kammi-stageb-runtime\Python313',
    [string]$PreservationDir = 'D:\kammi-preservation\jev-l1-stage-b-v03'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or -not [Environment]::Is64BitProcess) {
    throw 'Run Install-StageBV03Custody-v01.ps1 from 64-bit Administrator Windows PowerShell 5.1.'
}

$RepoRoot = 'C:\code land\clean-rust'
$PrepRoot = Join-Path $RepoRoot 'experiments\jev-l1-stage-b-prep-v01'
$Pkg2Dir = Join-Path $PrepRoot 'package2_scientific_population'
$Pkg3Dir = Join-Path $PrepRoot 'package3_executable_instrument'
$AdmDir = $PSScriptRoot
$RelayCsPath = Join-Path $RepoRoot 'experiments\e012-stage5\Stage5WindowsRelay-v12.cs'
$V3Endpoint = 'http://127.0.0.1:4193/mcp'
$V3Health = 'http://127.0.0.1:4193/health'
$V3TokenFile = 'C:\ProgramData\KammiV3\server\tokens.json'
$BlindSrc = 'C:\Users\shuga\AppData\Local\Kammi-JEV-L1-BlindReview-v01\blind-comparison-receipt-v01.json'
$VramSoakPath = Join-Path $PreservationDir 'vram-soak-receipt-v01.json'
$PythonExe = Join-Path $PythonDir 'python.exe'
$OrigPythonExe = 'C:\Users\shuga\AppData\Local\Programs\Python\Python313\python.exe'
$CustodyUser = 'JevStageBCustody'
$ComputeUser = 'JevStageBCompute'
$RegKeyPath = 'SOFTWARE\Kammi\JEV-L1-StageB'
$RegFull = 'HKLM:\SOFTWARE\Kammi\JEV-L1-StageB'
$RegParent = 'HKLM:\SOFTWARE\Kammi'
$TaskNames = @(
    'JevStageB-V03-Preflight-Compute',
    'JevStageB-V03-BuildDevPanel',
    'JevStageB-V03-ExtractFeatures',
    'JevStageB-V03-PredictOnly',
    'JevStageB-V03-ScoreAndReplay'
)

function Get-FileSha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Invoke-V3McpRaw {
    param([string]$Token, [int]$Id, [string]$Method, $Params)
    $payload = ([ordered]@{ jsonrpc = '2.0'; id = $Id; method = $Method; params = $Params } | ConvertTo-Json -Depth 16 -Compress)
    $code = 0; $content = ''
    try {
        $resp = Invoke-WebRequest -UseBasicParsing -Uri $V3Endpoint -Method Post -ContentType 'application/json' `
            -Headers @{ Accept = 'application/json, text/event-stream'; Authorization = "Bearer $Token" } -Body $payload -TimeoutSec 15
        $code = [int]$resp.StatusCode; $content = [string]$resp.Content
    } catch {
        if ($null -eq $_.Exception.Response) { throw }
        $code = [int]$_.Exception.Response.StatusCode
        $reader = [IO.StreamReader]::new($_.Exception.Response.GetResponseStream())
        try { $content = $reader.ReadToEnd() } finally { $reader.Dispose() }
        throw "HTTP $code on ${Method}: $content"
    }
    $json = $content | ConvertFrom-Json -ErrorAction Stop
    if ($null -ne $json.PSObject.Properties['error'] -and $null -ne $json.error) {
        throw "MCP error $($json.error.code) on ${Method}: $($json.error.message)"
    }
    if ($null -ne $json.result -and $null -ne $json.result.PSObject.Properties['isError'] -and $json.result.isError) {
        throw "MCP tool error on ${Method}: $content"
    }
    return $json.result
}

# --- 1. Preflight fail-closed checks BEFORE mutating host ---
$pinned = [ordered]@{
    'run_stage_b_native_v03.py'       = @{ path = (Join-Path $Pkg3Dir 'run_stage_b_native_v03.py'); sha = '9b59604e238405772a0d60a063812fbdf200b2746323458afadeb27c5a994036' }
    'stage_b_controls_v03.py'         = @{ path = (Join-Path $Pkg3Dir 'stage_b_controls_v03.py'); sha = '20508789691c217236f33675c87dabc35551254e703f2023508f01521c5a1707' }
    'stage_b_job_v03.py'              = @{ path = (Join-Path $Pkg3Dir 'stage_b_job_v03.py'); sha = '2b038888e7598447db19e0fb5fd115f845fc11ac7b9098dff40dc00cf72961ea' }
    'stage_b_worker_v03.py'           = @{ path = (Join-Path $Pkg3Dir 'stage_b_worker_v03.py'); sha = 'bf16cdd7059293003f016df2639cbe76fe919f3301001426bcc1e6e51f1c2589' }
    'generator_dev_v02_release.exe'   = @{ path = 'D:\cargo-targets\jev-l1-stage-b-generator-dev-v02\release\jev-l1-stage-b-dev-panel-generator-v01.exe'; sha = '0542a21b873e4a962df99ffb24902db35d6663949ee8622af25abb092cd80f59' }
    'build_l1_exclusion_sets_v01.py'  = @{ path = (Join-Path $Pkg2Dir 'build_l1_exclusion_sets_v01.py'); sha = '2886a1b87ba098726006db49701b6236193c6cbfc75a05dcb17746bb6ec49c26' }
    'pkg1_binding.json'               = @{ path = (Join-Path $PrepRoot 'package1_checkpoint_identity\stage-b-checkpoint-and-backbone-binding-v01.json'); sha = 'ffde7d51610275c925e0014eeb06f4d720309683cc6360c037df2069e78e4fb4' }
    'blind_comparison_receipt.json'   = @{ path = $BlindSrc; sha = '674a3af44aada0234271a32f604fa6c32ab0367820547bba801ec0d0c71afa04' }
}
foreach ($k in $pinned.Keys) {
    $actual = Get-FileSha256 $pinned[$k].path
    if ($actual -cne $pinned[$k].sha) { throw "Pinned asset hash mismatch for ${k}: $actual" }
}
if ((Get-FileSha256 $PythonExe) -cne (Get-FileSha256 $OrigPythonExe)) {
    throw "Staged python.exe hash mismatch vs $OrigPythonExe"
}
$health = Invoke-RestMethod -Uri $V3Health -TimeoutSec 5
if ($health.status -cne 'ok') { throw 'Kammi V3 daemon on 127.0.0.1:4193 is not healthy.' }
if (-not (Test-Path -LiteralPath $V3TokenFile -PathType Leaf)) { throw "Missing $V3TokenFile" }
if (-not (Test-Path -LiteralPath $VramSoakPath -PathType Leaf)) { throw "Missing Phase 1 soak receipt: $VramSoakPath" }
$soakDoc = Get-Content -Raw -LiteralPath $VramSoakPath | ConvertFrom-Json
if (-not [bool]$soakDoc.passed_floor) { throw "Phase 1 VRAM soak failed floor ($($soakDoc.min_free_mib) MiB)." }

if (Test-Path -LiteralPath $FlightRoot) { throw "Refusing to overwrite existing FlightRoot: $FlightRoot" }
foreach ($u in $CustodyUser, $ComputeUser) {
    if (Get-LocalUser -Name $u -ErrorAction SilentlyContinue) { throw "Local account already exists: $u" }
}
foreach ($t in $TaskNames) {
    if (Get-ScheduledTask -TaskPath '\' -TaskName $t -ErrorAction SilentlyContinue) { throw "Scheduled task already exists: $t" }
}

# Backup any existing HKLM\SOFTWARE\Kammi before modification
New-Item -ItemType Directory -Path $PreservationDir -Force | Out-Null
$hklmBackupReg = Join-Path $PreservationDir 'hklm-kammi-before-v03.reg'
$hklmBackupJson = Join-Path $PreservationDir 'hklm-backup-status-v01.json'
if (Test-Path -LiteralPath $RegParent) {
    & reg.exe export 'HKLM\SOFTWARE\Kammi' $hklmBackupReg /y | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "reg export failed with exit $LASTEXITCODE" }
    $existedBefore = $true
} else {
    $existedBefore = $false
}
[IO.File]::WriteAllText($hklmBackupJson, ([ordered]@{
    schema = 'jev-l1-stage-b-hklm-backup-status-v01'
    observed_utc = [DateTime]::UtcNow.ToString('o')
    hklm_kammi_existed_before = $existedBefore
    reg_export_path = if ($existedBefore) { $hklmBackupReg } else { $null }
} | ConvertTo-Json -Depth 4), [Text.UTF8Encoding]::new($false))

$relayBytes = [IO.File]::ReadAllBytes($RelayCsPath)
Add-Type -Language CSharp -TypeDefinition ([Text.Encoding]::UTF8.GetString($relayBytes))

$admins = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$users = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-545')
$shugaSid = ([Security.Principal.NTAccount]::new("$env:COMPUTERNAME\shuga")).Translate([Security.Principal.SecurityIdentifier])

function New-ScopedDir([string]$Path, [Security.AccessControl.FileSystemAccessRule[]]$ExtraRules) {
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($p in @($system, $admins)) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($p, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    }
    foreach ($r in $ExtraRules) { $acl.AddAccessRule($r) }
    $null = [IO.Directory]::CreateDirectory($Path, $acl)
}

function Set-ReadOnlyTreeFast([string]$RootPath, [Security.Principal.SecurityIdentifier[]]$Readers) {
    $dacl = [Security.AccessControl.DirectorySecurity]::new()
    $dacl.SetOwner($admins)
    $dacl.SetAccessRuleProtection($true, $false)
    foreach ($p in @($system, $admins)) {
        $dacl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($p, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    }
    foreach ($r in $Readers) {
        $dacl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($r, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    }
    Set-Acl -LiteralPath $RootPath -AclObject $dacl
    $icacls = Join-Path $env:SystemRoot 'System32\icacls.exe'
    $subPath = Join-Path $RootPath '*'
    & $icacls $RootPath /setowner 'BUILTIN\Administrators' /T /C /Q | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls /setowner failed on $RootPath ($LASTEXITCODE)" }
    & $icacls $subPath /reset /T /C /Q | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls /reset failed on $subPath ($LASTEXITCODE)" }
}

function New-RandomPassword {
    $raw = [byte[]]::new(32)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($raw) } finally { $rng.Dispose() }
    try { return 'aA1!' + [Convert]::ToBase64String($raw) }
    finally { [Array]::Clear($raw, 0, $raw.Length) }
}

function Register-NonAdminTask {
    param(
        [string]$TaskName,
        [string]$UserName,
        [string]$Password,
        [Security.Principal.SecurityIdentifier]$UserSid,
        [string]$TaskArgs,
        [int]$MinutesLimit
    )
    $svc = New-Object -ComObject 'Schedule.Service'
    $svc.Connect()
    $fld = $svc.GetFolder('\')
    $usr = "$env:COMPUTERNAME\$UserName"
    $tsk = $svc.NewTask(0)
    $tsk.RegistrationInfo.Description = "JEV-L1 Stage B v03 non-admin task ($TaskName)"
    $tsk.Settings.ExecutionTimeLimit = "PT${MinutesLimit}M"
    $tsk.Settings.MultipleInstances = 2
    $tsk.Settings.DisallowStartIfOnBatteries = $false
    $tsk.Settings.StopIfGoingOnBatteries = $false
    $tsk.Principal.UserId = $usr
    $tsk.Principal.LogonType = 1
    $tsk.Principal.RunLevel = 0
    $act = $tsk.Actions.Create(0)
    $act.Path = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $act.Arguments = $TaskArgs
    $dacl = "D:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;$($UserSid.Value))(A;;FR;;;$($shugaSid.Value))"
    return $fld.RegisterTaskDefinition($TaskName, $tsk, 18, $usr, $Password, 1, $dacl)
}

# --- 2. Provision two fresh non-admin users + grant SeBatchLogonRight ---
$custodyPw = New-RandomPassword
$computePw = New-RandomPassword
$custodySec = ConvertTo-SecureString $custodyPw -AsPlainText -Force
$computeSec = ConvertTo-SecureString $computePw -AsPlainText -Force

try {
    $custodyAcct = New-LocalUser -Name $CustodyUser -Password $custodySec -Description 'JEV-L1 Stage B v03 non-admin Custody principal'
    $computeAcct = New-LocalUser -Name $ComputeUser -Password $computeSec -Description 'JEV-L1 Stage B v03 non-admin Compute principal'
    $custodySid = $custodyAcct.SID
    $computeSid = $computeAcct.SID

    foreach ($sidObj in @($custodySid, $computeSid)) {
        $b = [byte[]]::new($sidObj.BinaryLength)
        $sidObj.GetBinaryForm($b, 0)
        [E012V12BatchLogon]::Grant($b)
    }

    # --- 3. Lock Python runtime read-only for Custody/Compute/shuga ---
    Set-ReadOnlyTreeFast (Split-Path -Parent $PythonDir) @($custodySid, $computeSid, $shugaSid)

    # --- 4. Provision D:\kammi-stageb-flight-v03 protected hierarchy ---
    # Root grants Traverse+ReadAttributes+List non-inheriting ('None','None') so child folders isolate cleanly
    New-ScopedDir $FlightRoot @(
        [Security.AccessControl.FileSystemAccessRule]::new($custodySid, 'ReadAndExecute', 'None', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($computeSid, 'ReadAndExecute', 'None', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($shugaSid, 'ReadAndExecute', 'None', 'None', 'Allow')
    )

    $custodyDir = Join-Path $FlightRoot 'custody'
    $authorityDir = Join-Path $FlightRoot 'authority'
    $inputsDir = Join-Path $FlightRoot 'inputs'
    $publicDir = Join-Path $FlightRoot 'public'
    $runsDir = Join-Path $FlightRoot 'runs'
    $stateDir = Join-Path $FlightRoot 'state'
    $receiptsDir = Join-Path $FlightRoot 'receipts'

    New-ScopedDir $custodyDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($custodySid, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($computeSid, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Deny')
    )
    New-ScopedDir $authorityDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($custodySid, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($computeSid, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($shugaSid, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
    New-ScopedDir $publicDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($custodySid, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($computeSid, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($shugaSid, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
    New-ScopedDir $runsDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($custodySid, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($computeSid, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($shugaSid, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
    New-ScopedDir $stateDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($custodySid, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($computeSid, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($shugaSid, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
    New-ScopedDir $receiptsDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($custodySid, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($computeSid, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($shugaSid, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )

    # Create crypto canary inside custody\ (readable by Custody only; explicit DENY Compute)
    $canaryPath = Join-Path $custodyDir 'compute-denial-canary.bin'
    $canaryBytes = [byte[]]::new(64)
    $rngC = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rngC.GetBytes($canaryBytes) } finally { $rngC.Dispose() }
    [IO.File]::WriteAllBytes($canaryPath, $canaryBytes)
    $canaryAcl = [Security.AccessControl.FileSecurity]::new()
    $canaryAcl.SetOwner($admins)
    $canaryAcl.SetAccessRuleProtection($true, $false)
    foreach ($p in @($system, $admins)) {
        $canaryAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($p, 'FullControl', 'None', 'None', 'Allow'))
    }
    $canaryAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($custodySid, 'Read', 'None', 'None', 'Allow'))
    $canaryAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($computeSid, 'FullControl', 'None', 'None', 'Deny'))
    Set-Acl -LiteralPath $canaryPath -AclObject $canaryAcl
    $canarySha = Get-FileSha256 $canaryPath

    # Stage task runner + preflight probe scripts read-only under authority\
    $taskHelperPath = Join-Path $authorityDir 'Invoke-StageBTask-v03.ps1'
    $probePyPath = Join-Path $authorityDir 'stage_b_preflight_probe_v03.py'
    Copy-Item -LiteralPath (Join-Path $AdmDir 'Invoke-StageBTask-v03.ps1') -Destination $taskHelperPath -Force
    Copy-Item -LiteralPath (Join-Path $AdmDir 'stage_b_preflight_probe_v03.py') -Destination $probePyPath -Force

    # --- 5. Stage inputs\ (exclusions + blind receipt) & lock Read-Only ---
    & $PythonExe -I -B $pinned['build_l1_exclusion_sets_v01.py'].path --authorized-output-dir $inputsDir | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "build_l1_exclusion_sets_v01.py failed with exit $LASTEXITCODE" }
    $exclPath = Join-Path $inputsDir 'l1-field-exclusion-domain-hashes-v01.json'
    $exclSha = Get-FileSha256 $exclPath
    $blindDst = Join-Path $inputsDir 'blind-comparison-receipt-v01.json'
    Copy-Item -LiteralPath $BlindSrc -Destination $blindDst -Force
    if ((Get-FileSha256 $blindDst) -cne $pinned['blind_comparison_receipt.json'].sha) { throw 'Staged blind receipt hash drift.' }
    Set-ReadOnlyTreeFast $inputsDir @($custodySid, $computeSid, $shugaSid)

    # --- 6. Compute exact 17 admitted code hashes via run_stage_b_native_v03.code_files ---
    $codeJson = & $PythonExe -I -B -c "
import json, sys
from pathlib import Path
sys.path.insert(0, r'$Pkg3Dir')
import run_stage_b_native_v03 as d
import stage_b_controls_v03 as c
cf = d.code_files(Path(r'$PythonExe').resolve())
print(json.dumps({k: c.sha_file(v) for k, v in cf.items()}, indent=2))
"
    if ($LASTEXITCODE -ne 0) { throw 'Failed to compute admitted_code_sha256s.' }
    $admittedCodeMap = $codeJson | ConvertFrom-Json

    # --- 7. Register JEV-L1 Stage B Admission Grant node in Kammi V3 (127.0.0.1:4193) ---
    $tokens = Get-Content -Raw -LiteralPath $V3TokenFile | ConvertFrom-Json
    $custodyToken = [string]$tokens.custody_token
    if ([string]::IsNullOrWhiteSpace($custodyToken)) { throw 'Missing custody_token in V3 tokens.json.' }

    try {
        $rpcId = 1
        $null = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'initialize' -Params @{
            protocolVersion = '2025-03-26'; capabilities = @{}; clientInfo = @{ name = 'jev-l1-stage-b-v03-installer'; version = '1.0' }
        }
        $v3NodeRes = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{
            name = 'graph_upsert_node'
            arguments = @{
                namespace = 'custody'
                id = 'jev-l1-stage-b-v03-admission-grant-build-dev-panel'
                kind = 'grant'
                title = "JEV-L1 Stage B v03 Custody Admission & BuildDevPanel Grant ($FlightId)"
                summary = 'Admits JEV-L1 Stage B 64-history development flight under sole Kammi V3 custody; dual non-admin principals enforced via HKLM binding.'
                tags = @('jev-l1', 'stage-b', 'v03', 'custody-grant', 'build-dev-panel')
                evidence_sha256 = $pinned['pkg1_binding.json'].sha
                source_uri = 'docs/jev-l1-stage-b-native-v03-handoff-20261122.md'
                metadata = @{
                    flight_id = $FlightId
                    flight_root = $FlightRoot
                    custody_sid = $custodySid.Value
                    compute_sid = $computeSid.Value
                    exclusion_projection_sha256 = $exclSha
                    blind_receipt_sha256 = $pinned['blind_comparison_receipt.json'].sha
                    custody_canary_sha256 = $canarySha
                    vram_soak_min_free_mib = [int]$soakDoc.min_free_mib
                }
            }
        }
        $v3ContentSha = [string]$v3NodeRes.structuredContent.content_sha256
        if ($v3ContentSha -notmatch '^[0-9a-f]{64}$') { throw "Unexpected V3 content_sha256: $v3ContentSha" }
        $libraryEvent = "sha256:$v3ContentSha"
        $null = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_checkpoint'; arguments = @{} }
        $consRes = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_verify_consistency'; arguments = @{} }
        if (-not [bool]$consRes.structuredContent.consistent) { throw 'Kammi V3 graph consistency check returned false.' }
    } finally {
        $custodyToken = $null
    }

    # --- 8. Write BuildDevPanel grant & Custody Policy JSON, then lock authority\ ---
    $expiresUtc = [DateTime]::UtcNow.AddDays(7).ToString('o')
    $buildGrantPath = Join-Path $authorityDir 'BuildDevPanel-grant-v03.json'
    $buildGrant = [ordered]@{
        schema = 'jev-l1-stage-b-prep-grant-v03'
        phase = 'BUILD_DEV_PANEL'
        status = 'AUTHORIZED'
        flight_id = $FlightId
        actor_sid = $custodySid.Value
        library_event = $libraryEvent
        expires_utc = $expiresUtc
        custody_canary_sha256 = $canarySha
        exclusion_projection_sha256 = $exclSha
        network_control = 'APPLICATION_OFFLINE_FLAGS_ACCEPTED'
        scratch_control = 'CUMULATIVE_POST_RUN_MEASUREMENT_ACCEPTED'
        cpu_control = 'JOB_USER_TIME_WITH_TOTAL_CPU_SUPERVISION_ACCEPTED'
        admitted_code_sha256s = $admittedCodeMap
    }
    [IO.File]::WriteAllText($buildGrantPath, ($buildGrant | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    $buildGrantSha = Get-FileSha256 $buildGrantPath

    $policyPath = Join-Path $authorityDir 'jev-l1-stage-b-custody-policy-v03.json'
    $policyObj = [ordered]@{
        schema = 'jev-l1-stage-b-custody-policy-v03'
        flight_id = $FlightId
        flight_root = $FlightRoot
        allow_initialize = $true
        custody_canary_sha256 = $canarySha
        actor_sids = [ordered]@{
            BuildDevPanel   = $custodySid.Value
            ExtractFeatures = $computeSid.Value
            PredictOnly     = $computeSid.Value
            ScoreAndReplay  = $custodySid.Value
        }
        grants = [ordered]@{
            BuildDevPanel = [ordered]@{
                path = $buildGrantPath
                sha256 = $buildGrantSha
                library_event = $libraryEvent
            }
        }
    }
    [IO.File]::WriteAllText($policyPath, ($policyObj | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    $policySha = Get-FileSha256 $policyPath

    Set-ReadOnlyTreeFast $authorityDir @($custodySid, $computeSid, $shugaSid)

    # --- 9. Write HKLM\SOFTWARE\Kammi\JEV-L1-StageB Binding & Harden ACL (64-bit native RegistryKey) ---
    $bindingJson = ([ordered]@{ policy_path = $policyPath; policy_sha256 = $policySha } | ConvertTo-Json -Compress)
    $racl = [Security.AccessControl.RegistrySecurity]::new()
    $racl.SetAccessRuleProtection($true, $false)
    foreach ($p in @($system, $admins)) {
        $racl.AddAccessRule([Security.AccessControl.RegistryAccessRule]::new($p, 'FullControl', 'ContainerInherit', 'None', 'Allow'))
    }
    foreach ($r in @($users, $custodySid, $computeSid)) {
        $racl.AddAccessRule([Security.AccessControl.RegistryAccessRule]::new($r, 'ReadKey', 'ContainerInherit', 'None', 'Allow'))
    }

    $hklm = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
    try {
        $parentSub = $hklm.CreateSubKey('SOFTWARE\Kammi', [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree)
        try {
            $sub = $parentSub.CreateSubKey('JEV-L1-StageB', [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree)
            try {
                $sub.SetValue('Binding', $bindingJson, [Microsoft.Win32.RegistryValueKind]::String)
                $sub.SetAccessControl($racl)
            } finally {
                $sub.Dispose()
            }
            $parentSub.SetAccessControl($racl)
        } finally {
            $parentSub.Dispose()
        }
    } finally {
        $hklm.Dispose()
    }

    # --- 10. Register non-admin Scheduled Tasks ---
    $driverPy = $pinned['run_stage_b_native_v03.py'].path
    $preflightReceiptOut = Join-Path $receiptsDir 'task-preflight-probe-v03.json'
    $taskSpecs = @(
        @{ Name = 'JevStageB-V03-Preflight-Compute'; User = $ComputeUser; Pw = $computePw; Sid = $computeSid; Phase = 'PreflightProbe'; Target = $probePyPath; Receipt = $preflightReceiptOut; Mins = 5 },
        @{ Name = 'JevStageB-V03-BuildDevPanel';     User = $CustodyUser; Pw = $custodyPw; Sid = $custodySid; Phase = 'BuildDevPanel';  Target = $driverPy;    Receipt = (Join-Path $receiptsDir 'task-BuildDevPanel.json'); Mins = 60 },
        @{ Name = 'JevStageB-V03-ExtractFeatures';   User = $ComputeUser; Pw = $computePw; Sid = $computeSid; Phase = 'ExtractFeatures'; Target = $driverPy;   Receipt = (Join-Path $receiptsDir 'task-ExtractFeatures.json'); Mins = 360 },
        @{ Name = 'JevStageB-V03-PredictOnly';       User = $ComputeUser; Pw = $computePw; Sid = $computeSid; Phase = 'PredictOnly';     Target = $driverPy;   Receipt = (Join-Path $receiptsDir 'task-PredictOnly.json'); Mins = 360 },
        @{ Name = 'JevStageB-V03-ScoreAndReplay';    User = $CustodyUser; Pw = $custodyPw; Sid = $custodySid; Phase = 'ScoreAndReplay';  Target = $driverPy;   Receipt = (Join-Path $receiptsDir 'task-ScoreAndReplay.json'); Mins = 60 }
    )
    foreach ($ts in $taskSpecs) {
        $argStr = "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$taskHelperPath`" -Phase $($ts.Phase) -PythonExe `"$PythonExe`" -TargetScript `"$($ts.Target)`" -ReceiptPath `"$($ts.Receipt)`""
        $null = Register-NonAdminTask -TaskName $ts.Name -UserName $ts.User -Password $ts.Pw -UserSid $ts.Sid -TaskArgs $argStr -MinutesLimit $ts.Mins
    }

    # --- 11. Run Phase 3 Compute Preflight Gate Task immediately ---
    $svcWait = New-Object -ComObject 'Schedule.Service'
    $svcWait.Connect()
    $fldWait = $svcWait.GetFolder('\')
    $tPref = $fldWait.GetTask('JevStageB-V03-Preflight-Compute')
    $prevRun = $tPref.LastRunTime
    $null = $tPref.Run($null)
    $deadline = [DateTime]::UtcNow.AddMinutes(3)
    while ([DateTime]::UtcNow -lt $deadline) {
        Start-Sleep -Seconds 1
        $tCur = $fldWait.GetTask('JevStageB-V03-Preflight-Compute')
        if ($tCur.LastRunTime -ne $prevRun -and $tCur.State -notin @(2, 4)) { break }
    }
    $tFinal = $fldWait.GetTask('JevStageB-V03-Preflight-Compute')
    if ([int]$tFinal.LastTaskResult -ne 0) {
        throw "JevStageB-V03-Preflight-Compute exited with $($tFinal.LastTaskResult). Inspect $preflightReceiptOut"
    }

    $installReceipt = [ordered]@{
        schema = 'jev-l1-stage-b-phase2-install-receipt-v01'
        status = 'PHASE_2_LOCKED_AND_PHASE_3_COMPUTE_GATE_PASS'
        observed_utc = [DateTime]::UtcNow.ToString('o')
        flight_id = $FlightId
        flight_root = $FlightRoot
        python_exe = $PythonExe
        custody_account = "$env:COMPUTERNAME\$CustodyUser"
        custody_sid = $custodySid.Value
        compute_account = "$env:COMPUTERNAME\$ComputeUser"
        compute_sid = $computeSid.Value
        custody_canary_sha256 = $canarySha
        exclusion_projection_sha256 = $exclSha
        v3_grant_node_key = 'custody:jev-l1-stage-b-v03-admission-grant-build-dev-panel'
        v3_library_event = $libraryEvent
        policy_path = $policyPath
        policy_sha256 = $policySha
        build_dev_panel_grant_sha256 = $buildGrantSha
        hklm_key = "HKLM\$RegKeyPath"
        hklm_acl_sddl = (Get-Acl -LiteralPath $RegFull).Sddl
        compute_preflight_task_result = [int]$tFinal.LastTaskResult
        compute_preflight_receipt = (Join-Path $receiptsDir 'phase3-compute-preflight-v03.json')
    }
    $installReceiptPath = Join-Path $PreservationDir 'phase2-install-receipt-v01.json'
    [IO.File]::WriteAllText($installReceiptPath, ($installReceipt | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    Write-Output "STAGE_B_V03_INSTALLED_OK receipt=$installReceiptPath"
} finally {
    $custodySec.Dispose()
    $computeSec.Dispose()
    $custodyPw = $null
    $computePw = $null
}
