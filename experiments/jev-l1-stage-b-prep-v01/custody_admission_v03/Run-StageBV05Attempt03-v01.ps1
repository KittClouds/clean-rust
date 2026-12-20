#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Preserves attempt-01 and attempt-02 untouched, logs attempt-02's Option A FP32 midpoint stop in
    Kammi V3, provisions fresh D:\kammi-stageb-flight-v05-attempt03 using versioned Option A files
    (stage_b_instrument_v02.py + run_stage_b_native_v05_predict.py + stage_b_worker_v05.py +
    run_stage_b_native_v05.py), and executes the full fail-closed Phase 4 sequence with pre-scoring
    ND-BANK06-AUDIT-01 gate, post-seal scoring under JevStageBCustody, and V3 final closeout.
#>
[CmdletBinding()]
param(
    [string]$Attempt1Root = 'D:\kammi-stageb-flight-v03',
    [string]$Attempt2Root = 'D:\kammi-stageb-flight-v03-attempt02',
    [string]$FlightId = 'jev-l1-stage-b-dev-v05-attempt03-20261126',
    [string]$FlightRoot = 'D:\kammi-stageb-flight-v05-attempt03',
    [string]$PythonExe = 'D:\kammi-stageb-runtime\Python313\python.exe',
    [string]$PreservationDir = 'D:\kammi-preservation\jev-l1-stage-b-v03',
    [string]$FirewallRuleName = 'Kammi-JevStageB-V03-Compute-Outbound-Block'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or -not [Environment]::Is64BitProcess) {
    throw 'Run Run-StageBV05Attempt03-v01.ps1 from 64-bit Administrator Windows PowerShell 5.1.'
}

$RepoRoot = 'C:\code land\clean-rust'
$PrepRoot = Join-Path $RepoRoot 'experiments\jev-l1-stage-b-prep-v01'
$Pkg3Dir = Join-Path $PrepRoot 'package3_executable_instrument'
$AdmDir = $PSScriptRoot
$DriverV05 = Join-Path $Pkg3Dir 'run_stage_b_native_v05.py'
$InstV02 = Join-Path $Pkg3Dir 'stage_b_instrument_v02.py'
$WorkerV05 = Join-Path $Pkg3Dir 'stage_b_worker_v05.py'
$PredV05 = Join-Path $Pkg3Dir 'run_stage_b_native_v05_predict.py'
$JobV04 = Join-Path $Pkg3Dir 'stage_b_job_v04.py'
$V3Endpoint = 'http://127.0.0.1:4193/mcp'
$V3Health = 'http://127.0.0.1:4193/health'
$V3TokenFile = 'C:\ProgramData\KammiV3\server\tokens.json'
$RegKeyPath = 'SOFTWARE\Kammi\JEV-L1-StageB'
$CloseoutDir = Join-Path $PreservationDir 'flight-v05-attempt03-closeout'

$admins = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$shugaSid = ([Security.Principal.NTAccount]::new("$env:COMPUTERNAME\shuga")).Translate([Security.Principal.SecurityIdentifier])

function Get-FileSha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-VramSnapshot([string]$Label) {
    $raw = (& "$env:SystemRoot\System32\nvidia-smi.exe" --query-gpu=name,memory.total,memory.used,memory.free --format=csv,noheader,nounits).Trim()
    $parts = $raw -split ','
    $name = $parts[0].Trim()
    $total = [int]$parts[1].Trim()
    $used = [int]$parts[2].Trim()
    $free = [int]$parts[3].Trim()
    if ($name -cne 'NVIDIA GeForce RTX 3080') { throw "Unexpected GPU at ${Label}: $name" }
    if ($free -lt 8704) {
        throw "STAGE_B_VRAM_FLOOR_NOT_MET at ${Label}: ${free} MiB free < 8704 MiB required (${used}/${total} MiB used). Close GPU apps and retry."
    }
    Write-Output "[VRAM OK @ $Label] free=${free} MiB used=${used} MiB total=${total} MiB"
    return [ordered]@{
        label = $Label; observed_utc = [DateTime]::UtcNow.ToString('o')
        gpu_name = $name; memory_total_mib = $total; memory_used_mib = $used; memory_free_mib = $free
        floor_mib = 8704; passed = $true
    }
}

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

