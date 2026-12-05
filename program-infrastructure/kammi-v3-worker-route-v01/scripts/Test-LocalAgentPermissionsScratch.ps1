param(
    [string]$KammidExe = 'D:\kammi-local-agent-target\debug\kammid.exe',
    [string]$AdapterExe = 'D:\kammi-local-agent-target\debug\kammi-local-mcp.exe',
    [string]$CliExe = 'D:\kammi-local-agent-target\debug\kammi.exe'
)

$ErrorActionPreference = 'Stop'

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}

function Start-RedirectedProcess([string]$Path, [string[]]$Arguments) {
    $start = [System.Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Path
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    foreach ($argument in $Arguments) { $start.ArgumentList.Add($argument) }
    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $start
    if (-not $process.Start()) { throw "Could not start $Path" }
    return $process
}

function Invoke-Rpc($Process, [string]$Method, [hashtable]$Params, [switch]$AllowRpcError) {
    if ($Process.HasExited) {
        $details = $Process.StandardError.ReadToEnd()
        throw "MCP adapter exited with code $($Process.ExitCode) before $Method; $details"
    }
    $script:rpcId++
    $request = @{
        jsonrpc = '2.0'
        id = $script:rpcId
        method = $Method
        params = $Params
    } | ConvertTo-Json -Depth 30 -Compress
    try {
        $Process.StandardInput.WriteLine($request)
        $Process.StandardInput.Flush()
    } catch {
        if ($Process.HasExited) {
            $details = $Process.StandardError.ReadToEnd()
            throw "MCP adapter exited with code $($Process.ExitCode) during $Method; $details"
        }
        throw
    }
    $responseTask = $Process.StandardOutput.ReadLineAsync()
    if (-not $responseTask.Wait([TimeSpan]::FromSeconds(20))) {
        throw "Timed out waiting for $Method response"
    }
    $response = $responseTask.Result | ConvertFrom-Json -AsHashtable
    if ($response.error -and -not $AllowRpcError) { throw "$Method failed: $($response.error.message)" }
    return $response
}

function Invoke-Tool($Process, [string]$Name, [hashtable]$Arguments) {
    return Invoke-Rpc $Process 'tools/call' @{ name = $Name; arguments = $Arguments }
}

function Stop-ProcessQuietly($Process) {
    if ($null -ne $Process -and -not $Process.HasExited) {
        $Process.Kill($true)
        $Process.WaitForExit(5000) | Out-Null
    }
    if ($null -ne $Process) { $Process.Dispose() }
}

function Invoke-KammiCli([string[]]$Arguments) {
    $start = [System.Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $CliExe
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    foreach ($argument in $Arguments) { $start.ArgumentList.Add($argument) }
    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $start
    if (-not $process.Start()) { throw "Could not start $CliExe" }
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    if (-not $process.WaitForExit(30000)) {
        $process.Kill($true)
        $process.WaitForExit(5000) | Out-Null
        $process.Dispose()
        throw "kammi CLI timed out: $($Arguments -join ' ')"
    }
    $stdout = $stdoutTask.Result
    $stderr = $stderrTask.Result
    $exitCode = $process.ExitCode
    $process.Dispose()
    if ($exitCode -ne 0) { throw "kammi CLI exited ${exitCode}: $stderr $stdout" }
    try { return $stdout | ConvertFrom-Json -AsHashtable }
    catch { throw "kammi CLI returned invalid JSON: $stdout`n$stderr" }
}

function Start-KammiCliProcess([string[]]$Arguments) {
    $start = [System.Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $CliExe
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    foreach ($argument in $Arguments) { $start.ArgumentList.Add($argument) }
    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $start
    if (-not $process.Start()) { throw "Could not start $CliExe" }
    return [pscustomobject]@{
        process = $process
        stdout = $process.StandardOutput.ReadToEndAsync()
        stderr = $process.StandardError.ReadToEndAsync()
    }
}

function Complete-KammiCliProcess($Running) {
    if (-not $Running.process.WaitForExit(30000)) {
        $Running.process.Kill($true)
        $Running.process.WaitForExit(5000) | Out-Null
        throw 'Concurrent kammi CLI smoke operation timed out.'
    }
    $stdout = $Running.stdout.Result
    $stderr = $Running.stderr.Result
    $exitCode = $Running.process.ExitCode
    $Running.process.Dispose()
    if ($exitCode -ne 0) { throw "Concurrent kammi CLI exited ${exitCode}: $stderr $stdout" }
    try { return $stdout | ConvertFrom-Json -AsHashtable }
    catch { throw "Concurrent kammi CLI returned invalid JSON: $stdout`n$stderr" }
}

foreach ($exe in @($KammidExe, $AdapterExe, $CliExe)) {
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Missing executable: $exe" }
}

$tag = [guid]::NewGuid().ToString('N').Substring(0, 12)
$tempRoot = [System.IO.Path]::GetFullPath($env:TEMP)
$scratchRoot = [System.IO.Path]::GetFullPath((Join-Path $tempRoot "kammi-local-agent-smoke-$tag"))
if (-not $scratchRoot.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Scratch path did not resolve inside the current user temporary directory.'
}
$dataDir = Join-Path $scratchRoot 'data'
$artifactDir = Join-Path $scratchRoot 'artifacts'
$null = New-Item -ItemType Directory -Path $artifactDir -Force
$pipeName = "\\.\pipe\kammi-v3-local-research-smoke-$tag"
$sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$server = $null
$clients = [System.Collections.Generic.List[System.Diagnostics.Process]]::new()
$script:rpcId = 0

try {
    $server = Start-RedirectedProcess $KammidExe @(
        '--data-dir', $dataDir,
        '--bind', '127.0.0.1:0',
        '--local-owner-sid', $sid,
        '--local-pipe-name', $pipeName,
        '--artifact-allowlist-dir', $artifactDir
    )

    Start-Sleep -Milliseconds 500
    if ($server.HasExited) { throw "Scratch daemon exited with code $($server.ExitCode)" }

    $firstClient = Start-RedirectedProcess $AdapterExe @('--pipe', $pipeName)
    $clients.Add($firstClient)
    $init = Invoke-Rpc $firstClient 'initialize' @{
        protocolVersion = '2025-03-26'
        capabilities = @{}
        clientInfo = @{ name = 'scratch-acceptance'; version = '1' }
    }
    Assert-True ($init.result.serverInfo.name -eq 'kammi-v3') 'Unexpected MCP server identity.'
    $firstWhoami = Invoke-Tool $firstClient 'connector_whoami' @{}
    $whoamiResults = @($firstWhoami.result.structuredContent)

    # Keep the first session open while establishing a second independent MCP client.
    $secondClient = Start-RedirectedProcess $AdapterExe @('--pipe', $pipeName)
    $clients.Add($secondClient)
    $secondInit = Invoke-Rpc $secondClient 'initialize' @{
        protocolVersion = '2025-03-26'
        capabilities = @{}
        clientInfo = @{ name = 'scratch-acceptance-2'; version = '1' }
    }
    Assert-True ($secondInit.result.serverInfo.name -eq 'kammi-v3') 'Second concurrent connection failed.'
    $secondWhoami = Invoke-Tool $secondClient 'connector_whoami' @{}
    $whoamiResults += $secondWhoami.result.structuredContent
    Assert-True ($whoamiResults[0].agent_id -eq 'local-owner') 'Wrong authenticated local principal.'
    Assert-True ($whoamiResults[0].connection_id -ne $whoamiResults[1].connection_id) 'Connections must receive distinct IDs.'
    Assert-True ($whoamiResults[0].installation_id -match '^[0-9a-f]{32}$') 'Daemon did not return a stable installation fingerprint.'
    Assert-True ($whoamiResults[0].installation_id -eq $whoamiResults[1].installation_id) 'Connections reported different installation fingerprints.'

    # Exercise the documented shared-host entry point, not only the raw adapter binary.
    $sharedHost = Start-RedirectedProcess $CliExe @('library', 'mcp', '--pipe', $pipeName)
    $clients.Add($sharedHost)
    $hostInit = Invoke-Rpc $sharedHost 'initialize' @{
        protocolVersion = '2025-03-26'
        capabilities = @{}
        clientInfo = @{ name = 'kammi-command-smoke'; version = '1' }
    }
    Assert-True ($hostInit.result.serverInfo.name -eq 'kammi-v3') 'Shared command MCP entry did not initialize.'
    $script:rpcId++
    $notification = @{ jsonrpc = '2.0'; method = 'notifications/initialized' } | ConvertTo-Json -Depth 10 -Compress
    $sharedHost.StandardInput.WriteLine($notification)
    $sharedHost.StandardInput.Flush()
    $hostWhoami = Invoke-Tool $sharedHost 'connector_whoami' @{}
    Assert-True ($hostWhoami.result.structuredContent.agent_id -eq 'local-owner') 'Shared command MCP identity was not daemon-authenticated.'
    Assert-True ($hostWhoami.result.structuredContent.installation_id -eq $whoamiResults[0].installation_id) 'Shared command MCP used a different installation identity.'
    Stop-ProcessQuietly $sharedHost
    $clients.Remove($sharedHost) | Out-Null

    $list = Invoke-Rpc $clients[0] 'tools/list' @{}
    $toolNames = @($list.result.tools | ForEach-Object { $_.name })
    foreach ($mustExist in @('connector_whoami', 'research_register_run', 'research_register_artifact', 'research_get_owned_run')) {
        Assert-True ($toolNames -contains $mustExist) "Missing local tool: $mustExist"
    }
    foreach ($mustNotExist in @('graph_upsert_node', 'graph_supersede', 'custody_promote_claim', 'research_register_external_artifact')) {
        Assert-True ($toolNames -notcontains $mustNotExist) "Restricted tool was exposed: $mustNotExist"
    }

    $denied = Invoke-Rpc $clients[0] 'tools/call' @{
        name = 'graph_upsert_node'
        arguments = @{}
    } -AllowRpcError
    Assert-True ($denied.error.code -eq -32003) 'Generic graph write was not denied.'
    Assert-True ($denied.error.message -like '*ACCESS_DENIED*') 'Generic graph denial used an unexpected error.'
    $custodyDenied = Invoke-Rpc $clients[0] 'tools/call' @{
        name = 'custody_promote_claim'
        arguments = @{}
    } -AllowRpcError
    Assert-True ($custodyDenied.error.code -eq -32003) 'Custody operation was not denied.'
    Assert-True ($custodyDenied.error.message -like '*ACCESS_DENIED*') 'Custody denial used an unexpected error.'

    $slug = "pipe-$tag"
    $runArgs = @{
        campaign = 'local-permissions-smoke'
        run_slug = $slug
        title = 'Synthetic local permissions acceptance'
        summary = 'Synthetic-only smoke test; no research content.'
        status = 'succeeded'
        config_sha256 = @{}
        source_sha256 = @{}
        review = @{ kind = 'ai_only'; reviewers = @() }
        provenance = @{ test = 'synthetic_local_pipe' }
        tags = @('synthetic', 'local-permissions-smoke')
        request_id = "smoke-request-$tag"
    }
    $created = Invoke-Tool $clients[0] 'research_register_run' $runArgs
    $run = $created.result.structuredContent
    $runKey = $run.run.key
    Assert-True ($runKey -like "research:run:local-permissions-smoke:${slug}:a001") 'Unexpected first attempt key.'
    Assert-True ($run.write_receipt.durable -eq $true) 'Run write did not return a durable receipt.'
    $registeredBy = $run.run.metadata.provenance.registered_by
    Assert-True ($registeredBy.principal -eq 'local-owner') 'Run lacks daemon-stamped registrar.'
    Assert-True ($registeredBy.connection_id -eq $whoamiResults[0].connection_id) 'Run and connection identities do not match.'
    Assert-True ($registeredBy.process_chain.Count -ge 1) 'Run lacks observed process evidence.'
    Assert-True ($registeredBy.confidence -in @('low_name_only', 'inferred_name_only', 'unresolved')) 'Unexpected attribution confidence.'
    $replay = Invoke-Tool $clients[0] 'research_register_run' $runArgs
    Assert-True ($replay.result.structuredContent.run.key -eq $runKey) 'Identical request did not replay its original run.'
    Assert-True ($replay.result.structuredContent.write_receipt.durable -eq $true) 'Idempotent replay did not return a durable receipt.'
    $changedRequest = $runArgs.Clone()
    $changedRequest.summary = 'Changed content under the same request id.'
    $conflict = Invoke-Tool $clients[0] 'research_register_run' $changedRequest
    Assert-True ($conflict.result.isError -eq $true) 'Changed content under the same request id was not rejected.'
    Assert-True ($conflict.result.structuredContent.code -eq 'CONFLICT') 'Changed request did not use the conflict result.'

    $artifactPath = Join-Path $artifactDir 'synthetic-receipt.json'
    $artifactBytes = [Text.Encoding]::UTF8.GetBytes('{"synthetic":true,"payload":"no research data"}')
    [IO.File]::WriteAllBytes($artifactPath, $artifactBytes)
    $artifactHash = (Get-FileHash -LiteralPath $artifactPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $artifact = Invoke-Tool $clients[0] 'research_register_artifact' @{
        run_key = $runKey
        path = $artifactPath
        artifact_class = 'receipt'
        media_type = 'application/json'
        retention_class = 'metadata_only'
        label = 'Synthetic scratch receipt'
    }
    $artifactResult = $artifact.result.structuredContent
    Assert-True ($artifactResult.sha256 -eq $artifactHash) 'Server artifact digest did not match source bytes.'
    Assert-True ($artifactResult.write_receipt.durable -eq $true) 'Artifact write did not return a durable receipt.'

    $readback = Invoke-Tool $clients[1] 'research_get_owned_run' @{ run_key = $runKey }
    $view = $readback.result.structuredContent
    Assert-True ($view.run.key -eq $runKey) 'Owned readback returned the wrong run.'
    Assert-True (@($view.artifacts | ForEach-Object { $_.sha256 }) -contains $artifactHash) 'Artifact was not linked in readback.'

    $retryArgs = $runArgs.Clone()
    $retryArgs.status = 'failed'
    $retryArgs.retry_of = $runKey
    $retryArgs.request_id = "smoke-retry-$tag"
    $retry = Invoke-Tool $clients[1] 'research_register_run' $retryArgs
    $retryKey = $retry.result.structuredContent.run.key
    Assert-True ($retryKey -like "research:run:local-permissions-smoke:${slug}:a002") 'Retry did not create a distinct attempt.'
    Assert-True ($retry.result.structuredContent.write_receipt.durable -eq $true) 'Retry receipt was not durable.'

    # Exercise the owner-facing executable using only this ephemeral scratch daemon/store.
    $cliIdentity = Invoke-KammiCli @('library', 'whoami', '--pipe', $pipeName)
    Assert-True ($cliIdentity.agent_id -eq 'local-owner') 'CLI identity command returned the wrong principal.'
    Assert-True ($cliIdentity.installation_id -eq $whoamiResults[0].installation_id) 'CLI and MCP did not share the daemon installation fingerprint.'
    $cliArtifactPath = Join-Path $artifactDir 'cli-synthetic-receipt.json'
    [IO.File]::WriteAllText($cliArtifactPath, '{"synthetic":true,"route":"kammi-cli"}', [Text.UTF8Encoding]::new($false))
    $cliManifestPath = Join-Path $scratchRoot 'cli-manifest.json'
    $cliManifest = @{
        campaign = 'local-permissions-smoke'
        run_slug = "cli-$tag"
        title = 'Synthetic CLI registration test'
        summary = 'Synthetic-only CLI acceptance; no research content.'
        status = 'succeeded'
        review = @{ kind = 'ai_only'; reviewers = @() }
        provenance = @{ test = 'local_cli_smoke' }
        tags = @('synthetic', 'local-cli-smoke')
        artifacts = @(@{
            path = $cliArtifactPath
            artifact_class = 'receipt'
            media_type = 'application/json'
            label = 'Synthetic CLI receipt'
        })
    }
    $manifestJson = $cliManifest | ConvertTo-Json -Depth 12
    [IO.File]::WriteAllText($cliManifestPath, $manifestJson, [Text.UTF8Encoding]::new($false))
    $cliRegistered = Invoke-KammiCli @('library', 'register', '--manifest', $cliManifestPath, '--pipe', $pipeName)
    $cliRunKey = $cliRegistered.run_key
    Assert-True ($cliRunKey -like "research:run:local-permissions-smoke:cli-${tag}:a001") "CLI registration returned an unexpected attempt key: $cliRunKey"
    Assert-True ($cliRegistered.durable -eq $true) 'CLI registration did not return a durable receipt.'
    Assert-True ($cliRegistered.readback.artifacts.Count -eq 1) 'CLI readback omitted its registered artifact.'
    $cliReplay = Invoke-KammiCli @('library', 'register', '--manifest', $cliManifestPath, '--pipe', $pipeName)
    Assert-True ($cliReplay.run_key -eq $cliRunKey) 'CLI request sidecar did not replay the same attempt.'
    Assert-True ($cliReplay.request_id -eq $cliRegistered.request_id) 'CLI request ID changed during replay.'
    $cliRetry = Invoke-KammiCli @('library', 'register', '--manifest', $cliManifestPath, '--new-attempt', '--pipe', $pipeName)
    Assert-True ($cliRetry.run_key -like "research:run:local-permissions-smoke:cli-${tag}:a002") 'CLI new-attempt did not allocate a distinct run.'
    Assert-True ($cliRetry.readback.retry_of -contains $cliRunKey) 'CLI retry did not preserve its predecessor link.'
    $cliReceipt = Invoke-KammiCli @('library', 'receipt', $cliRetry.run_key, '--pipe', $pipeName)
    Assert-True ($cliReceipt.run.key -eq $cliRetry.run_key) 'CLI receipt lookup returned the wrong run.'
    $cliSearch = Invoke-KammiCli @('library', 'search', 'Synthetic CLI registration test', '--pipe', $pipeName, '--limit', '5')
    Assert-True ($cliSearch.search_scope -eq 'research_record_metadata_only') 'CLI search did not report its metadata-only scope.'
    Assert-True (@($cliSearch.result.nodes | ForEach-Object { $_.key }) -contains $cliRetry.run_key) 'CLI metadata search did not find the new attempt.'
    $cliSidecar = Get-Content -LiteralPath "$cliManifestPath.kammi-request.json" -Raw | ConvertFrom-Json -AsHashtable
    Assert-True ($cliSidecar.attempts.Count -eq 2) 'CLI request sidecar did not preserve both attempts.'

    $concurrentManifestPath = Join-Path $scratchRoot 'cli-concurrent-manifest.json'
    $concurrentManifest = @{
        campaign = 'local-permissions-smoke'
        run_slug = "cli-concurrent-${tag}"
        title = 'Concurrent synthetic CLI request'
        summary = 'Two identical clients; expected one durable attempt.'
        status = 'succeeded'
        review = @{ kind = 'ai_only'; reviewers = @() }
        provenance = @{ test = 'local_cli_concurrent_smoke' }
        tags = @('synthetic', 'local-cli-smoke')
    }
    [IO.File]::WriteAllText(
        $concurrentManifestPath,
        ($concurrentManifest | ConvertTo-Json -Depth 12),
        [Text.UTF8Encoding]::new($false)
    )
    $concurrentArgs = @('library', 'register', '--manifest', $concurrentManifestPath, '--pipe', $pipeName)
    $concurrentOne = Start-KammiCliProcess $concurrentArgs
    $concurrentTwo = Start-KammiCliProcess $concurrentArgs
    $concurrentResultOne = Complete-KammiCliProcess $concurrentOne
    $concurrentResultTwo = Complete-KammiCliProcess $concurrentTwo
    Assert-True ($concurrentResultOne.run_key -eq $concurrentResultTwo.run_key) 'Concurrent identical CLI submissions created duplicate attempts.'
    Assert-True ($concurrentResultOne.request_id -eq $concurrentResultTwo.request_id) 'Concurrent clients received different request IDs.'
    $concurrentSidecar = Get-Content -LiteralPath "$concurrentManifestPath.kammi-request.json" -Raw | ConvertFrom-Json -AsHashtable
    Assert-True ($concurrentSidecar.attempts.Count -eq 1) 'Concurrent identical requests added duplicate sidecar attempts.'

    [pscustomobject]@{
        result = 'PASS'
        scratch_only = $true
        principal = $whoamiResults[0].agent_id
        connection_ids_distinct = $true
        installation_id_stable = $true
        observed_app = $registeredBy.observed_app
        attribution_basis = $registeredBy.attribution_basis
        attribution_confidence = $registeredBy.confidence
        run_key = $runKey
        run_receipt_durable = $run.write_receipt.durable
        artifact_sha256 = $artifactHash
        artifact_receipt_durable = $artifactResult.write_receipt.durable
        readback_verified = $true
        retry_key = $retryKey
        idempotent_replay_and_content_conflict_verified = $true
        generic_and_custody_writes_denied = $true
        cli_identity = $cliIdentity.agent_id
        cli_run_key = $cliRunKey
        cli_retry_key = $cliRetry.run_key
        cli_receipt_readback = $true
        cli_metadata_search = $true
        cli_idempotent_replay = $true
        concurrent_cli_idempotency = $true
    } | ConvertTo-Json -Depth 8
}
catch {
    if ($null -ne $server -and -not $server.HasExited) {
        $server.Kill($true)
        $server.WaitForExit(5000) | Out-Null
    }
    if ($null -ne $server) {
        $diagnostics = $server.StandardError.ReadToEnd()
        if (-not [string]::IsNullOrWhiteSpace($diagnostics)) {
            Write-Host "Scratch daemon diagnostics:`n$diagnostics"
        }
    }
    throw
}
finally {
    foreach ($client in $clients) { Stop-ProcessQuietly $client }
    Stop-ProcessQuietly $server
    if (Test-Path -LiteralPath $scratchRoot) {
        $resolvedScratch = [System.IO.Path]::GetFullPath($scratchRoot)
        if (-not $resolvedScratch.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Refusing to remove a scratch directory outside the current user temp directory.'
        }
        Remove-Item -LiteralPath $resolvedScratch -Recurse -Force
    }
}
