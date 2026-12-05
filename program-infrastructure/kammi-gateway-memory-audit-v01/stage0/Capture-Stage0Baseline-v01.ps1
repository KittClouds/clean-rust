#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$GatewayExe = 'D:\cargo-targets\kammi-live-library-v01\release\kammi-link-gateway.exe',
    [string]$LiveHybridStore = (Join-Path $env:LOCALAPPDATA 'KammiHybridRuntime\fob01-operational'),
    [string]$OutputJson = (Join-Path $PSScriptRoot 'BASELINE-RECEIPT-v01.json'),
    [int]$Port = 4197
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-Sha256([byte[]]$Bytes) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-', '').ToLowerInvariant() } finally { $sha.Dispose() }
}

$queryPath = Join-Path $PSScriptRoot 'BASELINE-QUERY-SET-v01.json'
$queryBytes = [IO.File]::ReadAllBytes($queryPath)
$querySet = [Text.Encoding]::UTF8.GetString($queryBytes) | ConvertFrom-Json
$querySetSha = (Get-FileHash -LiteralPath $queryPath -Algorithm SHA256).Hash.ToLowerInvariant()
$expectedExeSha = 'e13579cd4d1f895a19d07cf95e2febff4e0d8d76cb8438666b153295fbfe1b41'
if (-not (Test-Path -LiteralPath $GatewayExe -PathType Leaf)) { throw "Gateway executable missing: $GatewayExe" }
$exeSha = (Get-FileHash -LiteralPath $GatewayExe -Algorithm SHA256).Hash.ToLowerInvariant()
if ($exeSha -cne $expectedExeSha) { throw "Gateway executable hash mismatch: $exeSha" }
if (Test-Path -LiteralPath $OutputJson) { throw "Create-new receipt already exists: $OutputJson" }
if (Get-NetTCPConnection -LocalAddress 127.0.0.1 -LocalPort $Port -State Listen -ErrorAction SilentlyContinue) { throw "Diagnostic port $Port is already in use." }

$currentPath = Join-Path $LiveHybridStore 'CURRENT.json'
$currentBytes = [IO.File]::ReadAllBytes($currentPath)
$current = [Text.Encoding]::UTF8.GetString($currentBytes) | ConvertFrom-Json
$sourceGenDir = Join-Path (Join-Path $LiveHybridStore 'generations') $current.generation_id
$sourceManifestPath = Join-Path $sourceGenDir 'manifest.json'
if (-not (Test-Path -LiteralPath $sourceManifestPath -PathType Leaf)) { throw 'CURRENT generation manifest is missing.' }
$manifestSha = (Get-FileHash -LiteralPath $sourceManifestPath -Algorithm SHA256).Hash.ToLowerInvariant()
if ($manifestSha -cne $current.manifest_sha256.ToLowerInvariant()) { throw 'CURRENT pointer manifest hash does not match its generation.' }

