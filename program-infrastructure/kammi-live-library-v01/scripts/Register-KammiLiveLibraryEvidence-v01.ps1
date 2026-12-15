#Requires -Version 5.1
<#
.SYNOPSIS
Registers the Kammi Live Library qualification evidence in the Kammi V3 Library (metadata only).

.DESCRIPTION
Dry run by default: prints the plan (keys, hashes, sizes) and sends nothing.
With -Register it uses the existing Worker route: kammi-mcp.exe → 127.0.0.1:4193 with the Worker
token referenced by path (never read, printed, or logged by this script).

Live V02 can overwrite keys, so every run uses fresh, never-reused keys with a UTC timestamp and the
script refuses if the run key already exists. Hashes are computed locally (hash_source = client).
Records are proposed research evidence; review is ai_only. No source text, parsed content, or
credential is uploaded.
#>
[CmdletBinding()]
param(
    [switch] $Register,
    [Parameter(Mandatory = $true)][string[]] $EvidenceFiles,
    [Parameter(Mandatory = $true)][string] $Title,
    [Parameter(Mandatory = $true)][string] $Summary,
    [ValidateSet('succeeded', 'failed', 'null', 'aborted')][string] $Status = 'succeeded',
    [string] $Slug = 'qualification',
    [string] $AttemptId,
    [string] $RetryOf,
    [string] $SupersedeKey,
    [string[]] $RunTags = @('kammi-live-library', 'qualification', 'synthetic', 'ai-only'),
    [string] $KammiMcp = 'C:\Program Files\KammiV3\bin\kammi-mcp.exe',
    [string] $Addr = '127.0.0.1:4193',
    [string] $TokenFile = (Join-Path $env:LOCALAPPDATA 'KammiV3\worker.token'),
    [string] $ReceiptOut
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repo = 'C:\code land\clean-rust'
if ($AttemptId -and $AttemptId -notmatch '^\d{8}T\d{9}Z-[a-f0-9]{8}$') { throw 'AttemptId must be UTC timestamp with milliseconds and an 8-character lowercase hex nonce.' }
$ts = if ($AttemptId) { $AttemptId } else { [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ') + '-' + [guid]::NewGuid().ToString('n').Substring(0, 8) }
$runId = "run:kammi-live-library:${Slug}:$ts"
$runKey = "research:$runId"

$arts = @(foreach ($f in $EvidenceFiles) {
    $item = Get-Item -LiteralPath $f
    $rel = $item.FullName.Substring($repo.Length + 1).Replace('\', '/')
    $sha = (Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    $pathHashProvider = [Security.Cryptography.SHA256]::Create()
    try {
        $pathHash = [BitConverter]::ToString($pathHashProvider.ComputeHash([Text.Encoding]::UTF8.GetBytes($rel))).Replace('-', '').ToLowerInvariant().Substring(0, 12)
    } finally { $pathHashProvider.Dispose() }
    $slugName = (($item.Name.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')) + "-$pathHash"
    $media = switch ($item.Extension.ToLowerInvariant()) { '.json' { 'application/json' } '.md' { 'text/markdown' } '.ps1' { 'text/x-powershell' } '.rs' { 'text/x-rust' } '.exe' { 'application/vnd.microsoft.portable-executable' } default { 'application/octet-stream' } }
    [pscustomobject]@{ key = "research:artifact:kammi-live-library:${slugName}:$ts"; id = "artifact:kammi-live-library:${slugName}:$ts"; rel = $rel; sha256 = $sha; bytes = $item.Length; media = $media; name = $item.Name }
})
$duplicateKeys = @($arts | Group-Object key | Where-Object Count -gt 1)
if ($duplicateKeys.Count) { throw "duplicate artifact identities in plan: $($duplicateKeys.Name -join ', ')" }

$plan = [ordered]@{ mode = $(if ($Register) { 'REGISTER' } else { 'DRY_RUN' }); run_key = $runKey; status = $Status; retry_of = $RetryOf; supersede_key = $SupersedeKey
    artifacts = @($arts | ForEach-Object { [ordered]@{ key = $_.key; path = $_.rel; sha256 = $_.sha256; bytes = $_.bytes } }) }
if (-not $Register) { $plan | ConvertTo-Json -Depth 5; return }
if (-not (Test-Path -LiteralPath $KammiMcp)) { throw "kammi-mcp.exe not found: $KammiMcp" }
if (-not (Test-Path -LiteralPath $TokenFile)) { throw 'Worker token file not present (referenced by path only).' }
if ($ReceiptOut -and (Test-Path -LiteralPath $ReceiptOut)) { throw "receipt exists: $ReceiptOut" }

$script:rid = 0
function Invoke-Mcp([object[]]$Calls) {
    $lines = foreach ($c in $Calls) { $script:rid++; (@{ jsonrpc = '2.0'; id = $script:rid; method = 'tools/call'; params = @{ name = $c.name; arguments = $c.args } } | ConvertTo-Json -Depth 12 -Compress) }
    $req = Join-Path $env:TEMP ("klreg-" + [guid]::NewGuid().ToString('n') + '.jsonl')
    [IO.File]::WriteAllText($req, (($lines -join "`n") + "`n"), (New-Object Text.UTF8Encoding($false)))
    try {
        $out = cmd /c "`"$KammiMcp`" --addr $Addr --token-file `"$TokenFile`" < `"$req`" 2>nul"
    } finally { Remove-Item -LiteralPath $req -Force -ErrorAction SilentlyContinue }
    $resp = @($out | Where-Object { $_ -match '^\s*\{' } | ForEach-Object { $_ | ConvertFrom-Json })
    if ($resp.Count -ne $Calls.Count) { throw "expected $($Calls.Count) responses, got $($resp.Count)" }
    foreach ($r in $resp) { if ($r.PSObject.Properties['error']) { throw "MCP error: $($r.error.message)" } }
    $resp
}

# fresh-key guard
$probe = Invoke-Mcp @(@{ name = 'graph_get_node'; args = @{ key = $runKey } })
if (-not ($probe[0].result.isError)) { throw "run key already exists: $runKey" }

$meta = @{ campaign = 'kammi-live-library'; status = $Status; review = 'ai_only'; authority = 'proposed_evidence_only'
    retention_class = 'metadata_only'; hash_source = 'client'; owner_go = 'OWNER:GO Kammi Live Library (2026-11-29)'
    retry_of = $RetryOf; registered_utc = [DateTime]::UtcNow.ToString('o') }
$calls = @(@{ name = 'graph_upsert_node'; args = @{ namespace = 'research'; id = $runId; kind = 'experiment'; title = $Title; summary = $Summary
            tags = $RunTags; authority_status = 'proposed'; metadata = $meta } })
foreach ($a in $arts) {
    $calls += @{ name = 'graph_upsert_node'; args = @{ namespace = 'research'; id = $a.id; kind = 'artifact'; title = $a.name; summary = "Metadata-only registration of $($a.rel)"
        evidence_sha256 = $a.sha256; authority_status = 'proposed'; source_uri = $a.rel; tags = @($RunTags | Where-Object { $_ -ne 'synthetic' }) + @('metadata-only')
        metadata = @{ bytes = $a.bytes; media_type = $a.media; hash_source = 'client'; retention_class = 'metadata_only'; run_key = $runKey } } }
    $calls += @{ name = 'graph_link'; args = @{ source_key = $runKey; target_key = $a.key; kind = 'produced'; rationale = 'qualification evidence (metadata only)' } }
}
if ($RetryOf) { $calls += @{ name = 'graph_link'; args = @{ source_key = $runKey; target_key = $RetryOf; kind = 'derived_from'; rationale = 'retry of an earlier attempt; earlier attempt kept' } } }
$receipt = [ordered]@{ schema = 'kammi-live-library.library-registration-receipt/v1'; utc = [DateTime]::UtcNow.ToString('o'); route = "kammi-mcp → $Addr (V02 Worker, token by path)"
    run_key = $runKey; status = 'WRITE_STARTED'; requested_status = $Status; artifacts = $plan.artifacts; read_back_hashes_match = $false
    graph_revision = $null; identity_sha256 = $null; failure = $null
    limitations = 'V02 accepts client-supplied hashes and attributes writes to the Worker role only (no per-agent identity).' }
if ($ReceiptOut) { New-Item -ItemType Directory -Force -Path (Split-Path -Parent $ReceiptOut) | Out-Null; $receipt | ConvertTo-Json -Depth 6 | Set-Content -Encoding utf8 -LiteralPath $ReceiptOut }
try {
    $null = Invoke-Mcp $calls

    # Read back every distinct artifact identity before reporting success.
    $rb = Invoke-Mcp (@(@{ name = 'graph_get_node'; args = @{ key = $runKey } }) + @($arts | ForEach-Object { @{ name = 'graph_get_node'; args = @{ key = $_.key } } }) + @(@{ name = 'graph_stats'; args = @{} }))
    $mismatch = @()
    for ($i = 0; $i -lt $arts.Count; $i++) {
        $n = $rb[$i + 1].result.structuredContent
        if ($n.evidence_sha256 -ne $arts[$i].sha256) { $mismatch += $arts[$i].key }
    }
    if ($mismatch.Count) { throw "read-back hash mismatch: $($mismatch -join ', ')" }
    if ($SupersedeKey) {
        $sup = Invoke-Mcp @(@{ name = 'graph_supersede'; args = @{ old_key = $SupersedeKey; new_key = $runKey; rationale = 'Superseded after a metadata-only registration identity collision was found; original attempt retained for audit.' } })
        if ($sup[0].result.isError -eq $true) { throw 'graph_supersede returned isError=true.' }
        $receipt.superseded_key = $SupersedeKey
        $receipt.supersession_succeeded = $true
    }
    $receipt.utc = [DateTime]::UtcNow.ToString('o')
    $receipt.status = $Status
    $receipt.read_back_hashes_match = $true
    $receipt.graph_revision = $rb[-1].result.structuredContent.revision
    $receipt.identity_sha256 = $rb[-1].result.structuredContent.identity_sha256
    if ($ReceiptOut) { $receipt | ConvertTo-Json -Depth 6 | Set-Content -Encoding utf8 -LiteralPath $ReceiptOut }
} catch {
    $receipt.utc = [DateTime]::UtcNow.ToString('o')
    $receipt.status = 'FAILED_OR_UNVERIFIED'
    $receipt.failure = $_.Exception.Message
    if ($ReceiptOut) { $receipt | ConvertTo-Json -Depth 6 | Set-Content -Encoding utf8 -LiteralPath $ReceiptOut }
    throw
}
$receipt | ConvertTo-Json -Depth 6
