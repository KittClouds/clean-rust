#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param([switch]$CheckOnly)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$taskName = 'KammiV3LocalGraphDaemon'
$runnerPath = 'C:\ProgramData\KammiV3\Run-KammiV3.ps1'
$installed = 'C:\Program Files\KammiV3\local-agent-v03'
$root = 'C:\code land\clean-rust\experiments'
$oldRoot = 'D:\kammi-v3-evidence-allowlist'
$healthUri = 'http://127.0.0.1:4193/health'

function Get-Listener {
    Get-NetTCPConnection -LocalAddress 127.0.0.1 -LocalPort 4193 -State Listen -ErrorAction SilentlyContinue
}

function Wait-Library {
    $deadline = [DateTime]::UtcNow.AddSeconds(45)
    do {
        try {
            $health = Invoke-RestMethod -Uri $healthUri -TimeoutSec 2
            if ($health.status -eq 'ok' -and $health.version -eq '0.3.0') { return $health }
        } catch {}
        Start-Sleep -Milliseconds 300
    } while ([DateTime]::UtcNow -lt $deadline)
    throw 'V03 Library did not pass its health check.'
}

function Stop-VerifiedLibrary {
    $listener = @(Get-Listener)
    if ($listener.Count -gt 1) { throw 'Unexpected multiple Library listeners.' }
    $priorPid = if ($listener.Count) { $listener[0].OwningProcess } else { 0 }
    if ($priorPid) {
        $process = Get-CimInstance Win32_Process -Filter "ProcessId=$priorPid"
        if ($process.ExecutablePath -ine (Join-Path $installed 'kammid.exe')) {
            throw 'Port 4193 belongs to an unexpected process.'
        }
    }
    if ((Get-ScheduledTask -TaskName $taskName).State -eq 'Running') {
        Stop-ScheduledTask -TaskName $taskName
    }
    $deadline = [DateTime]::UtcNow.AddSeconds(15)
    do {
        $remaining = @(Get-Listener)
        if ($remaining.Count -eq 0) { return }
        if ($remaining.Count -ne 1 -or $remaining[0].OwningProcess -ne $priorPid) {
            throw 'Another process took over port 4193.'
        }
        Start-Sleep -Milliseconds 300
    } while ([DateTime]::UtcNow -lt $deadline)
    Stop-Process -Id $priorPid -ErrorAction Stop
    Wait-Process -Id $priorPid -Timeout 10 -ErrorAction SilentlyContinue
    if (@(Get-Listener).Count) { throw 'Port 4193 remained occupied.' }
}

function Assert-GraphCheckpoint($Before, $After) {
    # KammiGraphStore::open reconstructs its process-local revision from the node count.
    $oldGraph = $Before.graph
    $newGraph = $After.graph
    if ($oldGraph.identity_sha256 -cnotmatch '^[0-9a-f]{64}$' -or
        $newGraph.identity_sha256 -cne $oldGraph.identity_sha256 -or
        $newGraph.node_count -ne $oldGraph.node_count -or
        $newGraph.active_node_count -ne $oldGraph.active_node_count -or
        $newGraph.edge_count -ne $oldGraph.edge_count) {
        throw 'Graph contents or counts changed during the restart.'
    }
}

function Test-OwnerPipe {
    $identity = (& (Join-Path $installed 'kammi.exe') library whoami | Out-String) | ConvertFrom-Json
    if ($LASTEXITCODE -ne 0 -or -not $identity.authenticated -or $identity.agent_id -ne 'local-owner') {
        throw 'Local owner identity did not pass after the restart.'
    }
}

function Test-ExperimentsHash {
    $probe = Join-Path $root ("kammi-local-root-probe-" + [guid]::NewGuid().ToString('N') + '.json')
    $client = [Diagnostics.Process]::new()
    $client.StartInfo.FileName = Join-Path $installed 'kammi.exe'
    $client.StartInfo.Arguments = 'library mcp'
    $client.StartInfo.UseShellExecute = $false
    $client.StartInfo.CreateNoWindow = $true
    $client.StartInfo.RedirectStandardInput = $true
    $client.StartInfo.RedirectStandardOutput = $true
    $started = $false
    try {
        [IO.File]::WriteAllText($probe, '{"synthetic":true}', [Text.UTF8Encoding]::new($false))
        $expected = (Get-FileHash -LiteralPath $probe).Hash
        $started = $client.Start()
        if (-not $started) { throw 'Could not start the local Library client.' }
        $messages = @(
            @{ jsonrpc = '2.0'; id = 1; method = 'initialize'; params = @{
                    protocolVersion = '2025-03-26'; capabilities = @{}; clientInfo = @{ name = 'experiments-root-probe'; version = '1' }
                } },
            @{ jsonrpc = '2.0'; method = 'notifications/initialized' },
            @{ jsonrpc = '2.0'; id = 2; method = 'tools/call'; params = @{
                    name = 'research_hash_artifact'; arguments = @{ path = $probe }
                } }
        )
        foreach ($message in $messages) {
            $client.StandardInput.WriteLine(($message | ConvertTo-Json -Depth 8 -Compress))
            $client.StandardInput.Flush()
            if (-not $message.ContainsKey('id')) { continue }
            $read = $client.StandardOutput.ReadLineAsync()
            if (-not $read.Wait(15000) -or -not $read.Result) { throw 'The local Library probe did not answer.' }
            $reply = $read.Result | ConvertFrom-Json
            if ($reply.id -ne $message.id -or -not $reply.PSObject.Properties['result']) {
                throw 'The local Library rejected the experiments path probe.'
            }
        }
        if ($reply.result.structuredContent.sha256 -ine $expected) {
            throw 'The server hash of the experiments path did not match.'
        }
    } finally {
        if ($started -and -not $client.HasExited) {
            $client.StandardInput.Close()
            if (-not $client.WaitForExit(3000)) { $client.Kill() }
        }
        $client.Dispose()
        if (Test-Path -LiteralPath $probe) { Remove-Item -LiteralPath $probe }
    }
}

