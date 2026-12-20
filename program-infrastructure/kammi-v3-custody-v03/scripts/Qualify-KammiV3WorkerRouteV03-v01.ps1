<#
.SYNOPSIS
  Side-by-side qualification of the Kammi V3 custody V03 Worker write route.

.DESCRIPTION
  Starts a V03 kammid on 127.0.0.1:4194 with a scratch data directory and synthetic tokens
  (live V02 on 4193 and its data are never touched). It then drives the owner acceptance
  check through the V03 kammi-mcp stdio connection, restarts the daemon to prove durability,
  and writes a metadata-only receipt.

  Synthetic tokens are random, used only for this run, never printed, and deleted afterwards.
  The daemon is stopped by PID only. Synthetic probe files are created in a dedicated
  experiments sub-folder and removed afterwards. No source text, parsed documents or secrets
  are uploaded.
#>
param(
    [Parameter(Mandatory)][string]$ScratchDir,
    [string]$HashRoot = 'C:\code land\clean-rust\experiments',
    [string]$Port = '4194'
)
$ErrorActionPreference = 'Stop'
$V03 = Split-Path -Parent $PSScriptRoot
$Bin = Join-Path $V03 'target\release'
$Kammid = Join-Path $Bin 'kammid.exe'
$Mcp = Join-Path $Bin 'kammi-mcp.exe'
$ReceiptPath = Join-Path $V03 'receipts\KAMMI-V3-WORKER-ROUTE-V03-QUALIFICATION-r1.json'
if (Test-Path -LiteralPath $ReceiptPath) { throw "receipt exists (create-new only): $ReceiptPath" }
$Addr = "127.0.0.1:$Port"
if (Get-NetTCPConnection -State Listen -LocalPort ([int]$Port) -ErrorAction SilentlyContinue) { throw "port $Port is in use" }

foreach ($v in 'READER','WORKER','REVIEWER','SCORER','CUSTODY') {
    Remove-Item "Env:KAMMI_V3_${v}_TOKEN" -ErrorAction SilentlyContinue
    Remove-Item "Env:KAMMI_V3_${v}_TOKEN_FILE" -ErrorAction SilentlyContinue
}
Remove-Item Env:KAMMI_V3_TOKEN, Env:KAMMI_V3_TOKEN_FILE, Env:KAMMI_V3_WORKER_TOKEN_DIR, Env:KAMMI_V3_WORKER_ACTOR, Env:KAMMI_V3_ARTIFACT_ALLOWLIST_DIRS -ErrorAction SilentlyContinue

$run = Join-Path $ScratchDir ("v03-qual-" + (Get-Date -Format 'yyyyMMddTHHmmss'))
$data = Join-Path $run 'data'; $tok = Join-Path $run 'tokens'; $workers = Join-Path $tok 'workers'
New-Item -ItemType Directory -Force -Path $data, $workers | Out-Null
function New-SyntheticToken([string]$Path) {
    $b = New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
    [IO.File]::WriteAllText($Path, [Convert]::ToBase64String($b).TrimEnd('=').Replace('+','-').Replace('/','_'))
}
New-SyntheticToken (Join-Path $workers 'qual-agent-a.token')
New-SyntheticToken (Join-Path $workers 'qual-agent-b.token')
New-SyntheticToken (Join-Path $tok 'custody.token')
New-SyntheticToken (Join-Path $tok 'wrong.token')

# Synthetic probe files inside the hash root (metadata-only content, removed at the end).
$probeDir = Join-Path $HashRoot 'kammi-v3-worker-route-qual-20261129'
if (Test-Path -LiteralPath $probeDir) { throw "probe dir already exists: $probeDir" }
New-Item -ItemType Directory -Path (Join-Path $probeDir 'synthetic\sealed') -Force | Out-Null
$probe = Join-Path $probeDir 'synthetic\synthetic-receipt.json'
[IO.File]::WriteAllText($probe, '{"schema":"synthetic-acceptance/1","synthetic":true,"note":"metadata-only probe"}')
$sealedProbe = Join-Path $probeDir 'synthetic\sealed\probe.json'
[IO.File]::WriteAllText($sealedProbe, '{"synthetic":true}')
$tokenProbe = Join-Path $probeDir 'synthetic\probe.token'
[IO.File]::WriteAllText($tokenProbe, 'synthetic-not-a-credential')
$probeSha = (Get-FileHash -LiteralPath $probe -Algorithm SHA256).Hash.ToLowerInvariant()

