param(
    [switch]$Apply,
    [string]$ManifestPath = (Join-Path $PSScriptRoot '..\LOCAL_AGENT_PERMISSIONS_ARTIFACT_MANIFEST_V01.json'),
    [string]$McpExe = 'C:\Program Files\KammiV3\bin\kammi-mcp.exe',
    [string]$McpAddress = '127.0.0.1:4193'
)

$ErrorActionPreference = 'Stop'

function Get-ArtifactEntry([string]$Role, [string]$Path) {
    $fullPath = [System.IO.Path]::GetFullPath($Path)
    if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) { throw "Missing artifact: $fullPath" }
    $file = Get-Item -LiteralPath $fullPath
    $digest = (Get-FileHash -LiteralPath $fullPath -Algorithm SHA256).Hash.ToLowerInvariant()
    [pscustomobject]@{
        role = $Role
        path = $fullPath
        bytes = [long]$file.Length
        sha256 = $digest
        media_type = if ($fullPath.EndsWith('.json', [System.StringComparison]::OrdinalIgnoreCase)) { 'application/json' } elseif ($fullPath.EndsWith('.md', [System.StringComparison]::OrdinalIgnoreCase)) { 'text/markdown' } elseif ($fullPath.EndsWith('.ps1', [System.StringComparison]::OrdinalIgnoreCase)) { 'text/plain' } elseif ($fullPath.EndsWith('.exe', [System.StringComparison]::OrdinalIgnoreCase)) { 'application/vnd.microsoft.portable-executable' } else { 'application/octet-stream' }
    }
}

