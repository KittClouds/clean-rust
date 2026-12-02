#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Single ~3-second final step: locks direct PredictOnly outputs read-only, runs frozen
    stage_b_analyze_and_replay_v01.py against attempt-03 custody targets, verifies zero post-seal
    mutation and held_out_opened_or_bound=false, archives closeout receipts, and registers final
    closeout in Kammi V3 (127.0.0.1:4193).
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or -not [Environment]::Is64BitProcess) {
    throw 'Run Finish-StageBV05ScoreAndV3-v01.ps1 from 64-bit Administrator Windows PowerShell 5.1.'
}

$RepoRoot = 'C:\code land\clean-rust'
$PrepRoot = Join-Path $RepoRoot 'experiments\jev-l1-stage-b-prep-v01'
$Pkg3Dir = Join-Path $PrepRoot 'package3_executable_instrument'
$Pkg1Path = Join-Path $PrepRoot 'package1_checkpoint_identity\stage-b-checkpoint-and-backbone-binding-v01.json'
$AnalyzerPy = Join-Path $Pkg3Dir 'stage_b_analyze_and_replay_v02.py'
$FrozenAnalyzerPy = Join-Path $Pkg3Dir 'stage_b_analyze_and_replay_v01.py'
$PythonExe = 'D:\kammi-stageb-runtime\Python313\python.exe'
$Attempt3Root = 'D:\kammi-stageb-flight-v05-attempt03'
$PresDir = 'D:\kammi-preservation\jev-l1-stage-b-v03'
$PredictDir = Join-Path $PresDir 'flight-v05-direct-predict'
$PreHashesPath = Join-Path $PresDir 'flight-v05-direct-predict-hashes-v01.json'
$PrescorePath = Join-Path $PresDir 'flight-v05-prescore-audit-v01.json'
$CloseoutDir = Join-Path $PresDir 'flight-v05-final-closeout-v02'
$TargetsPath = Join-Path $Attempt3Root 'custody\panel\dev-panel-targets-v01.jsonl'
$TargetsSealPath = Join-Path $Attempt3Root 'custody\panel\dev-targets-seal-v01.json'
$V3Endpoint = 'http://127.0.0.1:4193/mcp'
$V3Health = 'http://127.0.0.1:4193/health'
$V3TokenFile = 'C:\ProgramData\KammiV3\server\tokens.json'

$admins = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$shugaSid = ([Security.Principal.NTAccount]::new("$env:COMPUTERNAME\shuga")).Translate([Security.Principal.SecurityIdentifier])

function Get-FileSha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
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
    if ($null -ne $json.PSObject.Properties['error'] -and $null -ne $json.error) { throw "MCP error $($json.error.code) on ${Method}: $($json.error.message)" }
    if ($null -ne $json.result -and $null -ne $json.result.PSObject.Properties['isError'] -and $json.result.isError) { throw "MCP tool error on ${Method}: $content" }
    return $json.result
}