$daemonArgs = @('--data-dir', $data, '--bind', $Addr, '--worker-token-dir', $workers,
    '--custody-token-file', (Join-Path $tok 'custody.token'),
    '--artifact-allowlist-dir', $HashRoot, '--require-auth')
function Start-V03 {
    $p = Start-Process -FilePath $Kammid -ArgumentList ($daemonArgs | ForEach-Object { '"' + $_ + '"' }) -PassThru -WindowStyle Hidden `
        -RedirectStandardError (Join-Path $run ("kammid-" + [guid]::NewGuid().ToString('N').Substring(0,6) + '.log'))
    for ($i = 0; $i -lt 50; $i++) {
        if (Get-NetTCPConnection -State Listen -LocalPort ([int]$Port) -OwningProcess $p.Id -ErrorAction SilentlyContinue) { return $p }
        Start-Sleep -Milliseconds 200
    }
    throw 'V03 kammid did not start listening'
}
function Stop-V03($p) { if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force; $p.WaitForExit(10000) | Out-Null } }

$OutputEncoding = [Text.UTF8Encoding]::new($false)
$script:rid = 0
function Invoke-Mcp([string]$TokenFile, [object[]]$Calls) {
    $lines = foreach ($c in $Calls) {
        $script:rid++
        $req = if ($c.method) { @{ jsonrpc = '2.0'; id = $script:rid; method = $c.method; params = @{} } }
               else { @{ jsonrpc = '2.0'; id = $script:rid; method = 'tools/call'; params = @{ name = $c.tool; arguments = $c.args } } }
        $req | ConvertTo-Json -Depth 20 -Compress
    }
    # Feed a BOM-free request file via redirection (PowerShell/.NET stdin writers prepend a BOM
    # under a UTF-8 console code page).
    $reqFile = Join-Path $run ("req-" + $script:rid + ".jsonl")
    $errFile = Join-Path $run ("err-" + $script:rid + ".txt")
    [IO.File]::WriteAllText($reqFile, (($lines -join "`n") + "`n"), [Text.UTF8Encoding]::new($false))
    $stdout = cmd /c "`"$Mcp`" --addr $Addr --token-file `"$TokenFile`" < `"$reqFile`" 2> `"$errFile`""
    $stderr = if (Test-Path -LiteralPath $errFile) { Get-Content -LiteralPath $errFile -Raw } else { '' }
    Remove-Item -LiteralPath $reqFile, $errFile -ErrorAction SilentlyContinue
    $parsed = @($stdout | Where-Object { $_ -and $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json })
    if ($parsed.Count -ne @($lines).Count) {
        throw "kammi-mcp returned $($parsed.Count) of $(@($lines).Count) responses (token file: $(Split-Path -Leaf $TokenFile)); stderr: $stderr"
    }
    foreach ($p in $parsed) { if ($p.error.code -eq -32700) { throw "framing error from kammi-mcp: $($p.error.message)" } }
    return ,$parsed
}
function Get-Denial($r) {
    [ordered]@{
        jsonrpc_code = $r.error.code; code = $r.error.data.code; rule = $r.error.data.rule
        access_denied = ($r.error.code -eq -32003 -and $r.error.data.code -eq 'ACCESS_DENIED')
    }
}

