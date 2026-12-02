#Requires -Version 5.1
#Requires -RunAsAdministrator
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = 'C:\ProgramData\Kammi-Library-CustodyIntegration-v05'
$runtimeRoot = 'C:\ProgramData\Kammi-Library-Custody-v03'
$liveRoot = Join-Path $root 'live-v01'
$review = Join-Path $root 'review'
$store = Join-Path $liveRoot 'fixture-store'
$tokenPath = Join-Path $liveRoot 'master.secret'
$monitor = Join-Path $liveRoot 'Invoke-KammiProtectedMonitor-v03.ps1'
$health = Join-Path $review 'live-health-v01.json'
$writerPath = Join-Path $runtimeRoot 'runtime\bin\kammi-ledgerd.exe'
$protectedLauncher = Join-Path $runtimeRoot 'Start-ProtectedWriter-v01.ps1'
$launcher = Join-Path $liveRoot 'Start-SyntheticCustodyWriter-v05.ps1'
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$port = 18771
$writerHash = '407129CB327E4776F1A0D7F66F0F9774B243F17796E6422C26A7C848188451FC'
$monitorHash = '7260B2054B1E639852291D20310989D9AF9BEC3257CF7765EBECB26A439267D8'
$actorToken = 'kammi-integration-v05-synthetic-scoped-actor'
$systemSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$adminSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$readerSid = [Security.Principal.WindowsIdentity]::GetCurrent().User
$taskStem = 'Kammi-CustodyIntegration-v05'
$registered = [Collections.Generic.List[string]]::new()
$fixturePid = 0
$fixtureToken = $null

function Private-Directory([string]$Path, [bool]$ReviewReadable = $false) {
    if (Test-Path -LiteralPath $Path) { throw 'FIXTURE_DESTINATION_EXISTS' }
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($adminSid)
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($sid in $adminSid, $systemSid) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $sid, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    }
    if ($ReviewReadable) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $readerSid, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    }
    $null = [IO.Directory]::CreateDirectory($Path, $acl)
}

function Write-New([string]$Path, [string]$Text) {
    $data = [Text.Encoding]::UTF8.GetBytes($Text)
    $s = [IO.File]::Open($Path, 'CreateNew', 'Write', 'None')
    try { $s.Write($data, 0, $data.Length); $s.Flush($true) }
    finally { $s.Dispose() }
}

function Fixture-Token {
    $bytes = [byte[]]::new(32)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes); [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant() }
    finally { $rng.Dispose(); [Array]::Clear($bytes, 0, $bytes.Length) }
}

function Start-SystemTask([string]$Suffix, [string]$Command) {
    $name = "$taskStem-$Suffix"
    if (Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue) { throw 'FIXTURE_TASK_EXISTS' }
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($Command))
    $action = New-ScheduledTaskAction -Execute $ps -Argument ('-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -EncodedCommand ' + $encoded) -WorkingDirectory $liveRoot
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::FromMinutes(6)) -MultipleInstances IgnoreNew
    $null = Register-ScheduledTask -TaskName $name -Action $action -Principal $principal -Settings $settings
    $registered.Add($name)
    Start-ScheduledTask -TaskName $name
}

function Wait-Path([string]$Path, [int]$Seconds) {
    $until = [DateTime]::UtcNow.AddSeconds($Seconds)
    while ([DateTime]::UtcNow -lt $until) {
        if (Test-Path -LiteralPath $Path -PathType Leaf) { return }
        Start-Sleep -Milliseconds 300
    }
    throw 'FIXTURE_RECEIPT_TIMEOUT'
}