$manifestFile = Get-Item -LiteralPath $ManifestPath
$manifest = Get-Content -LiteralPath $manifestFile.FullName -Raw | ConvertFrom-Json
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$artifacts = [System.Collections.Generic.List[object]]::new()
foreach ($entry in $manifest.files) {
    $candidate = if ([System.IO.Path]::IsPathRooted([string]$entry.path)) {
        [string]$entry.path
    } else {
        Join-Path $repoRoot ([string]$entry.path -replace '/', '\')
    }
    $current = Get-ArtifactEntry ([string]$entry.role) $candidate
    if ($current.sha256 -ne [string]$entry.sha256 -or $current.bytes -ne [long]$entry.bytes) {
        throw "Manifest integrity mismatch: $($entry.path)"
    }
    $artifacts.Add($current)
}
$artifacts.Add((Get-ArtifactEntry 'artifact_manifest' $manifestFile.FullName))

$stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ')
$suffix = [guid]::NewGuid().ToString('N').Substring(0, 8)
$runId = "local-agent-permissions-build-v01-$stamp-$suffix"
$runKey = "research:$runId"
$manifestHash = (Get-FileHash -LiteralPath $manifestFile.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
$artifactPlan = for ($index = 0; $index -lt $artifacts.Count; $index++) {
    $artifact = $artifacts[$index]
    $artifactId = "$runId-artifact-{0:D3}" -f ($index + 1)
    [pscustomobject]@{
        key = "research:$artifactId"
        title = [System.IO.Path]::GetFileName($artifact.path)
        path = $artifact.path
        role = $artifact.role
        bytes = $artifact.bytes
        sha256 = $artifact.sha256
        media_type = $artifact.media_type
    }
}
$plan = [pscustomobject]@{
    mode = if ($Apply) { 'APPLY' } else { 'DRY_RUN' }
    route = 'V02 Worker fallback; metadata only; client SHA-256 because build outputs are outside the V02 server hash root'
    run_key = $runKey
    authority_status = 'proposed'
    status = 'succeeded'
    evidence_manifest_sha256 = $manifestHash
    artifact_count = $artifactPlan.Count
    artifacts = @($artifactPlan)
}

if (-not $Apply) {
    $plan | ConvertTo-Json -Depth 8
    Write-Output 'DRY RUN ONLY: no Library calls or writes were made. Re-run with -Apply only from an authorized Worker environment.'
    exit 0
}

$token = [Environment]::GetEnvironmentVariable('KAMMI_V3_TOKEN', 'Process')
if ([string]::IsNullOrWhiteSpace($token)) { throw 'Apply requires KAMMI_V3_TOKEN in this process environment; token values are never accepted as script arguments.' }
if (-not (Test-Path -LiteralPath $McpExe -PathType Leaf)) { throw "MCP client executable not found: $McpExe" }

$start = [System.Diagnostics.ProcessStartInfo]::new()
$start.FileName = $McpExe
$start.UseShellExecute = $false
$start.CreateNoWindow = $true
$start.RedirectStandardInput = $true
$start.RedirectStandardOutput = $true
$start.EnvironmentVariables['KAMMI_V3_ADDR'] = $McpAddress
$start.EnvironmentVariables['KAMMI_V3_TOKEN'] = $token
$process = [System.Diagnostics.Process]::new()
$process.StartInfo = $start
if (-not $process.Start()) { throw 'Could not start the configured MCP client.' }
$start.EnvironmentVariables.Remove('KAMMI_V3_TOKEN') | Out-Null
$token = $null
$script:rpcId = 0

function Invoke-McpRpc([string]$Method, [hashtable]$Params) {
    if ($process.HasExited) { throw "MCP client exited with code $($process.ExitCode)." }
    $script:rpcId++
    $request = @{ jsonrpc = '2.0'; id = $script:rpcId; method = $Method; params = $Params } | ConvertTo-Json -Depth 30 -Compress
    $process.StandardInput.WriteLine($request)
    $process.StandardInput.Flush()
    $line = $process.StandardOutput.ReadLine()
    if ([string]::IsNullOrWhiteSpace($line)) { throw "MCP client closed during $Method." }
    $line | ConvertFrom-Json
}

function Invoke-McpTool([string]$Name, [hashtable]$Arguments) {
    $response = Invoke-McpRpc 'tools/call' @{ name = $Name; arguments = $Arguments }
    if ($response.error) { throw "$Name failed with a JSON-RPC error." }
    if ($response.result.isError -eq $true) { throw "$Name failed: $($response.result.content[0].text)" }
    $response.result.structuredContent
}

function Assert-KeyVacant([string]$Key) {
    $response = Invoke-McpRpc 'tools/call' @{ name = 'graph_get_node'; arguments = @{ key = $Key } }
    if ($response.error) { throw 'Could not verify that a proposed Library key is unused.' }
    if ($response.result.isError -eq $true) {
        $message = [string]$response.result.content[0].text
        if ($message -match '^NOT_FOUND:') { return }
        throw "Could not verify that proposed Library key is unused: $message"
    }
    throw "Refusing to overwrite existing Library key: $Key"
}

try {
    $init = Invoke-McpRpc 'initialize' @{
        protocolVersion = '2024-11-05'
        capabilities = @{}
        clientInfo = @{ name = 'local-agent-permissions-registration'; version = '1' }
    }
    if ($init.error -or -not $init.result) { throw 'MCP initialize failed.' }
    $process.StandardInput.WriteLine('{"jsonrpc":"2.0","method":"notifications/initialized"}')
    $process.StandardInput.Flush()

    Assert-KeyVacant $runKey
    foreach ($artifact in $artifactPlan) { Assert-KeyVacant $artifact.key }

    $run = Invoke-McpTool 'graph_upsert_node' @{
        namespace = 'research'
        id = $runId
        kind = 'experiment'
        title = 'Kammi local agent permissions build V01'
        summary = 'Isolated V03 local named-pipe identity and proposed-research write candidate. Scratch acceptance passed; full-text local reading, other-host identity qualification, separate-account denial and local-path crash/restart remain open. Not deployed.'
        tags = @('kammi-library', 'local-agent-permissions', 'development', 'metadata-only')
        evidence_sha256 = $manifestHash
        authority_status = 'proposed'
        source_uri = 'local://kammi/local-agent-permissions-build-v01'
        metadata = @{
            status = 'succeeded'
            retention_class = 'metadata_only'
            review = @{ kind = 'ai_only'; reviewers = @() }
            evidence_manifest_sha256 = $manifestHash
            artifact_count = $artifactPlan.Count
            limitations = @('full_text_local_search_not_implemented', 'other_host_identity_unqualified', 'different_account_and_remote_denial_not_exercised', 'local_cli_interruption_restart_unqualified', 'candidate_not_deployed')
        }
    }
    $createdRun = $run
    foreach ($artifact in $artifactPlan) {
        $artifactId = $artifact.key.Substring('research:'.Length)
        $created = Invoke-McpTool 'graph_upsert_node' @{
            namespace = 'research'
            id = $artifactId
            kind = 'artifact'
            title = $artifact.title
            summary = "Metadata-only build artifact ($($artifact.role)); bytes=$($artifact.bytes); sha256=$($artifact.sha256)."
            tags = @('kammi-library', 'local-agent-permissions', 'metadata-only')
            evidence_sha256 = $artifact.sha256
            authority_status = 'proposed'
            source_uri = ([System.Uri]::new($artifact.path)).AbsoluteUri
            metadata = @{
                retention_class = 'metadata_only'
                hash_source = 'client'
                bytes = $artifact.bytes
                sha256 = $artifact.sha256
                media_type = $artifact.media_type
                artifact_role = $artifact.role
            }
        }
        $null = Invoke-McpTool 'graph_link' @{
            source_key = $runKey
            target_key = $artifact.key
            kind = 'produced'
            weight = 1.0
            rationale = 'Metadata-only artifact registered by the local agent permissions build.'
        }
    }
    $runReadback = Invoke-McpTool 'graph_get_node' @{ key = $runKey }
    foreach ($artifact in $artifactPlan) { $null = Invoke-McpTool 'graph_get_node' @{ key = $artifact.key } }
    [pscustomobject]@{
        result = 'REGISTERED_METADATA_ONLY'
        run_key = $runKey
        evidence_manifest_sha256 = $manifestHash
        artifact_count = $artifactPlan.Count
        run_readback = $runReadback
        note = 'V02 graph writes are not transactional across all nodes and edges; any partial attempt is retained and must be recorded as such.'
    } | ConvertTo-Json -Depth 10
}
finally {
    $token = $null
    if ($null -ne $process) {
        try { $process.StandardInput.Close() } catch { }
        if (-not $process.WaitForExit(2000)) { $process.Kill($true); $process.WaitForExit(5000) | Out-Null }
        $process.Dispose()
    }
}
