#Requires -Version 5.1
#Requires -RunAsAdministrator
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$state = 'C:\ProgramData\KammiV3ReaderGateway-v01'
$config = Join-Path $state 'config\gateway-config.json'
$installed = 'C:\Program Files\KammiV3ReaderGateway-v01\kammi-v3-reader-gateway.exe'
$candidate = 'D:\cargo-targets\kammi-v3-reader-scoped-v01\release\kammi-v3-reader-gateway.exe'
$previousHash = '0025e444a8d59a20a27c45af27e6f2280600fe1491ad9d5d164d696652d4a599'
$candidateHash = '72548218a5d1d3a51cf7b9d8e80547807cba1d43a36b27490c9c3c490f51e744'
$taskArgs = @{ TaskName = 'KammiV3ReaderGateway-Live-V3Only-v01'; TaskPath = '\' }
$readerSid = (Get-LocalUser -Name KammiV3ReaderGateway).SID.Value
$desktopSid = (Get-LocalUser -Name shuga).SID.Value
$clientId = 'chatgpt-desktop-reader'
$key = 'research:phoenix-qps-revc-owner-closeout'
$evidence = '32455ad7ec495b05aff938c3009fb7f10c964971b37d5997e866cecdc147acfd'
$clientDir = Join-Path $state 'desktop-client'
$tokenPath = Join-Path $clientDir 'client.token'
$base = 'http://127.0.0.1:4194'
$utf8 = [Text.UTF8Encoding]::new($false)

function Get-Hash([string] $Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Wait-Listener([bool] $Running) {
    for ($attempt = 0; $attempt -lt 25; $attempt++) {
        $listeners = @(Get-NetTCPConnection -LocalPort 4194 -State Listen -ErrorAction SilentlyContinue)
        if (-not $Running -and $listeners.Count -eq 0) { return }
        if ($Running -and $listeners.Count -eq 1 -and $listeners[0].LocalAddress -eq '127.0.0.1') {
            try {
                $health = Invoke-RestMethod -Uri "$base/health" -TimeoutSec 2
                $proc = Get-CimInstance Win32_Process -Filter "ProcessId=$($listeners[0].OwningProcess)"
                $owner = Invoke-CimMethod -InputObject $proc -MethodName GetOwnerSid
                if ($health.status -ceq 'ok' -and $owner.ReturnValue -eq 0 -and
                    $owner.Sid -ceq $readerSid -and $proc.ExecutablePath -eq $installed) { return }
            } catch { }
        }
        Start-Sleep -Milliseconds 400
    }
    throw "Reader listener failed to reach the required state (running=$Running)."
}

function Invoke-Reader([string] $Method, [hashtable] $Params, [string] $Secret) {
    $req = @{
        Uri = "$base/mcp"; Method = 'Post'; ContentType = 'application/json'; TimeoutSec = 20
        Headers = @{ Accept = 'application/json, text/event-stream'; Authorization = "Bearer $Secret" }
        Body = @{ jsonrpc = '2.0'; id = 1; method = $Method; params = $Params } | ConvertTo-Json -Depth 10 -Compress
    }
    Invoke-RestMethod @req
}

function Assert-Plain([string] $Path) {
    for ($item = Get-Item -LiteralPath $Path -Force; $null -ne $item; ) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Unexpected reparse point: $($item.FullName)" }
        if ($item -is [IO.DirectoryInfo]) {
            $item = $item.Parent
        } elseif ($item -is [IO.FileInfo]) {
            $item = $item.Directory
        } else {
            throw "Expected a filesystem item for $Path."
        }
    }
}

function Copy-ExactFileAcl([string] $Source, [string] $Destination) {
    $expected = Get-Acl -LiteralPath $Source
    if (-not $expected.AreAccessRulesProtected) { throw "Expected a protected ACL: $Source" }
    $actual = Get-Acl -LiteralPath $Destination
    $sidType = [Security.Principal.SecurityIdentifier]
    $owner = $expected.GetOwner($sidType).Value
    if ($actual.GetOwner($sidType).Value -cne $owner) {
        & "$env:SystemRoot\System32\icacls.exe" $Destination /setowner "*$owner" | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Could not preserve the staged file owner: $Destination" }
        $actual = Get-Acl -LiteralPath $Destination
    }
    $sections = [Security.AccessControl.AccessControlSections]::Access
    if ($actual.GetGroup($sidType).Value -cne $expected.GetGroup($sidType).Value) {
        $sections = $sections -bor [Security.AccessControl.AccessControlSections]::Group
    }
    $actual.SetSecurityDescriptorSddlForm($expected.GetSecurityDescriptorSddlForm($sections), $sections)
    Set-Acl -LiteralPath $Destination -AclObject $actual
    if ((Get-Acl -LiteralPath $Destination).Sddl -cne $expected.Sddl) {
        throw "Staged security descriptor differs from the original: $Destination"
    }
}

$mutex = [Threading.Mutex]::new($false, 'Global\KammiV3DesktopQpsReaderEnableV01')
if (-not $mutex.WaitOne(0)) { $mutex.Dispose(); throw 'Another Reader activation is running.' }
$taskInterrupted = $false
$binaryChanged = $false
$configChanged = $false
$tokenCreated = $false
$dirCreated = $false
$secret = $null
try {
    foreach ($path in @($config, $installed, $candidate, (Join-Path $state 'review'))) { Assert-Plain $path }
    if ((Get-Hash $candidate) -cne $candidateHash -or (Get-Hash $installed) -cne $previousHash) {
        throw 'Predecessor or scoped candidate hash mismatch.'
    }
    if (Test-Path -LiteralPath $clientDir) { throw 'Desktop credential directory already exists. Inspect the prior activation.' }
    $task = Get-ScheduledTask @taskArgs
    if ($task.State -ne 'Running' -or @($task.Actions).Count -ne 1 -or $task.Actions[0].Execute -ne $installed -or
        $task.Principal.LogonType -ne 'S4U' -or $task.Principal.RunLevel -ne 'Limited') {
        throw 'The scheduled task does not match the existing dedicated Reader task.'
    }
    $xml = Export-ScheduledTask @taskArgs
    $binaryAcl = (Get-Acl -LiteralPath $installed).Sddl
    $configAcl = (Get-Acl -LiteralPath $config).Sddl
    Wait-Listener $true
    $current = Get-Content -LiteralPath $config -Raw | ConvertFrom-Json
    if ($current.bind -cne '127.0.0.1:4194' -or $current.kammid_addr -cne '127.0.0.1:4193' -or
        $current.v3_only -ne $true -or
        ($current.PSObject.Properties['v1_reader'] -and $null -ne $current.v1_reader) -or
        $current.PSObject.Properties['client_record_scopes'] -or
        @($current.clients).Count -ne 1 -or $current.clients[0].client_id -cne 'v3-only-local-operator') {
        throw 'The configuration is not the expected V3-only predecessor.'
    }
    $rev = [Guid]::NewGuid().ToString('n')
    $preserved = Join-Path $state "review\desktop-qps-v02-$rev"
    New-Item -ItemType Directory -Path $preserved | Out-Null
    $binStage = "$installed.scoped-v02-$rev"
    $cfgStage = "$config.scoped-v02-$rev"
    $binBackup = Join-Path $preserved 'reader-v11.exe'
    $cfgBackup = Join-Path $preserved 'gateway-v11.json'
    $random = New-Object byte[] 32
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($random) } finally { $rng.Dispose() }
    $secret = [BitConverter]::ToString($random).Replace('-', '').ToLowerInvariant()
    [Array]::Clear($random, 0, $random.Length)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $tokenHash = [BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($secret))).Replace('-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
    $current.clients = @($current.clients) + @([pscustomobject]@{client_id=$clientId; token_sha256=$tokenHash})
    $current | Add-Member -NotePropertyName client_record_scopes -NotePropertyValue @{ $clientId = @($key) }
    Copy-Item -LiteralPath $candidate -Destination $binStage
    [IO.File]::WriteAllText($cfgStage, ($current | ConvertTo-Json -Depth 12), $utf8)
    if ((Get-Hash $binStage) -cne $candidateHash) { throw 'Staged executable hash mismatch.' }
    Copy-ExactFileAcl $installed $binStage
    Copy-ExactFileAcl $config $cfgStage

    Stop-ScheduledTask @taskArgs
    $taskInterrupted = $true
    Wait-Listener $false
    [IO.File]::Replace($binStage, $installed, $binBackup)
    $binaryChanged = $true
    [IO.File]::Replace($cfgStage, $config, $cfgBackup)
    $configChanged = $true
    if ((Get-Acl -LiteralPath $installed).Sddl -cne $binaryAcl -or
        (Get-Acl -LiteralPath $config).Sddl -cne $configAcl) {
        throw 'The deployment changed an existing security descriptor.'
    }
    Start-ScheduledTask @taskArgs
    Wait-Listener $true
    if ((Export-ScheduledTask @taskArgs) -cne $xml) { throw 'Scheduled task XML changed.' }

    $list = Invoke-Reader 'tools/list' @{} $secret
    $tools = @($list.result.tools.name | Sort-Object)
    if (($tools -join ',') -cne 'get_experiment,read_artifact,search_library') { throw 'Scoped tool catalog mismatch.' }
    $lookup = Invoke-Reader 'tools/call' @{name='get_experiment'; arguments=@{key=$key}} $secret
    $node = $lookup.result.structuredContent.node
    if ($node.key -cne $key -or $node.namespace -cne 'research' -or
        ($node.evidence_sha256 -replace '^sha256:', '') -cne $evidence) { throw 'Live QPS evidence identity mismatch.' }
    $search = Invoke-Reader 'tools/call' @{name='search_library'; arguments=@{query='QPS'}} $secret
    if ($search.result.structuredContent.count -ne 1 -or $search.result.structuredContent.nodes[0].key -cne $key) {
        throw 'Scoped QPS search did not return exactly the approved record.'
    }
    $denied = Invoke-Reader 'tools/call' @{name='get_experiment'; arguments=@{key='research:out-of-scope-control-v01'}} $secret
    if ($denied.result.isError -ne $true) { throw 'Out-of-scope key did not fail.' }

    New-Item -ItemType Directory -Path $clientDir | Out-Null
    $dirCreated = $true
    $dirAcl = Get-Acl -LiteralPath $clientDir
    $dirAcl.SetSecurityDescriptorSddlForm("D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)(A;OICI;0x1200A9;;;$desktopSid)",
        [Security.AccessControl.AccessControlSections]::Access)
    Set-Acl -LiteralPath $clientDir -AclObject $dirAcl
    [IO.File]::WriteAllText($tokenPath, $secret, $utf8)
    $tokenCreated = $true
    [pscustomobject]@{
        status = 'LIVE_QPS_SCOPED_READER_READY'
        record_key = $key
        evidence_sha256 = $evidence
        installed_binary_sha256 = Get-Hash $installed
        same_task_xml = $true
        out_of_scope_denied = $true
        client_id = $clientId
        original_runtime = $preserved
        observed_utc = [DateTime]::UtcNow.ToString('o')
    } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $preserved 'activation-receipt.json') -Encoding UTF8
    Write-Output 'LIVE_QPS_SCOPED_READER_READY'
} catch {
    $failure = $_
    if ($tokenCreated) { Remove-Item -LiteralPath $tokenPath }
    if ($dirCreated) { Remove-Item -LiteralPath $clientDir }
    if ($taskInterrupted) {
        Stop-ScheduledTask @taskArgs -ErrorAction SilentlyContinue
        Wait-Listener $false
        foreach ($pair in @(@{ changed=$binaryChanged; path=$installed; backup=$binBackup; failed='reader-scoped-failed.exe' },
                @{ changed=$configChanged; path=$config; backup=$cfgBackup; failed='gateway-scoped-failed.json' })) {
            if ($pair.changed) {
                $restore = "$($pair.path).restore-$rev"
                Copy-Item -LiteralPath $pair.backup -Destination $restore
                Copy-ExactFileAcl $pair.backup $restore
                [IO.File]::Replace($restore, $pair.path, (Join-Path $preserved $pair.failed))
            }
        }
        Start-ScheduledTask @taskArgs
        Wait-Listener $true
    }
    throw $failure
} finally {
    $secret = $null
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}