$task = Get-ScheduledTask -TaskName $taskName
if ($task.State -ne 'Running' -or @($task.Actions).Count -ne 1 -or
    $task.Actions[0].Arguments -notlike "*-File ""$runnerPath""*") {
    throw 'The installed V04 Library task is not in the expected running state.'
}
foreach ($dir in @($root, $oldRoot)) {
    $item = Get-Item -LiteralPath $dir
    if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Expected a regular directory at $dir"
    }
}
$before = Wait-Library
Test-OwnerPipe
$runner = [IO.File]::ReadAllText($runnerPath)
$tokens = $null
$parseErrors = $null
$ast = [Management.Automation.Language.Parser]::ParseInput($runner, [ref]$tokens, [ref]$parseErrors)
$commands = @($ast.FindAll({
    param($node)
    $node -is [Management.Automation.Language.CommandAst] -and
    $node.GetCommandName() -ieq 'C:\Program Files\KammiV3\local-agent-v03\kammid.exe'
}, $true))
if ($parseErrors.Count -or $commands.Count -ne 1) { throw 'The installed runner command was not recognized.' }
$elements = @($commands[0].CommandElements)
$roots = @(
    for ($i = 1; $i -lt $elements.Count - 1; $i++) {
        if ($elements[$i].Extent.Text -eq '--artifact-allowlist-dir') { $elements[$i+1].Value }
    }
)
if ($roots -contains $root -and $roots -contains $oldRoot) {
    Test-ExperimentsHash
    [pscustomobject]@{ status = 'already_configured'; graph_revision = $before.graph.revision; root = $root; server_hash_matches = $true }
    return
}
if ($roots.Count -ne 1 -or $roots[0] -ine $oldRoot) { throw 'The installed artifact roots differ from the reviewed configuration.' }
$require = @($elements | Where-Object { $_.Extent.Text -eq '--require-auth' })
if ($require.Count -ne 1) { throw 'Expected exactly one authentication argument.' }
$candidate = $runner.Insert($require[0].Extent.StartOffset, "--artifact-allowlist-dir '$root' ")
$null = [Management.Automation.Language.Parser]::ParseInput($candidate, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw 'The proposed runner did not parse.' }
if ($CheckOnly) {
    [pscustomobject]@{ status = 'ready'; graph_revision = $before.graph.revision; root = $root }
    return
}

$tag = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
$backup = "$runnerPath.before-experiments-$tag"
$temporary = "$runnerPath.experiments-$tag.tmp"
$oldHash = (Get-FileHash -LiteralPath $runnerPath).Hash
[IO.File]::WriteAllText($temporary, $candidate, [Text.UTF8Encoding]::new($false))
Set-Acl -LiteralPath $temporary -AclObject (Get-Acl -LiteralPath $runnerPath)
$changed = $false
try {
    Write-Host 'Restarting the Library to add the experiments folder.'
    Stop-VerifiedLibrary
    if ((Get-FileHash -LiteralPath $runnerPath).Hash -cne $oldHash) { throw 'The installed runner changed during preparation.' }
    [IO.File]::Replace($temporary, $runnerPath, $backup)
    $changed = $true
    Start-ScheduledTask -TaskName $taskName
    $after = Wait-Library
    Assert-GraphCheckpoint $before $after
    Test-OwnerPipe
    Test-ExperimentsHash
    [pscustomobject]@{
        status = 'deployed'
        previous_graph_revision = $before.graph.revision
        graph_revision = $after.graph.revision
        graph_identity_sha256 = $after.graph.identity_sha256
        root = $root
        server_hash_matches = $true
        runner_backup = $backup
    }
} catch {
    $failure = $_
    if ($changed) {
        Stop-VerifiedLibrary
        [IO.File]::Replace($backup, $runnerPath, "$runnerPath.failed-experiments-$tag")
    }
    if ((Get-ScheduledTask -TaskName $taskName).State -ne 'Running') {
        Start-ScheduledTask -TaskName $taskName
    }
    $null = Wait-Library
    throw $failure
}