$runRoot = Join-Path $env:LOCALAPPDATA ("KammiGatewayStage0\baseline-" + [Guid]::NewGuid().ToString('N'))
$hybridDir = Join-Path $runRoot 'hybrid'
$scratchGenDir = Join-Path (Join-Path $hybridDir 'generations') $current.generation_id
$dataDir = Join-Path $runRoot 'data'
$emptyRoot = Join-Path $runRoot 'empty-root'
$stdout = Join-Path $runRoot 'gateway.stdout.log'
$stderr = Join-Path $runRoot 'gateway.stderr.log'
$null = New-Item -ItemType Directory -Force -Path $scratchGenDir,$dataDir,$emptyRoot
$proc = $null
try {
    Get-ChildItem -LiteralPath $sourceGenDir -Force | Copy-Item -Destination $scratchGenDir -Force
    [IO.File]::WriteAllBytes((Join-Path $hybridDir 'CURRENT.json'), $currentBytes)
    $revocationsPath = Join-Path $LiveHybridStore 'revocations.json'
    if (Test-Path -LiteralPath $revocationsPath -PathType Leaf) { Copy-Item -LiteralPath $revocationsPath -Destination (Join-Path $hybridDir 'revocations.json') }

    $args = @(
        '--bind', "127.0.0.1:$Port",
        '--data-dir', "`"$dataDir`"",
        '--public-origin', "http://127.0.0.1:$Port",
        '--enable-hybrid-runtime-exp',
        '--hybrid-store-dir', "`"$hybridDir`"",
        '--no-v3-bridge', '--no-live-library', '--no-default-phoenix-vault',
        '--library-root', "stage0-empty=`"$emptyRoot`"",
        '--hybrid-telemetry-jsonl', "`"$(Join-Path $runRoot 'hybrid-telemetry.jsonl')`""
    )
    $proc = Start-Process -FilePath $GatewayExe -ArgumentList $args -WindowStyle Hidden -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru
    $base = "http://127.0.0.1:$Port"
    $ready = $false
    for ($i=0; $i -lt 120; $i++) {
        Start-Sleep -Milliseconds 250
        if ($proc.HasExited) { throw "Isolated gateway exited early; see $stderr" }
        try {
            $health = Invoke-RestMethod -Uri "$base/health" -TimeoutSec 2
            $listener = @(Get-NetTCPConnection -LocalAddress 127.0.0.1 -LocalPort $Port -State Listen -ErrorAction SilentlyContinue)
            if ($health.status -ceq 'ok' -and $listener.Count -eq 1 -and $listener[0].OwningProcess -eq $proc.Id) { $ready = $true; break }
        } catch {}
    }
    if (-not $ready) { throw 'Isolated gateway did not become healthy on its verified loopback port.' }

    $tokenPath = Join-Path $dataDir 'secrets\readonly_probe.token'
    $token = ([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($tokenPath))).Trim()
    $headers = @{ Authorization = "Bearer $token"; Accept = 'application/json, text/event-stream'; 'MCP-Protocol-Version' = '2025-11-25' }
    $uri = "$base/mcp/library/v1"
    $initialize = @{ jsonrpc='2.0'; id=1; method='initialize'; params=@{ protocolVersion='2025-11-25'; capabilities=@{}; clientInfo=@{name='kammi-stage0-baseline';version='1.0'} } } | ConvertTo-Json -Depth 8 -Compress
    $init = Invoke-RestMethod -Uri $uri -Method Post -Headers $headers -ContentType 'application/json' -Body $initialize -TimeoutSec 60
    if (-not $init.result.protocolVersion) { throw 'MCP initialize response was not valid.' }
    $toolsList = @{ jsonrpc='2.0'; id=2; method='tools/list'; params=@{} } | ConvertTo-Json -Depth 8 -Compress
    $listed = Invoke-RestMethod -Uri $uri -Method Post -Headers $headers -ContentType 'application/json' -Body $toolsList -TimeoutSec 60
    $toolNames = @($listed.result.tools | ForEach-Object { $_.name } | Sort-Object)
    if ($toolNames -notcontains 'library_search_hybrid_exp') { throw 'Isolated MCP server did not expose library_search_hybrid_exp.' }

    $baseline = New-Object System.Collections.Generic.List[object]
    $callId = 10
    foreach ($q in $querySet.queries) {
        $callId++
        $call = @{ jsonrpc='2.0'; id=$callId; method='tools/call'; params=@{ name='library_search_hybrid_exp'; arguments=@{ query=$q.query; limit=[int]$querySet.request_defaults.limit; backend=[string]$querySet.request_defaults.backend; packing_mode=[string]$querySet.request_defaults.packing_mode; fallback_fts5=[bool]$querySet.request_defaults.fallback_fts5 } } } | ConvertTo-Json -Depth 12 -Compress
        $response = Invoke-RestMethod -Uri $uri -Method Post -Headers $headers -ContentType 'application/json' -Body $call -TimeoutSec 180
        $rpcError = $response.PSObject.Properties['error']
        $isToolError = $response.result.PSObject.Properties['isError']
        if (($rpcError -and $rpcError.Value) -or ($isToolError -and $isToolError.Value)) { throw "Baseline query $($q.id) failed." }
        $v = $response.result.structuredContent
        $hits = @($v.hits | ForEach-Object {
            $textHash = Get-Sha256 ([Text.Encoding]::UTF8.GetBytes([string]$_.text))
            [ordered]@{ rank=$_.rank; artifact_id=$_.artifact_id; rel_path=$_.rel_path; span_id=$_.span_id; heading_path=$_.heading_path; start_byte=$_.start_byte; end_byte=$_.end_byte; content_sha256=$_.content_sha256; final_score=$_.final_score; estimated_tokens=$_.estimated_tokens; provenance_classification=$_.provenance_classification; authoritative_claim_status=$_.authoritative_claim_status; channel_traces=$_.channel_traces; text_sha256=$textHash }
        })
        $fallbackHits = @($v.fallback_fts5_hits | ForEach-Object { [ordered]@{rank=$_.rank;artifact_id=$_.artifact_id;rel_path=$_.rel_path;sha256=$_.sha256;bm25_score=$_.bm25_score} })
        $projection = [ordered]@{ status=$v.status; hybrid_enabled_flag=$v.hybrid_enabled_flag; hybrid_active=$v.hybrid_active; lazy_loaded_on_this_call=$v.lazy_loaded_on_this_call; generation_id=$v.generation_id; actual_backend_used=$v.actual_backend_used; packing_mode_used=$v.packing_mode_used; c2_configuration_id=$v.c2_configuration_id; fallback_used=$v.fallback_used; fallback_reason=$v.fallback_reason; budget_tokens_used=$v.budget_tokens_used; admitted_spans=$v.admitted_spans; redacted_by_policy_count=$v.redacted_by_policy_count; containment_ok=$v.containment_ok; shadow_top10_overlap_vs_exact=$v.shadow_top10_overlap_vs_exact; hits=$hits; fallback_fts5_hits=$fallbackHits; coverage_observability=$v.coverage_observability; scope_boundary=$v.scope_boundary; text_is_untrusted_source_material=$v.text_is_untrusted_source_material }
        $canonical = ConvertTo-Json -InputObject $projection -Depth 20 -Compress
        $digest = Get-Sha256 ([Text.Encoding]::UTF8.GetBytes($canonical))
        $baseline.Add([ordered]@{ query_id=$q.id; request_sha256=(Get-Sha256 ([Text.Encoding]::UTF8.GetBytes([string]$q.query))); response_projection_sha256=$digest; status=$v.status; generation_id=$v.generation_id; actual_backend_used=$v.actual_backend_used; hit_count=$hits.Count; hit_ids=@($hits | ForEach-Object { $_.span_id }); hit_projection=$hits })
    }
    $receipt = [ordered]@{
        schema='kammi-gateway-memory-stage0-baseline/v1'; created_utc=[DateTime]::UtcNow.ToString('o'); status='BASELINE_FROZEN';
        candidate_executable_sha256=$exeSha; candidate_executable=$GatewayExe; query_set_sha256=$querySetSha;
        source_generation_id=$current.generation_id; source_manifest_sha256=$manifestSha; source_pointer_sha256=(Get-Sha256 $currentBytes);
        isolated_gateway_pid=$proc.Id; isolated_port=$Port; exposed_tool_count=$toolNames.Count; hybrid_tool_exposed=$true;
        query_projection='hit identity, offsets, scores, authority/provenance labels and SHA-256 of returned hit text; no returned text persisted'; queries=$baseline.ToArray();
        scratch_cleanup='WILL_BE_DELETED_BY_FINALLY';
    }
    $json = ConvertTo-Json -InputObject $receipt -Depth 20
    [IO.File]::WriteAllText($OutputJson, $json, [Text.UTF8Encoding]::new($false))
} finally {
    if ($proc -and -not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue; $proc.WaitForExit(10000) | Out-Null }
    if (Test-Path -LiteralPath $runRoot) {
        $rootFull = [IO.Path]::GetFullPath($runRoot).TrimEnd('\') + '\'
        $allowedFull = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'KammiGatewayStage0')).TrimEnd('\') + '\'
        if (-not $rootFull.StartsWith($allowedFull, [StringComparison]::OrdinalIgnoreCase)) { throw "Refusing scratch cleanup outside the Stage0 root: $rootFull" }
        if ((Get-Item -LiteralPath $runRoot).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Refusing to recursively delete a reparse-point scratch root.' }
        Remove-Item -LiteralPath $runRoot -Recurse -Force
    }
}

Write-Output "BASELINE_FROZEN $OutputJson"