function Invoke-V3McpRaw {
    param([string]$Token, [int]$Id, [string]$Method, $Params)
    $payload = ([ordered]@{ jsonrpc = '2.0'; id = $Id; method = $Method; params = $Params } | ConvertTo-Json -Depth 16 -Compress)
    $code = 0; $content = ''
    try {
        $resp = Invoke-WebRequest -UseBasicParsing -Uri $V3Endpoint -Method Post -ContentType 'application/json' `
            -Headers @{ Accept = 'application/json, text/event-stream'; Authorization = "Bearer $Token" } -Body $payload -TimeoutSec 20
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

function Register-V3CustodyGrant {
    param([string]$Token, [ref]$RpcId, [string]$NodeId, [string]$Title, [string]$Summary, [string[]]$Tags, [string]$EvidenceSha, [hashtable]$Metadata)
    $idVal = $RpcId.Value; $RpcId.Value = $idVal + 1
    $res = Invoke-V3McpRaw -Token $Token -Id $idVal -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'
        arguments = @{
            namespace = 'custody'; id = $NodeId; kind = 'grant'
            title = $Title; summary = $Summary; tags = $Tags
            evidence_sha256 = $EvidenceSha
            source_uri = 'docs/jev-l1-stage-b-native-v03-handoff-20261122.md'
            metadata = $Metadata
        }
    }
    $csha = [string]$res.structuredContent.content_sha256
    if ($csha -notmatch '^[0-9a-f]{64}$') { throw "Unexpected V3 content_sha256 for $NodeId" }
    $ckId = $RpcId.Value; $RpcId.Value = $ckId + 1
    $null = Invoke-V3McpRaw -Token $Token -Id $ckId -Method 'tools/call' -Params @{ name = 'graph_checkpoint'; arguments = @{} }
    $cnId = $RpcId.Value; $RpcId.Value = $cnId + 1
    $cons = Invoke-V3McpRaw -Token $Token -Id $cnId -Method 'tools/call' -Params @{ name = 'graph_verify_consistency'; arguments = @{} }
    if (-not [bool]$cons.structuredContent.consistent) { throw "V3 consistency failed after $NodeId" }
    return "sha256:$csha"
}

function Update-PolicyAndHklmBinding {
    param([string]$PolicyPath, [string]$AuthorityDir, [hashtable]$PolicyOrdered, [Security.Principal.SecurityIdentifier]$CustodySid, [Security.Principal.SecurityIdentifier]$ComputeSid)
    [IO.File]::WriteAllText($PolicyPath, ($PolicyOrdered | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
    $policySha = Get-FileSha256 $PolicyPath
    Set-ReadOnlyTreeFast $AuthorityDir @($CustodySid, $ComputeSid, $shugaSid)
    $bindingJson = ([ordered]@{ policy_path = $PolicyPath; policy_sha256 = $policySha } | ConvertTo-Json -Compress)
    $hklm = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
    try {
        $sub = $hklm.OpenSubKey($RegKeyPath, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree)
        try { $sub.SetValue('Binding', $bindingJson, [Microsoft.Win32.RegistryValueKind]::String) } finally { $sub.Dispose() }
    } finally { $hklm.Dispose() }
    return $policySha
}

function Invoke-StageBScheduledTask {
    param([string]$TaskName, [string]$ExpectedPhase, [string]$ReceiptsDir, [string]$JournalPath, [int]$TimeoutMinutes)
    Write-Output "[$([DateTime]::UtcNow.ToString('HH:mm:ssZ'))] Starting $TaskName ($ExpectedPhase)..."
    $svc = New-Object -ComObject 'Schedule.Service'
    $svc.Connect()
    $fld = $svc.GetFolder('\')
    $tsk = $fld.GetTask($TaskName)
    $prevRun = $tsk.LastRunTime
    $null = $tsk.Run($null)
    $deadline = [DateTime]::UtcNow.AddMinutes($TimeoutMinutes)
    $timedOut = $false
    while ($true) {
        Start-Sleep -Seconds 2
        $cur = $fld.GetTask($TaskName)
        if ($cur.LastRunTime -ne $prevRun -and $cur.State -notin @(2, 4)) { break }
        if ([DateTime]::UtcNow -ge $deadline) {
            $timedOut = $true; try { $cur.Stop(0) } catch {}; Start-Sleep -Seconds 2; break
        }
    }
    $final = $fld.GetTask($TaskName)
    $taskReceiptPath = Join-Path $ReceiptsDir "task-$ExpectedPhase.json"
    if ($timedOut) { throw "Task $TaskName timed out after $TimeoutMinutes minutes." }
    if ([int]$final.LastTaskResult -ne 0) {
        $errDetail = if (Test-Path -LiteralPath $taskReceiptPath) { Get-Content -Raw -LiteralPath $taskReceiptPath } else { '(no task receipt)' }
        throw "Task $TaskName exited $($final.LastTaskResult): $errDetail"
    }
    $taskRec = Get-Content -Raw -LiteralPath $taskReceiptPath | ConvertFrom-Json
    if ([int]$taskRec.exit_code -ne 0) { throw "Task receipt exit_code != 0 for $ExpectedPhase" }

    $journal = Get-Content -Raw -LiteralPath $JournalPath | ConvertFrom-Json
    $last = @($journal.attempts)[-1]
    if ([string]$last.phase -cne $ExpectedPhase -or [string]$last.status -cne 'PASS' -or
        [int]$last.job.exit_code -ne 0 -or [int]$last.job.active_at_exit -ne 0 -or $null -ne $last.job.stop) {
        throw "Fail-closed journal check failed for ${ExpectedPhase}: $($last | ConvertTo-Json -Compress)"
    }
    Write-Output "[$([DateTime]::UtcNow.ToString('HH:mm:ssZ'))] $ExpectedPhase PASS (wall=$($last.job.wall_ms)ms cpu=$($last.cpu_ms)ms gpu=$($last.gpu_ms)ms active_at_exit=$($last.job.active_at_exit))"
    return $last
}

# --- Step 0: Fail-closed prechecks (preserve attempt-01 and attempt-02 untouched!) ---
$health = Invoke-RestMethod -Uri $V3Health -TimeoutSec 5
if ($health.status -cne 'ok') { throw 'Kammi V3 daemon on 127.0.0.1:4193 is not healthy.' }
if (Test-Path -LiteralPath $FlightRoot) { throw "Refusing to overwrite existing FlightRoot: $FlightRoot" }
if (Test-Path -LiteralPath $CloseoutDir) { throw "Refusing to overwrite existing CloseoutDir: $CloseoutDir" }

$vramSnapshots = @()
$vramSnapshots += Get-VramSnapshot -Label 'pre_attempt03_launch'

$att1Policy = Get-Content -Raw -LiteralPath (Join-Path $Attempt1Root 'authority\jev-l1-stage-b-custody-policy-v03.json') | ConvertFrom-Json
$custodySidStr = [string]$att1Policy.actor_sids.BuildDevPanel
$computeSidStr = [string]$att1Policy.actor_sids.PredictOnly
$custodySid = [Security.Principal.SecurityIdentifier]::new($custodySidStr)
$computeSid = [Security.Principal.SecurityIdentifier]::new($computeSidStr)
if ($custodySidStr -ceq $computeSidStr) { throw 'Custody and Compute SIDs must be distinct.' }

# Verify frozen v01/v02/v03 files remain byte-for-byte untouched
$frozenPinned = [ordered]@{
    'stage_b_instrument_v01.py'         = 'aece7c932ef79e30b16ff8543654f9c53ff0fdee1a166ebc95fa0e9d0d64af56'
    'stage_b_analyze_and_replay_v01.py' = 'c6fde32025206d3fc98b0bb686c87a61b47b91801d20e3f6f60f561b98f31b98'
    'run_stage_b_native_v02.py'         = '0130e206d15896f8be833e8bfb54dbb2aaf55617859fd278654edf569fe5baa0'
    'run_stage_b_native_v03.py'         = '9b59604e238405772a0d60a063812fbdf200b2746323458afadeb27c5a994036'
    'stage_b_controls_v03.py'           = '20508789691c217236f33675c87dabc35551254e703f2023508f01521c5a1707'
    'stage_b_job_v03.py'                = '2b038888e7598447db19e0fb5fd115f845fc11ac7b9098dff40dc00cf72961ea'
    'stage_b_worker_v03.py'             = 'bf16cdd7059293003f016df2639cbe76fe919f3301001426bcc1e6e51f1c2589'
}
foreach ($k in $frozenPinned.Keys) {
    $act = Get-FileSha256 (Join-Path $Pkg3Dir $k)
    if ($act -cne $frozenPinned[$k]) { throw "Frozen file mutated unexpectedly: $k" }
}

$computeSddl = "O:LSD:(A;;CC;;;$computeSidStr)"
$fwRule = Get-NetFirewallRule -Name $FirewallRuleName -ErrorAction SilentlyContinue
if ($null -eq $fwRule) {
    $fwRule = New-NetFirewallRule -Name $FirewallRuleName -DisplayName 'Kammi JEV-L1 Stage B v03 Compute Outbound Block' `
        -Direction Outbound -Action Block -Profile Any -Enabled True -LocalUser $computeSddl
}

# Compute exact 23 admitted code digests from run_stage_b_native_v05.code_files
$codeJson = & $PythonExe -I -B -c "
import json, sys
from pathlib import Path
sys.path.insert(0, r'$Pkg3Dir')
import run_stage_b_native_v05 as d
import stage_b_controls_v03 as c
cf = d.code_files(Path(r'$PythonExe').resolve())
print(json.dumps({k: c.sha_file(v) for k, v in cf.items()}, sort_keys=True))
"
if ($LASTEXITCODE -ne 0) { throw 'Failed computing 23/23 v05 code hashes.' }
$admittedCodeMap = $codeJson | ConvertFrom-Json

# --- Step 1: Provision fresh D:\kammi-stageb-flight-v05-attempt03 with hardened ACLs ---
New-ScopedDir $FlightRoot @(
    [Security.AccessControl.FileSystemAccessRule]::new($custodySid, 'ReadAndExecute', 'None', 'None', 'Allow'),
    [Security.AccessControl.FileSystemAccessRule]::new($computeSid, 'ReadAndExecute', 'None', 'None', 'Allow'),
    [Security.AccessControl.FileSystemAccessRule]::new($shugaSid, 'ReadAndExecute', 'None', 'None', 'Allow')
)
$CustodyDir = Join-Path $FlightRoot 'custody'
$AuthorityDir = Join-Path $FlightRoot 'authority'
$InputsDir = Join-Path $FlightRoot 'inputs'
$PublicDir = Join-Path $FlightRoot 'public'
$PublicDevDir = Join-Path $PublicDir 'dev'
$RunsDir = Join-Path $FlightRoot 'runs'
$StateDir = Join-Path $FlightRoot 'state'
$ReceiptsDir = Join-Path $FlightRoot 'receipts'
$PolicyPath = Join-Path $AuthorityDir 'jev-l1-stage-b-custody-policy-v03.json'
$JournalPath = Join-Path $StateDir 'aggregate-resource-journal-v03.json'

New-ScopedDir $CustodyDir @(
    [Security.AccessControl.FileSystemAccessRule]::new($custodySid, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow'),
    [Security.AccessControl.FileSystemAccessRule]::new($computeSid, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Deny')
)
foreach ($roDir in @($AuthorityDir, $InputsDir)) {
    New-ScopedDir $roDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($custodySid, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($computeSid, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($shugaSid, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
}
foreach ($rwDir in @($PublicDir, $RunsDir, $StateDir, $ReceiptsDir)) {
    New-ScopedDir $rwDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($custodySid, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($computeSid, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($shugaSid, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
}

$canaryPath = Join-Path $CustodyDir 'compute-denial-canary.bin'
$canaryBytes = [byte[]]::new(64)
$rngC = [Security.Cryptography.RandomNumberGenerator]::Create()
try { $rngC.GetBytes($canaryBytes) } finally { $rngC.Dispose() }
[IO.File]::WriteAllBytes($canaryPath, $canaryBytes)
$canaryAcl = [Security.AccessControl.FileSecurity]::new()
$canaryAcl.SetOwner($admins)
$canaryAcl.SetAccessRuleProtection($true, $false)
foreach ($p in @($system, $admins)) { $canaryAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($p, 'FullControl', 'None', 'None', 'Allow')) }
$canaryAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($custodySid, 'Read', 'None', 'None', 'Allow'))
$canaryAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($computeSid, 'FullControl', 'None', 'None', 'Deny'))
Set-Acl -LiteralPath $canaryPath -AclObject $canaryAcl
$canarySha = Get-FileSha256 $canaryPath

foreach ($f in @('l1-field-exclusion-domain-hashes-v01.json', 'l1-exclusion-receipt-v01.json', 'blind-comparison-receipt-v01.json')) {
    Copy-Item -LiteralPath (Join-Path $Attempt1Root "inputs\$f") -Destination (Join-Path $InputsDir $f) -Force
}
$exclSha = Get-FileSha256 (Join-Path $InputsDir 'l1-field-exclusion-domain-hashes-v01.json')
if ((Get-FileSha256 (Join-Path $InputsDir 'blind-comparison-receipt-v01.json')) -cne '674a3af44aada0234271a32f604fa6c32ab0367820547bba801ec0d0c71afa04') {
    throw 'Blind receipt hash mismatch.'
}
Set-ReadOnlyTreeFast $InputsDir @($custodySid, $computeSid, $shugaSid)

# Redirect existing Scheduled Tasks via Admin-owned attempt-01 authority\active-target-v04.json
$att1Auth = Join-Path $Attempt1Root 'authority'
Copy-Item -LiteralPath (Join-Path $AdmDir 'Invoke-StageBTask-v03.ps1') -Destination (Join-Path $att1Auth 'Invoke-StageBTask-v03.ps1') -Force
[IO.File]::WriteAllText((Join-Path $att1Auth 'active-target-v04.json'), ([ordered]@{
    schema = 'jev-l1-stage-b-task-redirect-v04'
    flight_id = $FlightId
    flight_root = $FlightRoot
    driver_script = $DriverV05
    receipts_dir = $ReceiptsDir
} | ConvertTo-Json -Depth 4), [Text.UTF8Encoding]::new($false))
Set-ReadOnlyTreeFast $att1Auth @($custodySid, $computeSid, $shugaSid)

$tokens = Get-Content -Raw -LiteralPath $V3TokenFile | ConvertFrom-Json
$custodyToken = [string]$tokens.custody_token
if ([string]::IsNullOrWhiteSpace($custodyToken)) { throw 'Missing custody_token in V3 tokens.json.' }

$rpcId = 1
$v3Events = [ordered]@{}
$phase3PatchScript = Join-Path $AdmDir 'Complete-Phase3Preflight-v01.ps1'
$phase3PatchSha = Get-FileSha256 $phase3PatchScript

try {
    $null = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'initialize' -Params @{
        protocolVersion = '2025-03-26'; capabilities = @{}; clientInfo = @{ name = 'jev-l1-stage-b-v05-attempt03'; version = '1.0' }
    }

    # Record attempt-02 preserved STOPPED receipt in V3
    $att2JournalSha = Get-FileSha256 (Join-Path $Attempt2Root 'state\aggregate-resource-journal-v03.json')
    $null = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'
        arguments = @{
            namespace = 'custody'
            id = 'jev-l1-stage-b-v04-attempt02-stop-receipt'
            kind = 'receipt'
            title = 'JEV-L1 Stage B v04 Attempt-02 Stop Receipt (Option A FP32 raw midpoint 1.192e-5 vs 1e-5)'
            summary = 'BuildDevPanel PASSED, ExtractFeatures PASSED (max_abs_error=0.0), PredictOnly passed 3/3 custody denials and 128-ckpt parity, then stopped on 1.192e-5 FP32 raw midpoint residual vs 1e-5 absolute tolerance. Preserved untouched; superseded by Option A stage_b_instrument_v02.py (FP64 <= 1e-12 + FP32 allclose atol=1e-5, rtol=1e-5).'
            tags = @('jev-l1', 'stage-b', 'v04', 'attempt-02', 'stopped-reconciled', 'option-a')
            evidence_sha256 = $att2JournalSha
            source_uri = (Join-Path $Attempt2Root 'state\aggregate-resource-journal-v03.json')
            metadata = @{
                preserved_attempt2_root = $Attempt2Root; targets_opened = $false; held_out_opened_or_bound = $false
                observed_raw_midpoint_residual = 1.1920928955078125e-05
                superseding_instrument = 'stage_b_instrument_v02.py'
                superseding_instrument_sha256 = (Get-FileSha256 $InstV02)
            }
        }
    }

    # --- Stage 1: BuildDevPanel ---
    $buildEvent = Register-V3CustodyGrant -Token $custodyToken -RpcId ([ref]$rpcId) `
        -NodeId 'jev-l1-stage-b-v05-attempt03-grant-build-dev-panel' `
        -Title "JEV-L1 Stage B v05 Attempt-03 BuildDevPanel Grant ($FlightId)" `
        -Summary 'Admits Option A attempt-03 BuildDevPanel (FP64 <= 1e-12 midpoint assertion + FP32 allclose atol=1e-5, rtol=1e-5; frozen v01/v03 untouched).' `
        -Tags @('jev-l1', 'stage-b', 'v05', 'attempt-03', 'option-a', 'custody-grant', 'build-dev-panel') `
        -EvidenceSha $exclSha `
        -Metadata @{ flight_id = $FlightId; flight_root = $FlightRoot; driver_v05_sha256 = (Get-FileSha256 $DriverV05); inst_v02_sha256 = (Get-FileSha256 $InstV02); custody_sid = $custodySidStr }
    $v3Events['BuildDevPanel'] = $buildEvent

    $buildGrantPath = Join-Path $AuthorityDir 'BuildDevPanel-grant-v03.json'
    $buildGrant = [ordered]@{
        schema = 'jev-l1-stage-b-prep-grant-v03'; phase = 'BUILD_DEV_PANEL'; status = 'AUTHORIZED'
        flight_id = $FlightId; actor_sid = $custodySidStr; library_event = $buildEvent
        expires_utc = [DateTime]::UtcNow.AddDays(7).ToString('o')
        custody_canary_sha256 = $canarySha; exclusion_projection_sha256 = $exclSha
        network_control = 'APPLICATION_OFFLINE_FLAGS_ACCEPTED'
        scratch_control = 'CUMULATIVE_POST_RUN_MEASUREMENT_ACCEPTED'
        cpu_control = 'JOB_USER_TIME_WITH_TOTAL_CPU_SUPERVISION_ACCEPTED'
        admitted_code_sha256s = $admittedCodeMap
    }
    [IO.File]::WriteAllText($buildGrantPath, ($buildGrant | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))

    $policyState = [ordered]@{
        schema = 'jev-l1-stage-b-custody-policy-v03'; flight_id = $FlightId; flight_root = $FlightRoot
        allow_initialize = $true; custody_canary_sha256 = $canarySha
        actor_sids = [ordered]@{
            BuildDevPanel = $custodySidStr; ExtractFeatures = $computeSidStr
            PredictOnly = $computeSidStr; ScoreAndReplay = $custodySidStr
        }
        grants = [ordered]@{
            BuildDevPanel = [ordered]@{ path = $buildGrantPath; sha256 = (Get-FileSha256 $buildGrantPath); library_event = $buildEvent }
        }
    }
    $null = Update-PolicyAndHklmBinding -PolicyPath $PolicyPath -AuthorityDir $AuthorityDir -PolicyOrdered $policyState -CustodySid $custodySid -ComputeSid $computeSid

    $null = Invoke-StageBScheduledTask -TaskName 'JevStageB-V03-BuildDevPanel' -ExpectedPhase 'BuildDevPanel' -ReceiptsDir $ReceiptsDir -JournalPath $JournalPath -TimeoutMinutes 45
    $devPanelSealPath = Join-Path $PublicDevDir 'dev-panel-seal-v01.json'
    $custodyTargetsPath = Join-Path $CustodyDir 'panel\dev-panel-targets-v01.jsonl'
    $custodyTargetsSealPath = Join-Path $CustodyDir 'panel\dev-targets-seal-v01.json'
    foreach ($p in $devPanelSealPath, $custodyTargetsPath, $custodyTargetsSealPath) {
        if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw "Missing BuildDevPanel output: $p" }
    }
    $devPanelSealSha = Get-FileSha256 $devPanelSealPath
    $targetJoinSha = Get-FileSha256 $custodyTargetsPath

    # --- Stage 2: ExtractFeatures ---
    $vramSnapshots += Get-VramSnapshot -Label 'pre_extract_features'
    $extractEvent = Register-V3CustodyGrant -Token $custodyToken -RpcId ([ref]$rpcId) `
        -NodeId 'jev-l1-stage-b-v05-attempt03-grant-extract-features' `
        -Title "JEV-L1 Stage B v05 Attempt-03 ExtractFeatures Grant ($FlightId)" `
        -Summary 'Authorizes frozen LFM2.5 feature extraction (mean_full@16 + repeat <= 1e-5) under JevStageBCompute.' `
        -Tags @('jev-l1', 'stage-b', 'v05', 'attempt-03', 'custody-grant', 'extract-features') `
        -EvidenceSha $devPanelSealSha `
        -Metadata @{ flight_id = $FlightId; dev_panel_seal_sha256 = $devPanelSealSha; actor_sid = $computeSidStr; vram_free_mib = $vramSnapshots[-1].memory_free_mib }
    $v3Events['ExtractFeatures'] = $extractEvent

    $extractGrantPath = Join-Path $AuthorityDir 'ExtractFeatures-grant-v03.json'
    $extractGrant = [ordered]@{
        schema = 'jev-l1-stage-b-prep-grant-v03'; phase = 'EXTRACT_FEATURES'; status = 'AUTHORIZED'
        flight_id = $FlightId; actor_sid = $computeSidStr; library_event = $extractEvent
        expires_utc = [DateTime]::UtcNow.AddDays(7).ToString('o')
        custody_canary_sha256 = $canarySha; dev_panel_seal_sha256 = $devPanelSealSha
        network_control = 'APPLICATION_OFFLINE_FLAGS_ACCEPTED'
        scratch_control = 'CUMULATIVE_POST_RUN_MEASUREMENT_ACCEPTED'
        cpu_control = 'JOB_USER_TIME_WITH_TOTAL_CPU_SUPERVISION_ACCEPTED'
        admitted_code_sha256s = $admittedCodeMap
    }
    [IO.File]::WriteAllText($extractGrantPath, ($extractGrant | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    $policyState.grants['ExtractFeatures'] = [ordered]@{
        path = $extractGrantPath; sha256 = (Get-FileSha256 $extractGrantPath); library_event = $extractEvent
    }
    $null = Update-PolicyAndHklmBinding -PolicyPath $PolicyPath -AuthorityDir $AuthorityDir -PolicyOrdered $policyState -CustodySid $custodySid -ComputeSid $computeSid

    $null = Invoke-StageBScheduledTask -TaskName 'JevStageB-V03-ExtractFeatures' -ExpectedPhase 'ExtractFeatures' -ReceiptsDir $ReceiptsDir -JournalPath $JournalPath -TimeoutMinutes 180
    $featSealPath = Join-Path $PublicDevDir 'dev-feature-cache-seal-v01.json'
    $featRepeatPath = Join-Path $PublicDevDir 'dev-feature-repeat-receipt-v01.json'
    foreach ($p in $featSealPath, $featRepeatPath) {
        if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw "Missing ExtractFeatures output: $p" }
    }
    $featRepeatDoc = Get-Content -Raw -LiteralPath $featRepeatPath | ConvertFrom-Json
    if ([string]$featRepeatDoc.status -cne 'FEATURE_REPEAT_PASS') { throw "Feature repeat failed: $($featRepeatDoc.status)" }
    $featSealSha = Get-FileSha256 $featSealPath
    $featRepeatSha = Get-FileSha256 $featRepeatPath

    # --- Stage 3: PredictOnly (Option A stage_b_instrument_v02.py) ---
    $vramSnapshots += Get-VramSnapshot -Label 'pre_predict_only'
    $predictEvent = Register-V3CustodyGrant -Token $custodyToken -RpcId ([ref]$rpcId) `
        -NodeId 'jev-l1-stage-b-v05-attempt03-grant-predict-only' `
        -Title "JEV-L1 Stage B v05 Attempt-03 PredictOnly Grant ($FlightId)" `
        -Summary 'Authorizes target-free 64-history development prediction matrix using Option A stage_b_instrument_v02.py under JevStageBCompute.' `
        -Tags @('jev-l1', 'stage-b', 'v05', 'attempt-03', 'option-a', 'custody-grant', 'predict-only') `
        -EvidenceSha $featSealSha `
        -Metadata @{ flight_id = $FlightId; dev_panel_seal_sha256 = $devPanelSealSha; feature_cache_seal_sha256 = $featSealSha; feature_repeat_receipt_sha256 = $featRepeatSha; inst_v02_sha256 = (Get-FileSha256 $InstV02); actor_sid = $computeSidStr; vram_free_mib = $vramSnapshots[-1].memory_free_mib }
    $v3Events['PredictOnly'] = $predictEvent

    $predictGrantPath = Join-Path $AuthorityDir 'PredictOnly-grant-v02.json'
    $predictGrant = [ordered]@{
        schema = 'jev-l1-stage-b-predict-grant-v02'; phase = 'PREDICT_ONLY'; status = 'AUTHORIZED'
        flight_id = $FlightId; actor_sid = $computeSidStr; library_event = $predictEvent
        expires_utc = [DateTime]::UtcNow.AddDays(7).ToString('o')
        custody_canary_sha256 = $canarySha
        blind_comparison_receipt_path = (Join-Path $InputsDir 'blind-comparison-receipt-v01.json')
        blind_comparison_receipt_sha256 = '674a3af44aada0234271a32f604fa6c32ab0367820547bba801ec0d0c71afa04'
        checkpoint_binding_sha256 = 'ffde7d51610275c925e0014eeb06f4d720309683cc6360c037df2069e78e4fb4'
        dev_panel_seal_sha256 = $devPanelSealSha; feature_cache_seal_sha256 = $featSealSha; feature_repeat_receipt_sha256 = $featRepeatSha
        network_control = 'APPLICATION_OFFLINE_FLAGS_ACCEPTED'
        scratch_control = 'CUMULATIVE_POST_RUN_MEASUREMENT_ACCEPTED'
        cpu_control = 'JOB_USER_TIME_WITH_TOTAL_CPU_SUPERVISION_ACCEPTED'
        admitted_code_sha256s = $admittedCodeMap
    }
    [IO.File]::WriteAllText($predictGrantPath, ($predictGrant | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    $policyState.grants['PredictOnly'] = [ordered]@{
        path = $predictGrantPath; sha256 = (Get-FileSha256 $predictGrantPath); library_event = $predictEvent
    }
    $null = Update-PolicyAndHklmBinding -PolicyPath $PolicyPath -AuthorityDir $AuthorityDir -PolicyOrdered $policyState -CustodySid $custodySid -ComputeSid $computeSid

    $null = Invoke-StageBScheduledTask -TaskName 'JevStageB-V03-PredictOnly' -ExpectedPhase 'PredictOnly' -ReceiptsDir $ReceiptsDir -JournalPath $JournalPath -TimeoutMinutes 240

    # --- Stage 4 Boundary: Read-Only Lock runs\PredictOnly + Pre-Scoring ND-BANK06-AUDIT-01 ---
    $predictRunDir = Join-Path $RunsDir 'PredictOnly'
    Set-ReadOnlyTreeFast $predictRunDir @($custodySid, $computeSid, $shugaSid)

    $preScoreHashMap = [ordered]@{}
    Get-ChildItem -LiteralPath $predictRunDir -Recurse -File | Sort-Object FullName | ForEach-Object {
        $rel = $_.FullName.Substring($predictRunDir.Length).TrimStart('\')
        $preScoreHashMap[$rel] = Get-FileSha256 $_.FullName
    }
    $preScoreHashesPath = Join-Path $ReceiptsDir 'predict-only-pre-score-hashes-v01.json'
    [IO.File]::WriteAllText($preScoreHashesPath, ([ordered]@{
        schema = 'jev-l1-stage-b-predict-only-lock-v01'; locked_utc = [DateTime]::UtcNow.ToString('o')
        locked_root = $predictRunDir; file_count = $preScoreHashMap.Count; file_sha256s = $preScoreHashMap
    } | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))

    $prescoreScript = Join-Path $AdmDir 'stage_b_prescore_audit_v01.py'
    $prescoreReceiptPath = Join-Path $ReceiptsDir 'phase4-prescore-audit-v01.json'
    Write-Output "[$([DateTime]::UtcNow.ToString('HH:mm:ssZ'))] Running pre-scoring ND-BANK06-AUDIT-01 predicate & failure-injection audit..."
    & $PythonExe -I -B $prescoreScript --flight-root $FlightRoot --output $prescoreReceiptPath
    if ($LASTEXITCODE -ne 0) { throw "PRE_SCORE_ND_BANK06_AUDIT_FAILED (exit $LASTEXITCODE) — withholding scoring grant!" }
    $prescoreDoc = Get-Content -Raw -LiteralPath $prescoreReceiptPath | ConvertFrom-Json
    if ([string]$prescoreDoc.status -cne 'PRE_SCORE_ND_BANK06_AUDIT_PASS') { throw "Unexpected pre-score audit status: $($prescoreDoc.status)" }
    $prescoreSha = Get-FileSha256 $prescoreReceiptPath
    $predSealRootSha = [string]$prescoreDoc.prediction_seal_root_sha256
    $joinTableSha = [string]$prescoreDoc.join_table_sha256

    # --- Stage 5: Post-Seal V3 ScoreAndReplay Grant (inside custody\) & Execution (JevStageBCustody) ---
    $scoreEvent = Register-V3CustodyGrant -Token $custodyToken -RpcId ([ref]$rpcId) `
        -NodeId 'jev-l1-stage-b-v05-attempt03-grant-score-and-replay' `
        -Title "JEV-L1 Stage B v05 Attempt-03 Post-Seal ScoreAndReplay Grant ($FlightId)" `
        -Summary 'Post-seal scoring grant issued after runs/PredictOnly read-only lock and pre-scoring ND-BANK06-AUDIT-01 PASS; restricted to JevStageBCustody.' `
        -Tags @('jev-l1', 'stage-b', 'v05', 'attempt-03', 'option-a', 'custody-grant', 'score-and-replay') `
        -EvidenceSha $prescoreSha `
        -Metadata @{ flight_id = $FlightId; actor_sid = $custodySidStr; prediction_seal_root_sha256 = $predSealRootSha; join_table_sha256 = $joinTableSha; target_join_sha256 = $targetJoinSha; prescore_audit_sha256 = $prescoreSha }
    $v3Events['ScoreAndReplay'] = $scoreEvent

    $scoreGrantPath = Join-Path $CustodyDir 'ScoreAndReplay-grant-v02.json'
    $scoreGrant = [ordered]@{
        schema = 'jev-l1-stage-b-score-grant-v02'; phase = 'SCORE_AND_REPLAY'; status = 'AUTHORIZED'
        flight_id = $FlightId; actor_sid = $custodySidStr; library_event = $scoreEvent
        expires_utc = [DateTime]::UtcNow.AddDays(7).ToString('o')
        custody_canary_sha256 = $canarySha
        prediction_seal_root_sha256 = $predSealRootSha; join_table_sha256 = $joinTableSha; target_join_sha256 = $targetJoinSha
        network_control = 'APPLICATION_OFFLINE_FLAGS_ACCEPTED'
        scratch_control = 'CUMULATIVE_POST_RUN_MEASUREMENT_ACCEPTED'
        cpu_control = 'JOB_USER_TIME_WITH_TOTAL_CPU_SUPERVISION_ACCEPTED'
        admitted_code_sha256s = $admittedCodeMap
    }
    [IO.File]::WriteAllText($scoreGrantPath, ($scoreGrant | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    $sgAcl = [Security.AccessControl.FileSecurity]::new()
    $sgAcl.SetOwner($admins)
    $sgAcl.SetAccessRuleProtection($true, $false)
    foreach ($p in @($system, $admins)) { $sgAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($p, 'FullControl', 'None', 'None', 'Allow')) }
    $sgAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($custodySid, 'Read', 'None', 'None', 'Allow'))
    $sgAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($computeSid, 'FullControl', 'None', 'None', 'Deny'))
    Set-Acl -LiteralPath $scoreGrantPath -AclObject $sgAcl

    $policyState.grants['ScoreAndReplay'] = [ordered]@{
        path = $scoreGrantPath; sha256 = (Get-FileSha256 $scoreGrantPath); library_event = $scoreEvent
    }
    $finalPolicySha = Update-PolicyAndHklmBinding -PolicyPath $PolicyPath -AuthorityDir $AuthorityDir -PolicyOrdered $policyState -CustodySid $custodySid -ComputeSid $computeSid

    $null = Invoke-StageBScheduledTask -TaskName 'JevStageB-V03-ScoreAndReplay' -ExpectedPhase 'ScoreAndReplay' -ReceiptsDir $ReceiptsDir -JournalPath $JournalPath -TimeoutMinutes 60

    # --- Stage 6: Post-Flight Multi-Artifact Traceability Audit, Archive & V3 Closeout ---
    New-Item -ItemType Directory -Path $CloseoutDir -Force | Out-Null
    $provenancePath = Join-Path $CloseoutDir 'phase4-provenance-v01.json'
    $provenanceDoc = [ordered]@{
        schema = 'jev-l1-stage-b-phase4-provenance-v01'
        observed_utc = [DateTime]::UtcNow.ToString('o')
        versioned_option_a_delta = [ordered]@{
            reason = 'attempt-02 PredictOnly stopped on 1.1920928955078125e-05 FP32 raw midpoint residual vs 1e-5 absolute tolerance; user authorized Option A (exact FP64 midpoint <= 1e-12 + FP32 allclose atol=1e-5, rtol=1e-5; frozen scorer 4e-5 untouched).'
            frozen_files_untouched = $frozenPinned
            stage_b_instrument_v02_sha256 = (Get-FileSha256 $InstV02)
            run_stage_b_native_v05_predict_sha256 = (Get-FileSha256 $PredV05)
            stage_b_worker_v05_sha256 = (Get-FileSha256 $WorkerV05)
            run_stage_b_native_v05_sha256 = (Get-FileSha256 $DriverV05)
            stage_b_job_v04_sha256 = (Get-FileSha256 $JobV04)
            preserved_attempt1_root = $Attempt1Root
            preserved_attempt2_root = $Attempt2Root
            preserved_attempt2_journal_sha256 = $att2JournalSha
        }
        patched_phase3_script = [ordered]@{
            path = $phase3PatchScript; sha256 = $phase3PatchSha; outside_pinned_flight_digests = $true
        }
        compute_network_denial = [ordered]@{
            status = 'OS_FIREWALL_OUTBOUND_BLOCK_APPLIED_PLUS_APPLICATION_OFFLINE_FLAGS'
            firewall_rule_name = $FirewallRuleName; direction = [string]$fwRule.Direction
            action = [string]$fwRule.Action; enabled = [string]$fwRule.Enabled; local_user_sddl = $computeSddl
        }
        vram_interstage_checks = $vramSnapshots
        v3_phase_library_events = $v3Events
        final_policy_sha256 = $finalPolicySha
        scratch_isolation_note = 'Each phase uses a dedicated per-stage scratch subdirectory preserved on disk; pre-score synthetic audit scratch uses bounded handle-release retry on teardown only.'
    }
    [IO.File]::WriteAllText($provenancePath, ($provenanceDoc | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))

    $postAuditScript = Join-Path $AdmDir 'stage_b_postflight_audit_v01.py'
    $postAuditOut = Join-Path $CloseoutDir 'phase4-postflight-audit-v01.json'
    & $PythonExe -I -B $postAuditScript `
        --flight-root $FlightRoot `
        --pre-score-hashes $preScoreHashesPath `
        --prescore-audit $prescoreReceiptPath `
        --provenance-json $provenancePath `
        --output $postAuditOut
    if ($LASTEXITCODE -ne 0) { throw "POST_FLIGHT_AUDIT_FAILED (exit $LASTEXITCODE)" }
    $postAuditSha = Get-FileSha256 $postAuditOut

    $archiveCopies = @(
        $JournalPath,
        $prescoreReceiptPath,
        $preScoreHashesPath,
        (Join-Path $predictRunDir 'predict-phase-receipt-v02.json'),
        (Join-Path $predictRunDir 'predictions-v01\prediction-seal-v01.json'),
        (Join-Path $predictRunDir 'predictions-v01\dev-fit-objects-v01.json'),
        (Join-Path $CustodyDir 'ScoreAndReplay\analysis-v01\dev-analysis-v01.json'),
        (Join-Path $CustodyDir 'ScoreAndReplay\analysis-v01\independent-replay-receipt-v01.json'),
        (Join-Path $CustodyDir 'ScoreAndReplay\analysis-v01\score-phase-receipt-v03.json')
    )
    foreach ($src in $archiveCopies) {
        Copy-Item -LiteralPath $src -Destination (Join-Path $CloseoutDir (Split-Path -Leaf $src)) -Force
    }
    Set-ReadOnlyTreeFast $CloseoutDir @($custodySid, $computeSid, $shugaSid)

    $closeoutNodeRes = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'
        arguments = @{
            namespace = 'custody'
            id = 'jev-l1-stage-b-v05-attempt03-flight-closeout'
            kind = 'receipt'
            title = "JEV-L1 Stage B v05 Option A 64-History Development Flight Closeout ($FlightId)"
            summary = 'Completed 4-phase JEV-L1 Stage B 64-history development flight under sole Kammi V3 custody with Option A FP64/FP32 midpoint verification, pre-scoring ND-BANK06-AUDIT-01 gate, post-flight traceability audit, and held_out_opened_or_bound=false.'
            tags = @('jev-l1', 'stage-b', 'v05', 'attempt-03', 'option-a', 'closeout', 'lane2b-gate')
            evidence_sha256 = $postAuditSha
            source_uri = $postAuditOut
            metadata = @{
                flight_id = $FlightId; postflight_audit_sha256 = $postAuditSha; prescore_audit_sha256 = $prescoreSha
                prediction_seal_root_sha256 = $predSealRootSha; target_join_sha256 = $targetJoinSha
                held_out_opened_or_bound = $false; v3_phase_library_events = $v3Events
            }
        }
    }
    $closeoutKey = [string]$closeoutNodeRes.structuredContent.key
    $closeoutV3Sha = [string]$closeoutNodeRes.structuredContent.content_sha256

    foreach ($grantKey in @(
        'custody:jev-l1-stage-b-v03-attempt01-stop-receipt',
        'custody:jev-l1-stage-b-v04-attempt02-stop-receipt',
        'custody:jev-l1-stage-b-v05-attempt03-grant-build-dev-panel',
        'custody:jev-l1-stage-b-v05-attempt03-grant-extract-features',
        'custody:jev-l1-stage-b-v05-attempt03-grant-predict-only',
        'custody:jev-l1-stage-b-v05-attempt03-grant-score-and-replay'
    )) {
        $null = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{
            name = 'graph_link'
            arguments = @{
                source_key = $closeoutKey; target_key = $grantKey; kind = 'derived_from'; weight = 1.0
                rationale = "JEV-L1 Stage B v05 Option A closeout derived from $grantKey."
            }
        }
    }
    $null = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_checkpoint'; arguments = @{} }
    $consFinal = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_verify_consistency'; arguments = @{} }
    if (-not [bool]$consFinal.structuredContent.consistent) { throw 'Kammi V3 final graph consistency check returned false.' }

    $v3ReceiptPath = Join-Path $PreservationDir 'phase4-v3-registration-receipt-v03.json'
    [IO.File]::WriteAllText($v3ReceiptPath, ([ordered]@{
        schema = 'jev-l1-stage-b-phase4-v3-closeout-receipt-v03'
        status = 'PHASE_4_FLIGHT_COMPLETE_AND_REGISTERED_V3'
        observed_utc = [DateTime]::UtcNow.ToString('o')
        flight_id = $FlightId; closeout_node_key = $closeoutKey; closeout_v3_content_sha256 = $closeoutV3Sha
        postflight_audit_path = $postAuditOut; postflight_audit_sha256 = $postAuditSha
        v3_phase_library_events = $v3Events; v3_graph_consistent = [bool]$consFinal.structuredContent.consistent
    } | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))

    Write-Output "PHASE_4_ATTEMPT03_COMPLETE_OK v3_node=$closeoutKey v3_sha=$closeoutV3Sha audit=$postAuditOut"
} finally {
    $custodyToken = $null
}