function Invoke-FixtureRequest([string]$Token, [string]$Route, $Body = $null) {
    if ($Route -cnotmatch '^/v1/(?:[a-z0-9:-]+/)*[a-z0-9:-]+$') { throw 'FIXTURE_ROUTE_INVALID' }
    $socket = [Net.Sockets.TcpClient]::new([Net.Sockets.AddressFamily]::InterNetwork)
    try {
        if (!$socket.ConnectAsync([Net.IPAddress]::Loopback, $port).Wait(2000)) { throw 'FIXTURE_CONNECT_TIMEOUT' }
        $peerPid = Assert-ConnectedWriter $socket
        $report.last_fixture_route = $Route -replace 'sha256:[0-9a-f]{64}', 'sha256:fixture'
        $payload = if ($null -eq $Body) { '' } else { $Body | ConvertTo-Json -Compress -Depth 10 }
        $verb = if ($null -eq $Body) { 'GET' } else { 'POST' }
        $count = [Text.Encoding]::UTF8.GetByteCount($payload)
        $lines = @("$verb $Route HTTP/1.0", "Host: 127.0.0.1:$port", "Authorization: Bearer $Token",
            'Content-Type: application/json', "Content-Length: $count", 'Connection: close', '', '')
        $data = [Text.Encoding]::UTF8.GetBytes(($lines -join [Environment]::NewLine) + $payload)
        $stream = $socket.GetStream()
        $stream.ReadTimeout = 5000
        $stream.WriteTimeout = 5000
        try { $stream.Write($data, 0, $data.Length) }
        finally { [Array]::Clear($data, 0, $data.Length) }
        $answer = Read-BoundedStatus $stream
        if ($Route -eq '/v1/status' -and $answer.writer.pid -ne $peerPid) { throw 'FIXTURE_WRITER_PID_MISMATCH' }
        $answer
    } finally { $socket.Dispose() }
}

function Start-FixtureWriter([string]$Suffix, [string]$TokenFile) {
    if (Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue) { throw 'FIXTURE_PORT_OCCUPIED' }
    $config = Join-Path $liveRoot ("writer-$Suffix.json")
    Write-New $config ((@{port=$port; store=$store; token_file=$TokenFile; acceptance_fixture=($Suffix -eq 'first'); log_prefix="custody-integration-v05-$Suffix"} | ConvertTo-Json -Compress))
    Start-SystemTask "Writer-$Suffix" "& '$launcher' -ConfigPath '$config'"
}

function Wait-Status([string]$Token) {
    $until = [DateTime]::UtcNow.AddSeconds(55)
    do {
        try { return Invoke-FixtureRequest $Token '/v1/status' }
        catch { Start-Sleep -Milliseconds 400 }
    } while ([DateTime]::UtcNow -lt $until)
    throw 'FIXTURE_WRITER_STATUS_TIMEOUT'
}

function Stop-FixtureWriter([int]$ExpectedPid) {
    $owner = @(Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue)
    if ($owner.Count -eq 0) { return }
    $process = Get-CimInstance Win32_Process -Filter "ProcessId = $ExpectedPid"
    if ($owner.Count -ne 1 -or $owner[0].OwningProcess -ne $ExpectedPid -or
        $process.ExecutablePath -ne $writerPath -or
        (Invoke-CimMethod -InputObject $process -MethodName GetOwnerSid).Sid -ne $systemSid.Value) {
        throw 'FIXTURE_STOP_IDENTITY_MISMATCH'
    }
    $null = & (Join-Path $env:SystemRoot 'System32\taskkill.exe') /F /T /PID $ExpectedPid
    if ($LASTEXITCODE -ne 0) { throw 'FIXTURE_STOP_FAILED' }
    $until = [DateTime]::UtcNow.AddSeconds(10)
    do {
        $listener = @(Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue)
        if ($listener.Count -eq 0 -and !(Get-Process -Id $ExpectedPid -ErrorAction SilentlyContinue)) { return }
        Start-Sleep -Milliseconds 250
    } while ([DateTime]::UtcNow -lt $until)
    throw 'FIXTURE_STOP_TIMEOUT'
}