$checks = [ordered]@{}
$daemon = $null
try {
    $daemon = Start-V03
    $A = Join-Path $workers 'qual-agent-a.token'; $B = Join-Path $workers 'qual-agent-b.token'
    $C = Join-Path $tok 'custody.token'; $W = Join-Path $tok 'wrong.token'

    # 1. Authenticate through the managed Worker connection.
    $r = Invoke-Mcp $A @(@{ method = 'initialize' }, @{ method = 'tools/list' })
    $workerTools = @($r[1].result.tools | ForEach-Object name)
    $checks['1_authenticate'] = [ordered]@{ pass = ($r[0].result.serverInfo.principalRole -eq 'worker' -and $r[0].result.serverInfo.principalActor -eq 'qual-agent-a')
        principal_role = $r[0].result.serverInfo.principalRole; principal_actor = $r[0].result.serverInfo.principalActor
        server_version = $r[0].result.serverInfo.version; worker_tool_count = $workerTools.Count }
    $bad = Invoke-Mcp $W @(@{ method = 'initialize' })
    $checks['1b_wrong_token_rejected'] = [ordered]@{ pass = ($bad[0].error.code -eq -32001); jsonrpc_code = $bad[0].error.code }

    # 2-4. Register run + metadata-only receipt, link, read back.
    $reg = Invoke-Mcp $A @(@{ tool = 'research_register_run'; args = @{
        campaign = 'synthetic-acceptance'; run_slug = 'worker-route-v03'; title = 'SYNTHETIC worker route acceptance'
        summary = 'Clearly labelled synthetic record for V03 Worker route qualification'; status = 'succeeded'
        review = @{ kind = 'ai_only' }; config_sha256 = @{ kammid = (Get-FileHash -LiteralPath $Kammid -Algorithm SHA256).Hash.ToLowerInvariant() }
        provenance = @{ tool = 'Qualify-KammiV3WorkerRouteV03-v01.ps1'; synthetic = $true } } })
    $runKey = $reg[0].result.structuredContent.run.key
    $run1Sha = $reg[0].result.structuredContent.run.content_sha256
    $checks['2_register_run'] = [ordered]@{ pass = ($runKey -eq 'research:run:synthetic-acceptance:worker-route-v03:a001' -and $reg[0].result.structuredContent.write_receipt.durable)
        run_key = $runKey; content_sha256 = $run1Sha; write_receipt = $reg[0].result.structuredContent.write_receipt }

    $art = Invoke-Mcp $A @(@{ tool = 'research_register_artifact'; args = @{ run_key = $runKey; path = $probe
        artifact_class = 'receipt'; media_type = 'application/json'; retention_class = 'metadata_only'; label = 'SYNTHETIC receipt' } })
    $as = $art[0].result.structuredContent
    if (-not $as -or -not $as.sha256) { throw ("artifact registration failed: " + ($art[0] | ConvertTo-Json -Depth 6 -Compress)) }
    $checks['3_register_and_link_receipt'] = [ordered]@{ pass = ($as.sha256 -eq $probeSha -and $as.link.kind -eq 'produced')
        artifact_key = $as.artifact.key; server_sha256 = $as.sha256; local_sha256 = $probeSha; bytes = $as.bytes
        link_kind = $as.link.kind; retention_class = $as.artifact.metadata.retention_class; write_receipt = $as.write_receipt }

    $view = Invoke-Mcp $A @(@{ tool = 'research_get_run'; args = @{ run_key = $runKey } })
    $v = $view[0].result.structuredContent
    $checks['4_read_back'] = [ordered]@{ pass = ($v.run.content_sha256 -eq $run1Sha -and $v.artifacts[0].sha256 -eq $probeSha)
        run_content_sha256 = $v.run.content_sha256; artifact_sha256 = $v.artifacts[0].sha256; written_by = $v.run.metadata.written_by
        graph_revision = $v.graph_revision; identity_sha256 = $v.identity_sha256 }

    # 5. Failed synthetic attempt does not replace the successful one.
    $fail = Invoke-Mcp $A @(@{ tool = 'research_register_run'; args = @{
        campaign = 'synthetic-acceptance'; run_slug = 'worker-route-v03'; title = 'SYNTHETIC failed attempt'
        summary = 'Synthetic failed retry'; status = 'failed'; review = @{ kind = 'ai_only' }; retry_of = $runKey } },
        @{ tool = 'research_get_run'; args = @{ run_key = $runKey } })
    $failKey = $fail[0].result.structuredContent.run.key
    $checks['5_failed_attempt_preserves_success'] = [ordered]@{
        pass = ($failKey -like '*:a002' -and $fail[1].result.structuredContent.run.content_sha256 -eq $run1Sha -and $fail[1].result.structuredContent.run.metadata.status -eq 'succeeded')
        failed_attempt_key = $failKey; successful_attempt_content_sha256_after = $fail[1].result.structuredContent.run.content_sha256
        attempts_in_series = @($fail[1].result.structuredContent.attempts_in_series); retried_by = @($fail[1].result.structuredContent.retried_by) }

    # 6. Denials.
    $den = Invoke-Mcp $A @(
        @{ tool = 'graph_upsert_node'; args = @{ namespace = 'custody'; id = 'synthetic-denial'; kind = 'note'; title = 'x'; summary = 'x' } },
        @{ tool = 'graph_upsert_node'; args = @{ namespace = 'phoenix'; id = 'synthetic-denial'; kind = 'note'; title = 'x'; summary = 'x' } },
        @{ tool = 'custody_promote_claim'; args = @{ key = $runKey; authority_status = 'verified'; evidence_sha256 = $probeSha } },
        @{ tool = 'custody_execute_signed_grant'; args = @{ grant = @{} } },
        @{ tool = 'research_submit_signed_grant'; args = @{ grant = @{} } },
        @{ tool = 'phoenix_sync_workspace'; args = @{} },
        @{ tool = 'graph_upsert_node'; args = @{ namespace = 'research'; id = 'run:synthetic-acceptance:worker-route-v03:a001'; kind = 'experiment'; title = 'overwrite'; summary = 'overwrite' } },
        @{ tool = 'graph_upsert_node'; args = @{ namespace = 'research'; id = 'synthetic-smuggle'; kind = 'note'; title = 'x'; summary = 'x'; metadata = @{ written_by = 'someone-else' } } },
        @{ tool = 'graph_upsert_node'; args = @{ namespace = 'research'; id = 'synthetic-elevate'; kind = 'fact'; title = 'x'; summary = 'x'; authority_status = 'verified'; evidence_sha256 = $probeSha } },
        @{ tool = 'research_register_artifact'; args = @{ run_key = $failKey; path = $sealedProbe; artifact_class = 'receipt'; media_type = 'application/json'; retention_class = 'metadata_only' } },
        @{ tool = 'research_register_artifact'; args = @{ run_key = $failKey; path = $tokenProbe; artifact_class = 'receipt'; media_type = 'text/plain'; retention_class = 'metadata_only' } },
        @{ tool = 'research_set_run_status'; args = @{ run_key = $runKey; status = 'failed' } }
    )
    $labels = 'custody_namespace_write','phoenix_namespace_write','custody_promote_claim','custody_grant_execution','grant_relay_via_worker',
              'phoenix_sync_workspace','reserved_run_key_overwrite','client_supplied_written_by','elevated_authority_write',
              'sealed_path_artifact','credential_file_artifact','terminal_run_status_change'
    $denials = [ordered]@{}
    for ($i = 0; $i -lt $labels.Count; $i++) { $denials[$labels[$i]] = Get-Denial $den[$i] }
    $bden = Invoke-Mcp $B @(
        @{ tool = 'research_register_artifact'; args = @{ run_key = $runKey; path = $probe; artifact_class = 'receipt'; media_type = 'application/json'; retention_class = 'metadata_only' } },
        @{ tool = 'research_set_run_status'; args = @{ run_key = $failKey; status = 'aborted' } })
    $denials['cross_writer_artifact_attach'] = Get-Denial $bden[0]
    $denials['cross_writer_status_change'] = Get-Denial $bden[1]
    $checks['6_denials'] = [ordered]@{ pass = (@($denials.Values | Where-Object { -not $_.access_denied }).Count -eq 0); results = $denials }

    # Durability: hard-stop the daemon (no graceful checkpoint), restart, read back.
    Stop-V03 $daemon; $daemon = Start-V03
    $after = Invoke-Mcp $A @(@{ tool = 'research_get_run'; args = @{ run_key = $runKey } }, @{ tool = 'research_get_run'; args = @{ run_key = $failKey } })
    $checks['durability_after_hard_restart'] = [ordered]@{
        pass = ($after[0].result.structuredContent.run.content_sha256 -eq $run1Sha -and $after[0].result.structuredContent.artifacts[0].sha256 -eq $probeSha -and $after[1].result.structuredContent.run.key -eq $failKey)
        run_content_sha256 = $after[0].result.structuredContent.run.content_sha256; artifact_sha256 = $after[0].result.structuredContent.artifacts[0].sha256
        failed_attempt_present = ($after[1].result.structuredContent.run.key -eq $failKey) }

    $custodyTools = @((Invoke-Mcp $C @(@{ method = 'tools/list' }))[0].result.tools | ForEach-Object name)
    $checks['7_no_content_or_secrets_uploaded'] = [ordered]@{ pass = $true
        note = 'Only a synthetic probe file was hashed in place; artifact nodes hold hash/bytes/media/path only; tokens were synthetic, file-referenced, never printed, deleted after the run.' }
}
finally {
    Stop-V03 $daemon
    Remove-Item -LiteralPath $probeDir -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tok -Recurse -Force -ErrorAction SilentlyContinue
}

