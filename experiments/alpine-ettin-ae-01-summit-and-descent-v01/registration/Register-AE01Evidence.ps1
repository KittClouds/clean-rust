param(
    [switch]$WhatIfRun
)

$ErrorActionPreference = 'Stop'
$expRoot = 'C:\code land\clean-rust\experiments\alpine-ettin-ae-01-summit-and-descent-v01'
$tokenPath = Join-Path $env:LOCALAPPDATA 'KammiV3\worker.token'
if (-not (Test-Path $tokenPath)) {
    throw "Missing KammiV3 worker token at $tokenPath"
}
$token = (Get-Content -Raw $tokenPath).Trim()
$headers = @{
    Authorization = "Bearer $token"
    Host          = '127.0.0.1:4193'
    'Content-Type' = 'application/json'
}

$rpcId = 1
function Invoke-V3Tool {
    param([string]$Name, [hashtable]$Arguments)
    $script:rpcId += 1
    $body = @{
        jsonrpc = '2.0'
        id      = $script:rpcId
        method  = 'tools/call'
        params  = @{
            name      = $Name
            arguments = $Arguments
        }
    } | ConvertTo-Json -Depth 12 -Compress
    if ($WhatIfRun) {
        Write-Host "DRYRUN $Name"
        return $null
    }
    $utf8Bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
    $resp = Invoke-RestMethod -Uri 'http://127.0.0.1:4193/mcp' -Method Post -Headers $headers -Body $utf8Bytes
    if ($resp.error) {
        throw "RPC error in $Name : $($resp.error | ConvertTo-Json -Compress)"
    }
    if ($resp.result.isError) {
        throw "Tool error in $Name : $($resp.result.content[0].text)"
    }
    $txt = $resp.result.content[0].text
    return ($txt | ConvertFrom-Json)
}

$relManifest = Get-Content (Join-Path $expRoot 'manifests\RESEARCH-INSTRUMENT-RELEASE-MANIFEST.json') -Raw | ConvertFrom-Json
$confSummary = Get-Content (Join-Path $expRoot 'manifests\CONFIRMATION-EVALUATION-RAW.json') -Raw | ConvertFrom-Json
$s0Conf = Get-Content (Join-Path $expRoot 'reports\eval-s0-ae-confirm.json') -Raw | ConvertFrom-Json
$ncRec = Get-Content (Join-Path $expRoot 'receipts\NEGATIVE-CONTROL-RECEIPT.json') -Raw | ConvertFrom-Json

$runResp = Invoke-V3Tool -Name 'research_register_run' -Arguments @{
    campaign        = 'alpine-ettin-ae-01-v01'
    run_slug        = 'ae-01-summit-descent-a001'
    title           = 'Project Alpine Ettin AE-01 - Summit & Descent Terminal Run'
    summary         = 'AE-01 completed under Qualification HOLD: ExactS0=100.0% (1200/1200 AE-CONFIRM, p50=119.4us), 49 neural checkpoints across S1..S4+S3-SEAM (best neural CONFIRM: S4_PLASTIC_CTM+typed_role_slots=0.3479, +3.33pp CI95=[+0.0125,+0.0542], p=0.0000), 58/58 controls & 7/7 defect injections verified, 6 Lacey counterexamples isolated.'
    status          = 'succeeded'
    review          = @{
        kind      = 'ai_only'
        reviewers = @('antigravity_operator', 'ae01_independent_verifier')
    }
    tags            = @('alpine-ettin', 'ae-01', 'alpine-ettin-ae-01-summit-and-descent-v01', 'hold', 's0-exact', 'plastic-ctm', 'cmm', 'fpi', 'seam')
    provenance      = @{
        full_campaign      = 'alpine-ettin-ae-01-summit-and-descent-v01'
        authorization      = 'OWNER_GO__ALPINE_ETTIN__ACQUIRED_COMPOSITIONAL_LANGUAGE__MEMORY_AND_ADAPTIVE_CONTINUITY'
        qualification      = 'HOLD'
        confirm_groups     = 1200
        exact_s0_confirm   = $s0Conf.exact_world_set_match_rate
        controls_passed    = "$($ncRec.passed)/$($ncRec.total_controls)"
        parent_a0_run_key  = 'research:ae01-a0-world-s0-20261207T0830Z'
    }
}
$runKey = $runResp.run_key
if (-not $runKey) { $runKey = $runResp.run.key }
Write-Output "REGISTERED RUN: $runKey"