$before = @(Get-NetTCPConnection -LocalPort 8765 -State Listen)
if ($before.Count -ne 1 -or $before[0].LocalAddress -ne '127.0.0.1') { throw 'LIVE_LISTENER_AMBIGUOUS' }
if ((Get-Item -LiteralPath 'C:\ProgramData' -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'FIXTURE_PARENT_REPARSE_POINT' }
if ((Get-FileHash -LiteralPath $writerPath).Hash -ne $writerHash) { throw 'FIXTURE_WRITER_HASH_MISMATCH' }
$monitorSource = Join-Path $PSScriptRoot 'Invoke-KammiProtectedMonitor-v03.ps1'
$sourceBytes = [IO.File]::ReadAllBytes($monitorSource)
$sha = [Security.Cryptography.SHA256]::Create()
try { $actual = [BitConverter]::ToString($sha.ComputeHash($sourceBytes)).Replace('-', '') }
finally { $sha.Dispose() }
if ($actual -ne $monitorHash) { throw 'FIXTURE_MONITOR_HASH_MISMATCH' }

Private-Directory $root
Private-Directory $liveRoot
Private-Directory $review $true
Private-Directory $store
$report = [ordered]@{status='SYNTHETIC_CUSTODY_INTEGRATION_INCOMPLETE'; stage='STAGE_FIXTURE'; production_writer_pid=$before[0].OwningProcess; protected_production_inputs_used=$false; source_monitor_sha256=$monitorHash.ToLowerInvariant(); fixture_port=$port}
try {
    $sourceText = [Text.Encoding]::UTF8.GetString($sourceBytes)
    $derived = $sourceText.Replace($runtimeRoot, $root).Replace(
        "Join-Path `$custodyRoot 'runtime\bin\kammi-ledgerd.exe'", "'$writerPath'").Replace('8765', [string]$port)
    Write-New $monitor $derived
    $report.fixture_monitor_sha256 = (Get-FileHash -LiteralPath $monitor).Hash.ToLowerInvariant()
    $parsed = [System.Management.Automation.Language.Parser]::ParseFile($monitor, [ref]$null, [ref]$null)
    foreach ($name in 'Assert-ConnectedWriter','Read-BoundedStatus') {
        $definition = $parsed.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name}, $false)
        . ([ScriptBlock]::Create($definition.Extent.Text))
    }

    $launcherText = [IO.File]::ReadAllText($protectedLauncher)
    $rootLine = '$root=$PSScriptRoot'
    $storeLine = '$env:KAMMI_ROOT=$c.store'
    if (!$launcherText.Contains($rootLine) -or !$launcherText.Contains($storeLine)) { throw 'FIXTURE_LAUNCHER_BINDING_MISMATCH' }
    $launcherText = $launcherText.Replace($rootLine, ('$root=' + "'$runtimeRoot'")).Replace(
        $storeLine, ($storeLine + [Environment]::NewLine + 'if ($c.acceptance_fixture) { $env:KAMMI_ACCEPTANCE_MODE = "1" }'))
    Write-New $launcher $launcherText
    $report.fixture_launcher_sha256 = (Get-FileHash -LiteralPath $launcher).Hash.ToLowerInvariant()

    $first = Fixture-Token
    Write-New $tokenPath $first
    Write-New (Join-Path $store 'STORE.json') '{"schema":"KAMMI_STORE_V2","version":1}'
    $report.stage = 'MASTER_OPERATOR_WORKFLOW'
    Start-FixtureWriter 'first' $tokenPath
    $status = Wait-Status $first
    $fixturePid = [int]$status.writer.pid
    if ($status.journal_events -ne 0 -or $status.flight_gate -ne 'CLOSED_PENDING_ACCEPTANCE') { throw 'FIXTURE_STORE_NOT_FRESH' }
    $artifact = Invoke-FixtureRequest $first '/v1/artifacts/base64' @{bytes_base64='a2FtbWktc3ludGhldGljLWV2aWRlbmNl';kind='evidence';actor='fixture-operator';request_id='fixture-import'}
    $seal = Invoke-FixtureRequest $first '/v1/seals' @{direct_members=@($artifact.artifact_id);parents=@();actor='fixture-operator';request_id='fixture-seal'}
    $lineage = Invoke-FixtureRequest $first "/v1/seals/$($seal.root)/lineage"
    if ($lineage.entry_count -ne 1 -or $lineage.closure[0] -ne $artifact.artifact_id) { throw 'FIXTURE_SEAL_MISMATCH' }
    $report.synthetic_master_import_seal_verified = $true

    $scope = @{run_id='custody-integration-v05';stage_id='SYNTHETIC_STAGE';actor_id='fixture-actor'}
    $digest = [Security.Cryptography.SHA256]::Create()
    try { $actorHash = [BitConverter]::ToString($digest.ComputeHash([Text.Encoding]::ASCII.GetBytes($actorToken))).Replace('-', '').ToLowerInvariant() }
    finally { $digest.Dispose() }
    $null = Invoke-FixtureRequest $first '/v1/actors' @{actor_id=$scope.actor_id;kind='agent';lab='fixture';credential_sha256=$actorHash;request_id='fixture-actor'}
    $null = Invoke-FixtureRequest $first '/v1/runs' @{run_id=$scope.run_id;lab='fixture';actor='fixture-operator';request_id='fixture-run'}
    $policy = Invoke-FixtureRequest $first '/v1/policies' @{policy=@{schema='KAMMI_POLICY_V1';stage_id=$scope.stage_id;version='v1';requires=@{actor='AUTHORIZED'};forbids=@{truth_label_contact=$true}};request_id='fixture-policy'}
    $null = Invoke-FixtureRequest $first '/v1/resources' @{resource_id='cpu.fixture';kind='CPU_POOL';host='local';constraints=@{};request_id='fixture-resource'}
    $null = Invoke-FixtureRequest $first '/v1/grants' ($scope + @{grant_id='fixture-lease';action='acquire_lease';policy_hash=$policy.policy_hash;expires_utc=[DateTime]::UtcNow.AddMinutes(5).ToString('yyyy-MM-ddTHH:mm:ssZ');request_id='fixture-grant'})

    $report.stage = 'SYSTEM_MONITOR_AND_ORDINARY_ACTOR'
    Start-SystemTask 'Monitor' "& '$monitor' -ReviewReaderSid '$($readerSid.Value)'"
    Wait-Path $health 35
    $sample = Get-Content -Raw -LiteralPath $health | ConvertFrom-Json
    if ($sample.status -ne 'NOT_READY' -or $sample.writer_pid -ne $fixturePid -or
        $sample.gate -ne 'CLOSED' -or $null -ne $sample.acceptance_identity) { throw 'FIXTURE_MONITOR_SAMPLE_INVALID' }
    $report.system_monitor_identity_and_health = $true
    $baseline = Invoke-FixtureRequest $first '/v1/status'
    Write-New (Join-Path $review 'actor-ready.json') '{"status":"SYNTHETIC_ORDINARY_PROBE_READY"}'
    $until = [DateTime]::UtcNow.AddMinutes(3)
    do {
        Start-Sleep -Milliseconds 500
        $stoppedHead = Invoke-FixtureRequest $first '/v1/status'
        $actorSettled = $stoppedHead.journal_events -ge ($baseline.journal_events + 3) -and @($stoppedHead.active_lease_resources).Count -eq 0
    } while (!$actorSettled -and [DateTime]::UtcNow -lt $until)
    if (!$actorSettled) { throw 'FIXTURE_ACTOR_WORKFLOW_TIMEOUT' }
    $report.actor_journal_delta = $stoppedHead.journal_events - $baseline.journal_events
    if ($stoppedHead.memory.journal_head -eq $baseline.memory.journal_head -or $stoppedHead.memory.records -lt 1) {
        throw 'FIXTURE_MEMORY_HEAD_DID_NOT_ADVANCE'
    }
    $report.nonempty_memory_records = $stoppedHead.memory.records
    $report.synthetic_recovered_memory_head = $stoppedHead.memory.journal_head
    $report.synthetic_event_count = $stoppedHead.journal_events

    $report.stage = 'FIXTURE_STOP_ROTATE_AND_RESTART'
    Stop-FixtureWriter $fixturePid
    $second = Fixture-Token
    $retired = Join-Path $liveRoot 'retired.secret'
    [IO.File]::Move($tokenPath, $retired)
    Write-New $tokenPath $second
    Start-FixtureWriter 'second' $tokenPath
    $newStatus = Wait-Status $second
    $fixturePid = [int]$newStatus.writer.pid
    if ($newStatus.journal_events -ne $stoppedHead.journal_events -or $newStatus.journal_head -ne $stoppedHead.journal_head -or
        $newStatus.memory.journal_head -ne $stoppedHead.memory.journal_head) { throw 'FIXTURE_RESTART_HEAD_MISMATCH' }
    $report.exact_heads_after_restart = $true
    $report.synthetic_recovered_head = $newStatus.journal_head
    try {
        $null = Invoke-FixtureRequest $first '/v1/status'
        throw 'RETIRED_FIXTURE_TOKEN_ACCEPTED'
    } catch {
        if ($_.Exception.GetBaseException().Message -cne 'STATUS_AUTH_REJECTED') { throw }
    }
    $report.retired_fixture_token_http_status = 401
    $priorSample = $sample.sampled_utc
    Start-ScheduledTask -TaskName "$taskStem-Monitor"
    $deadline = [DateTime]::UtcNow.AddSeconds(30)
    do {
        Start-Sleep -Milliseconds 300
        $sample = Get-Content -Raw -LiteralPath $health | ConvertFrom-Json
    } while ($sample.sampled_utc -eq $priorSample -and [DateTime]::UtcNow -lt $deadline)
    if ($sample.writer_pid -ne $fixturePid -or $sample.status -ne 'NOT_READY') { throw 'FIXTURE_MONITOR_ATOMIC_REPLACEMENT_FAILED' }
    $report.monitor_replacement_after_restart = $true

    $report.stage = 'IMPOSTOR_ZERO_BEARER'
    Stop-FixtureWriter $fixturePid
    $fixturePid = 0
    $canary = Join-Path $liveRoot 'impostor.ps1'
    $canaryCode = @'