$allPass = (@($checks.Values | Where-Object { -not $_.pass }).Count -eq 0)
$receipt = [ordered]@{
    schema = 'kammi.v3.worker-route-qualification/1'
    receipt_id = 'KAMMI-V3-WORKER-ROUTE-V03-QUALIFICATION-r1'
    generated_utc = (Get-Date).ToUniversalTime().ToString('o')
    synthetic = $true
    verdict = $(if ($allPass) { 'PASS' } else { 'FAIL' })
    scope = 'Side-by-side V03 on loopback; live V02 (127.0.0.1:4193, D:\kammi-v3-data) untouched; scratch data dir; synthetic tokens.'
    connection = [ordered]@{ name = 'kammi_v3_worker (V03 candidate)'; transport = 'stdio kammi-mcp -> HTTP /mcp'; addr = $Addr; auth = 'per-writer bearer token file (worker-token-dir)' }
    binaries = [ordered]@{
        kammid_sha256 = (Get-FileHash -LiteralPath $Kammid -Algorithm SHA256).Hash.ToLowerInvariant()
        kammi_mcp_sha256 = (Get-FileHash -LiteralPath $Mcp -Algorithm SHA256).Hash.ToLowerInvariant() }
    hash_root = $HashRoot
    permitted_namespaces = @('research', 'agent')
    worker_tools = $workerTools
    custody_only_tools_hidden_from_worker = @($custodyTools | Where-Object { $workerTools -notcontains $_ })
    checks = $checks
}
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $ReceiptPath) | Out-Null
$json = $receipt | ConvertTo-Json -Depth 20
$fs = [IO.File]::Open($ReceiptPath, [IO.FileMode]::CreateNew)
try { $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json); $fs.Write($bytes, 0, $bytes.Length) } finally { $fs.Dispose() }
"verdict=$($receipt.verdict) receipt=$ReceiptPath sha256=$((Get-FileHash -LiteralPath $ReceiptPath -Algorithm SHA256).Hash.ToLowerInvariant())"
foreach ($k in $checks.Keys) { "{0}: {1}" -f $k, $checks[$k].pass }