$deliverables = @(
    @{ label = 'scientist_handoff'; path = 'reports\SCIENTIST-HANDOFF.md'; cls = 'summary'; mime = 'text/markdown' },
    @{ label = 'integrated_summit_descent_atlas'; path = 'reports\INTEGRATED-L2-SUMMIT-AND-DESCENT-ATLAS.md'; cls = 'summary'; mime = 'text/markdown' },
    @{ label = 'experience_integrity_continuity_atlas'; path = 'reports\EXPERIENCE-INTEGRITY-AND-CONTINUITY-ATLAS.md'; cls = 'summary'; mime = 'text/markdown' },
    @{ label = 'causal_anatomy_economics_frontier'; path = 'reports\CAUSAL-ANATOMY-AND-ECONOMICS-FRONTIER.md'; cls = 'summary'; mime = 'text/markdown' },
    @{ label = 'negative_data_ledger'; path = 'reports\NEGATIVE-DATA-LEDGER.md'; cls = 'summary'; mime = 'text/markdown' },
    @{ label = 'seam_avalanche_ae02_handoffs'; path = 'reports\SEAM-AVALANCHE-FIREFLY-AE02-HANDOFFS.md'; cls = 'summary'; mime = 'text/markdown' },
    @{ label = 'hypothesis_disposition'; path = 'manifests\HYPOTHESIS-DISPOSITION.json'; cls = 'artifact'; mime = 'application/json' },
    @{ label = 'lacey_counterexample_manifest'; path = 'manifests\LACEY-COUNTEREXAMPLE-PACKET-MANIFEST.json'; cls = 'artifact'; mime = 'application/json' },
    @{ label = 'independent_verification_receipt'; path = 'receipts\INDEPENDENT-VERIFICATION-RECEIPT.json'; cls = 'receipt'; mime = 'application/json' },
    @{ label = 'negative_control_receipt'; path = 'receipts\NEGATIVE-CONTROL-RECEIPT.json'; cls = 'receipt'; mime = 'application/json' },
    @{ label = 'benchmark_raw_observations'; path = 'receipts\BENCHMARK-RAW-OBSERVATIONS.json'; cls = 'receipt'; mime = 'application/json' }
)

$regArts = @()
foreach ($d in $deliverables) {
    $fullPath = Join-Path $expRoot $d.path
    $bytes = (Get-Item $fullPath).Length
    $sha = (Get-FileHash -Path $fullPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $artResp = Invoke-V3Tool -Name 'research_register_artifact' -Arguments @{
        run_key         = $runKey
        label           = $d.label
        artifact_class  = $d.cls
        media_type      = $d.mime
        path            = $fullPath
        retention_class = 'metadata_only'
    }
    $regArts += @{
        label     = $d.label
        path      = $d.path
        bytes     = $bytes
        sha256    = $sha
        response  = $artResp
    }
    Write-Output "REGISTERED ARTIFACT $($d.label) -> $($artResp.artifact.key)"
}

# Link to A0 foundation run
$linkA0 = Invoke-V3Tool -Name 'graph_link' -Arguments @{
    source_key = $runKey
    target_key = 'research:ae01-a0-world-s0-20261207T0830Z'
    kind       = 'derived_from'
    rationale  = 'Built and evaluated on frozen AE-01 A0 worlds, ExactS0 enumerator, and AE_CAPSULE_V1 ABI'
}

# Record empirical pain signals
$pains = @(
    @{
        id      = 'ae01-shuffled-correspondence-invariance-deficit'
        title   = 'Flat neural encoders ignore verb-to-outcome correspondence in shuffled_correspondence control'
        lesson  = 'Additive support fusion leaves W64 neural models invariant to shuffled final_obs (0.3484 vs 0.3472) even with typed_role_slots; requires multiplicative (verb_key x transition_delta) KV binding in AE-02.'
        tags    = @('alpine-ettin', 'ae-01', 'af06', 'af07', 'seam-handoff')
        targets = @($runKey)
    },
    @{
        id      = 'ae01-unseen-l1-composition-collapse'
        title   = 'Neural specimens collapse on held-out L1 composite skeletons in AE-CONFIRM (0.044-0.088)'
        lesson  = 'Unfactored neural models drop from 0.22-0.365 on DEV/SELECT L1 to 0.044-0.088 on unseen AE-CONFIRM L1 skeletons while ExactS0 retains 1.000.'
        tags    = @('alpine-ettin', 'ae-01', 'af08', 'compositional-generalization')
        targets = @($runKey)
    },
    @{
        id      = 'ae01-ex8-internal-tick-drift-and-t8-degradation'
        title   = 'Unguarded Clock-II internal ticks degrade S1_GRU (-16.7 pp) and S4_PLASTIC_CTM (-4.2 pp) under EX8 H=32'
        lesson  = 'Additional unguided internal ticks T=8 degrade L2 (S4: 0.352->0.320) and repeated query-time ticks drift without fixed-point damping (S2_CMM stayed 0.625->0.625).'
        tags    = @('alpine-ettin', 'ae-01', 'ex8', 'clock-ii', 'ae-h06')
        targets = @($runKey)
    },
    @{
        id      = 'ae01-bench-host-cpu-partial-isolation'
        title   = 'AE-01 3-process CPU benchmark recorded median host CPU busy 55.0% (> 15% threshold)'
        lesson  = 'Latency observations (qry_p50 11.75-15.63ms) are classified PROVISIONAL_PARTIAL_ISOLATION under shared host background load.'
        tags    = @('alpine-ettin', 'ae-01', 'benchmark', 'provisional')
        targets = @($runKey)
    }
)
foreach ($p in $pains) {
    $null = Invoke-V3Tool -Name 'graph_record_pain' -Arguments $p
}

$verify = Invoke-V3Tool -Name 'graph_verify_consistency' -Arguments @{}
$ckpt = Invoke-V3Tool -Name 'graph_checkpoint' -Arguments @{}

$manifestOut = @{
    schema              = 'ae01.registration_manifest/1'
    run_key             = $runKey
    parent_a0_key       = 'research:ae01-a0-world-s0-20261207T0830Z'
    artifacts           = $regArts
    pain_ids            = ($pains | ForEach-Object { "agent:pain:$($_.id)" })
    verify_consistency  = $verify
    checkpoint          = $ckpt
}
$manifestOut | ConvertTo-Json -Depth 12 | Set-Content (Join-Path $expRoot 'receipts\REGISTRATION-MANIFEST.json') -Encoding UTF8
Write-Output "REGISTRATION COMPLETE. consistent=$($verify.consistent)"