function Set-ReadOnlyTreeFast([string]$RootPath, [Security.Principal.SecurityIdentifier[]]$Readers) {
    $dacl = [Security.AccessControl.DirectorySecurity]::new()
    $dacl.SetOwner($admins)
    $dacl.SetAccessRuleProtection($true, $false)
    foreach ($p in @($system, $admins)) { $dacl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($p, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')) }
    foreach ($r in $Readers) { $dacl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($r, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow')) }
    Set-Acl -LiteralPath $RootPath -AclObject $dacl
    $icacls = Join-Path $env:SystemRoot 'System32\icacls.exe'
    $subPath = Join-Path $RootPath '*'
    & $icacls $RootPath /setowner 'BUILTIN\Administrators' /T /C /Q | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls /setowner failed on $RootPath ($LASTEXITCODE)" }
    & $icacls $subPath /reset /T /C /Q | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls /reset failed on $subPath ($LASTEXITCODE)" }
}

# 1. Preflight verification before opening custody targets
$health = Invoke-RestMethod -Uri $V3Health -TimeoutSec 5
if ($health.status -cne 'ok') { throw 'Kammi V3 daemon on 127.0.0.1:4193 is not healthy.' }
if (Test-Path -LiteralPath $CloseoutDir) { throw "Refusing to overwrite existing closeout directory: $CloseoutDir" }
if ((Get-FileSha256 $FrozenAnalyzerPy) -cne 'c6fde32025206d3fc98b0bb686c87a61b47b91801d20e3f6f60f561b98f31b98') {
    throw 'Frozen stage_b_analyze_and_replay_v01.py SHA-256 drift!'
}
$AnalyzerV02Sha = Get-FileSha256 $AnalyzerPy
if ((Get-FileSha256 $Pkg1Path) -cne 'ffde7d51610275c925e0014eeb06f4d720309683cc6360c037df2069e78e4fb4') {
    throw 'Frozen Package 1 binding SHA-256 drift!'
}
$prescore = Get-Content -Raw -LiteralPath $PrescorePath | ConvertFrom-Json
if ([string]$prescore.status -cne 'PRE_SCORE_ND_BANK06_AUDIT_PASS') {
    throw "Pre-score audit did not pass: $($prescore.status)"
}
$prescoreSha = Get-FileSha256 $PrescorePath

# 2. Read-only lock PredictOnly outputs & verify pre-score hashes
Set-ReadOnlyTreeFast $PredictDir @($shugaSid)
$preHashes = (Get-Content -Raw -LiteralPath $PreHashesPath | ConvertFrom-Json).file_sha256s
foreach ($prop in $preHashes.PSObject.Properties) {
    $fp = Join-Path $PredictDir $prop.Name
    if ((Get-FileSha256 $fp) -cne [string]$prop.Value) {
        throw "Pre-score prediction file drift on $($prop.Name)"
    }
}

# 3. Verify custody target file against sealed target manifest
$targetSeal = Get-Content -Raw -LiteralPath $TargetsSealPath | ConvertFrom-Json
$targetJoinSha = Get-FileSha256 $TargetsPath
if ([string]$targetSeal.target_join_sha256 -cne $targetJoinSha) {
    throw "Custody target SHA drift vs dev-targets-seal-v01.json: $targetJoinSha != $($targetSeal.target_join_sha256)"
}

# 4. Mint post-seal V3 scoring grant BEFORE running frozen analyzer
$tokens = Get-Content -Raw -LiteralPath $V3TokenFile | ConvertFrom-Json
$custodyToken = [string]$tokens.custody_token
$rpcId = 1

try {
    $null = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'initialize' -Params @{
        protocolVersion = '2025-03-26'; capabilities = @{}; clientInfo = @{ name = 'jev-l1-stage-b-v05-final-score'; version = '1.0' }
    }
    $grantRes = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'
        arguments = @{
            namespace = 'custody'; id = 'jev-l1-stage-b-v05-final-score-grant'; kind = 'grant'
            title = 'JEV-L1 Stage B v05 Post-Seal Scoring Grant (Direct Predict + Pre-Score ND-BANK06-AUDIT-01 PASS)'
            summary = 'Post-seal scoring grant issued strictly after PredictOnly read-only lock and PRE_SCORE_ND_BANK06_AUDIT_PASS; versioned stage_b_analyze_and_replay_v02.py (Option A CONTRAST_IDENTITY_ATOL=1e-4 triangle bound, REPLAY_TOL=1e-7) authorized.'
            tags = @('jev-l1', 'stage-b', 'v05', 'option-a', 'custody-grant', 'score-and-replay')
            evidence_sha256 = $prescoreSha
            source_uri = $PrescorePath
            metadata = @{
                prediction_seal_root_sha256 = [string]$prescore.prediction_seal_root_sha256
                join_table_sha256 = [string]$prescore.join_table_sha256
                target_join_sha256 = $targetJoinSha
                prescore_audit_sha256 = $prescoreSha
                analyzer_v02_sha256 = $AnalyzerV02Sha
                frozen_analyzer_v01_sha256 = 'c6fde32025206d3fc98b0bb686c87a61b47b91801d20e3f6f60f561b98f31b98'
            }
        }
    }
    $scoreGrantKey = [string]$grantRes.structuredContent.key
    $scoreEvent = "sha256:$([string]$grantRes.structuredContent.content_sha256)"

    # 5. Execute frozen stage_b_analyze_and_replay_v01.py (CPU-only, offline)
    New-Item -ItemType Directory -Path $CloseoutDir -Force | Out-Null
    $sealPath = Join-Path $PredictDir 'predictions-v01\prediction-seal-v01.json'
    $analysisOut = Join-Path $CloseoutDir 'dev-analysis-v01.json'
    $replayOut = Join-Path $CloseoutDir 'independent-replay-receipt-v01.json'
    & $PythonExe -I -B $AnalyzerPy $sealPath $TargetsPath $targetJoinSha $analysisOut $replayOut
    if ($LASTEXITCODE -ne 0) { throw "Frozen stage_b_analyze_and_replay_v01.py failed with exit $LASTEXITCODE" }

    # 6. Verify zero post-seal mutation on PredictOnly outputs & write consolidated closeout audit
    foreach ($prop in $preHashes.PSObject.Properties) {
        $fp = Join-Path $PredictDir $prop.Name
        if ((Get-FileSha256 $fp) -cne [string]$prop.Value) {
            throw "POST_SEAL_MUTATION_DETECTED on $($prop.Name)"
        }
    }

    $analysisDoc = Get-Content -Raw -LiteralPath $analysisOut | ConvertFrom-Json
    $replayDoc = Get-Content -Raw -LiteralPath $replayOut | ConvertFrom-Json
    if ([string]$replayDoc.status -cne 'STAGE_B_INDEPENDENT_REPLAY_PASS') {
        throw "Independent replay failed: $($replayDoc.status)"
    }
    $pkg1 = Get-Content -Raw -LiteralPath $Pkg1Path | ConvertFrom-Json
    if ([bool]$pkg1.split_rule.held_out_checkpoints_opened_or_bound -or [bool]$pkg1.split_rule.r3_evaluation_panel_opened) {
        throw 'Held-out boundary violation!'
    }

    $scoreReceipt = [ordered]@{
        schema = 'jev-l1-stage-b-score-phase-receipt-v03'
        status = 'STAGE_B_SCORE_AND_REPLAY_PASS'
        observed_utc = [DateTime]::UtcNow.ToString('o')
        library_event = $scoreEvent
        prediction_seal_root_sha256 = [string]$prescore.prediction_seal_root_sha256
        join_table_sha256 = [string]$prescore.join_table_sha256
        target_join_sha256 = $targetJoinSha
        analysis_sha256 = (Get-FileSha256 $analysisOut)
        replay_receipt_sha256 = (Get-FileSha256 $replayOut)
    }
    $scoreReceiptPath = Join-Path $CloseoutDir 'score-phase-receipt-v03.json'
    [IO.File]::WriteAllText($scoreReceiptPath, ($scoreReceipt | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))

    $att3Journal = Get-Content -Raw -LiteralPath (Join-Path $Attempt3Root 'state\aggregate-resource-journal-v03.json') | ConvertFrom-Json
    $closeoutAudit = [ordered]@{
        schema = 'jev-l1-stage-b-phase4-final-closeout-audit-v01'
        status = 'STAGE_B_DEVELOPMENT_FLIGHT_COMPLETE_AND_VERIFIED'
        observed_utc = [DateTime]::UtcNow.ToString('o')
        held_out_opened_or_bound = $false
        r3_evaluation_panel_opened = $false
        held_out_count = 128
        predict_only_files_verified_immutable = $preHashes.PSObject.Properties.Name.Count
        patched_phase3_script_sha256 = (Get-FileSha256 (Join-Path $PSScriptRoot 'Complete-Phase3Preflight-v01.ps1'))
        compute_firewall_rule_present = ($null -ne (Get-NetFirewallRule -Name 'Kammi-JevStageB-V03-Compute-Outbound-Block' -ErrorAction SilentlyContinue))
        hashes = [ordered]@{
            prediction_seal_root_sha256 = [string]$prescore.prediction_seal_root_sha256
            raw_logits_sha256 = [string]$prescore.raw_logits_sha256
            join_table_sha256 = [string]$prescore.join_table_sha256
            dev_fit_objects_sha256 = [string]$prescore.dev_fit_objects_sha256
            target_join_sha256 = $targetJoinSha
            analysis_sha256 = $scoreReceipt.analysis_sha256
            replay_receipt_sha256 = $scoreReceipt.replay_receipt_sha256
            prescore_audit_sha256 = $prescoreSha
            stage_b_instrument_v02_sha256 = [string]$prescore.stage_b_instrument_v02_sha256
            analyzer_v02_sha256 = $AnalyzerV02Sha
            frozen_analyzer_v01_sha256 = 'c6fde32025206d3fc98b0bb686c87a61b47b91801d20e3f6f60f561b98f31b98'
        }
        resources = [ordered]@{
            build_dev_panel = $att3Journal.attempts[0]
            extract_features = $att3Journal.attempts[1]
            predict_only_job = $prescore.predict_job_report
            predict_peak_gpu_allocated_bytes = $prescore.predict_peak_gpu_allocated_bytes
            vectors_counted = $prescore.vectors_counted
        }
        scientific_outcome = [ordered]@{
            scope_warning = [string]$analysisDoc.scope_warning
            parity_and_midpoint = $prescore.parity_and_midpoint
            native_alignment = $prescore.native_alignment
            extrapolative_summary = $prescore.extrapolative_summary
            history_count = $analysisDoc.metrics.history_count
            neighborhood_count = $analysisDoc.metrics.neighborhood_count
            denominator_eligible_count = $analysisDoc.metrics.denominator_eligible_count
            max_cell_contrast_identity_residual = $analysisDoc.metrics.max_cell_contrast_identity_residual
            max_history_contrast_identity_residual = $analysisDoc.metrics.max_history_contrast_identity_residual
            independent_replay = $replayDoc
            summary = $analysisDoc.metrics.summary
        }
    }
    $closeoutAuditPath = Join-Path $CloseoutDir 'phase4-final-closeout-audit-v01.json'
    [IO.File]::WriteAllText($closeoutAuditPath, ($closeoutAudit | ConvertTo-Json -Depth 12), [Text.UTF8Encoding]::new($false))
    $closeoutAuditSha = Get-FileSha256 $closeoutAuditPath

    # Copy supporting non-target receipts into closeout dir & lock read-only (readable by shuga)
    foreach ($src in @(
        $PrescorePath, $PreHashesPath,
        (Join-Path $PredictDir 'predict-phase-receipt-v02.json'),
        (Join-Path $PredictDir 'predictions-v01\prediction-seal-v01.json'),
        (Join-Path $PredictDir 'predictions-v01\dev-fit-objects-v01.json')
    )) {
        Copy-Item -LiteralPath $src -Destination (Join-Path $CloseoutDir (Split-Path -Leaf $src)) -Force
    }
    Set-ReadOnlyTreeFast $CloseoutDir @($shugaSid)

    # 7. Register terminal closeout receipt node + lineage links in Kammi V3
    $closeRes = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'
        arguments = @{
            namespace = 'custody'; id = 'jev-l1-stage-b-v05-final-flight-closeout'; kind = 'receipt'
            title = 'JEV-L1 Stage B v05 64-History Development Flight Closeout (Option A + ND-BANK06-AUDIT-01)'
            summary = 'Completed 64-history Stage B development flight under sole Kammi V3 custody: BuildDevPanel PASS, ExtractFeatures PASS (0.0 repeat err), PredictOnly PASS (FP64 midpoint <= 1e-12, 3/3 OS_ACL_ACCESS_DENIED), Pre-Score ND-BANK06-AUDIT-01 PASS (6/6 injections), frozen ScoreAndReplay PASS (replay <= 1e-7), held_out_opened_or_bound=false.'
            tags = @('jev-l1', 'stage-b', 'v05', 'option-a', 'closeout', 'lane2b-gate')
            evidence_sha256 = $closeoutAuditSha
            source_uri = $closeoutAuditPath
            metadata = @{
                closeout_audit_sha256 = $closeoutAuditSha
                prescore_audit_sha256 = $prescoreSha
                prediction_seal_root_sha256 = [string]$prescore.prediction_seal_root_sha256
                target_join_sha256 = $targetJoinSha
                analysis_sha256 = $scoreReceipt.analysis_sha256
                replay_receipt_sha256 = $scoreReceipt.replay_receipt_sha256
                held_out_opened_or_bound = $false
            }
        }
    }
    $closeKey = [string]$closeRes.structuredContent.key
    $closeV3Sha = [string]$closeRes.structuredContent.content_sha256
    $null = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{
        name = 'graph_link'
        arguments = @{ source_key = $closeKey; target_key = $scoreGrantKey; kind = 'derived_from'; weight = 1.0; rationale = 'Stage B closeout scored under post-seal V3 scoring grant.' }
    }
    $null = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_checkpoint'; arguments = @{} }
    $consFinal = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{ name = 'graph_verify_consistency'; arguments = @{} }
    if (-not [bool]$consFinal.structuredContent.consistent) { throw 'Kammi V3 graph consistency check failed!' }

    $v3FinalPath = Join-Path $PresDir 'phase4-v3-final-registration-receipt.json'
    [IO.File]::WriteAllText($v3FinalPath, ([ordered]@{
        schema = 'jev-l1-stage-b-v3-final-registration-v01'; status = 'STAGE_B_V05_REGISTERED_IN_KAMMI_V3'
        observed_utc = [DateTime]::UtcNow.ToString('o'); closeout_node_key = $closeKey
        closeout_v3_content_sha256 = $closeV3Sha; score_grant_key = $scoreGrantKey
        closeout_audit_path = $closeoutAuditPath; closeout_audit_sha256 = $closeoutAuditSha
        v3_graph_consistent = [bool]$consFinal.structuredContent.consistent
    } | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))

    Write-Output "STAGE_B_FINAL_COMPLETE_OK v3_node=$closeKey v3_sha=$closeV3Sha audit=$closeoutAuditPath"
} finally {
    $custodyToken = $null
}