$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,18771)
$listener.Start()
try {
    [IO.File]::WriteAllText((Join-Path $PSScriptRoot 'impostor-ready.txt'),'ready')
    $client = $listener.AcceptTcpClient()
    try {
        $stream = $client.GetStream()
        $stream.ReadTimeout = 6000
        $buffer = [byte[]]::new(4096)
        $read = $stream.Read($buffer, 0, $buffer.Length)
        [IO.File]::WriteAllText((Join-Path $PSScriptRoot 'impostor-count.txt'),[string]$read)
    } finally { $client.Dispose() }
} finally { $listener.Stop() }
'@
    Write-New $canary $canaryCode
    Start-SystemTask 'Impostor' "& '$canary'"
    Wait-Path (Join-Path $liveRoot 'impostor-ready.txt') 18
    Start-ScheduledTask -TaskName "$taskStem-Monitor"
    $countPath = Join-Path $liveRoot 'impostor-count.txt'
    Wait-Path $countPath 18
    $report.impostor_received_bytes = [int][IO.File]::ReadAllText($countPath)
    $deadline = [DateTime]::UtcNow.AddSeconds(10)
    do {
        Start-Sleep -Milliseconds 300
        $sample = Get-Content -Raw -LiteralPath $health | ConvertFrom-Json
    } while ($sample.status -ne 'PEER_UNVERIFIED' -and [DateTime]::UtcNow -lt $deadline)
    if ($report.impostor_received_bytes -ne 0 -or $sample.status -ne 'PEER_UNVERIFIED') { throw 'FIXTURE_IMPOSTOR_TEST_FAILED' }
    $report.status = 'SYNTHETIC_CUSTODY_SYSTEM_CHECKS_PASS'
    $report.stage = 'COMPLETE'
} catch {
    $message = $_.Exception.GetBaseException().Message
    $report.failure_code = if ($message -cmatch '^[A-Z][A-Z_]{3,89}$') { $message } else { 'FIXTURE_OPERATION_FAILED' }
} finally {
    $report.fixture_cleanup = 'COMPLETE'
    try {
        if ($fixturePid -gt 0) { Stop-FixtureWriter $fixturePid }
        foreach ($task in $registered) { Stop-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue }
        if (Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue) { throw 'FIXTURE_LISTENER_REMAINS' }
    } catch { $report.fixture_cleanup = 'CLEANUP_CHECK_FAILED' }
    $after = @(Get-NetTCPConnection -LocalPort 8765 -State Listen -ErrorAction SilentlyContinue)
    $report.live_listener_unchanged = ($after.Count -eq 1 -and $after[0].OwningProcess -eq $before[0].OwningProcess)
    $report.utc = [DateTime]::UtcNow.ToString('o')
    Write-New (Join-Path $review 'integration-receipt-v05.json') (($report | ConvertTo-Json -Depth 6) + [Environment]::NewLine)
}
if ($report.status -ne 'SYNTHETIC_CUSTODY_SYSTEM_CHECKS_PASS' -or !$report.live_listener_unchanged -or
    $report.fixture_cleanup -ne 'COMPLETE') { exit 1 }
