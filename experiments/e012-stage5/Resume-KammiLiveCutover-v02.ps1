#Requires -Version 5.1
#Requires -RunAsAdministrator
param([Parameter(Mandatory = $true)][int]$ExpectedLegacyPid)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = 'C:\ProgramData\Kammi-Library-Custody-v03'
$sourceRoot = 'C:\code land\clean-rust\experiments\e012-stage5'
$runtime = Join-Path $root 'runtime'
$review = Join-Path $root 'review'
$live = Join-Path $root 'live-v01'
$ops = 'C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs-operational'
$oldStore = Join-Path $ops 'store'
$newStore = Join-Path $live 'store'
$secrets = 'C:\code land\clean-rust\program-infrastructure\kammi-ledger\.kammi-dev\operational'
$oldMaster = Join-Path $secrets 'admin.secret'
$oldSigner = Join-Path $secrets 'signing.secret'
$oldExe = Join-Path $ops 'bin\kammi-ledgerd.exe'
$newExe = Join-Path $runtime 'bin\kammi-ledgerd.exe'
$projector = Join-Path $ops 'bin\kammi-projector.exe'
$verify = Join-Path $runtime 'bin\kammi-migrate.exe'
$launcher = Join-Path $root 'Start-ProtectedWriter-v01.ps1'
$operator = [Security.Principal.WindowsIdentity]::GetCurrent().User
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$admins = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$icacls = Join-Path $env:SystemRoot 'System32\icacls.exe'
$taskkill = Join-Path $env:SystemRoot 'System32\taskkill.exe'
$writerTask = 'KammiLibraryProtectedWriter-v01'
$monitorTask = 'KammiLibraryProtectedMonitor-v01'
$oldMonitor = 'KammiLibraryMonitor'
$acceptance = 'sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7'
$writerHash = '407129CB327E4776F1A0D7F66F0F9774B243F17796E6422C26A7C848188451FC'
$monitorHash = '7260B2054B1E639852291D20310989D9AF9BEC3257CF7765EBECB26A439267D8'
$report = [ordered]@{schema='kammi.live-custody-cutover.v1';status='LIVE_CUTOVER_INCOMPLETE';stage='VERIFY_BINDINGS';stage5_authorized=$false}
$legacyMonitorDisabled = $false
$moved = $false
$legacyExited = $false

function Assert-Direct([string]$path) {
    for ($p = [IO.Path]::GetFullPath($path); $p; $p = [IO.Path]::GetDirectoryName($p)) {
        if ([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint) { throw 'CUTOVER_REPARSE_POINT' }
    }
}

function Write-New([string]$path, [byte[]]$data) {
    $f = [IO.File]::Open($path,'CreateNew','Write','None')
    try { $f.Write($data,0,$data.Length); $f.Flush($true) }
    finally { $f.Dispose() }
}

function Write-Text([string]$path,[string]$data) {
    Write-New $path ([Text.UTF8Encoding]::new($false).GetBytes($data))
}

function Private-Security {
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true,$false)
    foreach ($sid in $system,$admins) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $sid,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
    }
    $acl
}

function New-Private([string]$path) {
    if (Test-Path -LiteralPath $path) { throw 'CUTOVER_DESTINATION_EXISTS' }
    $null = [IO.Directory]::CreateDirectory($path,(Private-Security))
}

function Assert-Private([string]$path) {
    $acl = Get-Acl -LiteralPath $path
    if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $system.Value,$admins.Value) {
        throw 'CUTOVER_PRIVATE_OWNER_MISMATCH'
    }
    foreach ($entry in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
        if ($entry.AccessControlType -eq 'Allow' -and $entry.IdentityReference.Value -notin $system.Value,$admins.Value) {
            throw 'CUTOVER_PRIVATE_ACL_MISMATCH'
        }
    }
}

function Store-Entries([string]$path) {
    Assert-Direct $path
    $todo = [Collections.Generic.Stack[IO.DirectoryInfo]]::new()
    $todo.Push([IO.DirectoryInfo]::new($path))
    while ($todo.Count) {
        $dir = $todo.Pop()
        $dir.FullName
        foreach ($ent in $dir.EnumerateFileSystemInfos()) {
            if ($ent.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'CUTOVER_STORE_REPARSE_POINT' }
            if ($ent -is [IO.DirectoryInfo]) { $todo.Push($ent) } else { $ent.FullName }
        }
    }
}

function Protect-Tree([string]$path) {
    $null = @(Store-Entries $path)
    Set-Acl -LiteralPath $path -AclObject (Private-Security)
    $null = & $icacls (Join-Path $path '*') /reset /T /L /Q
    if ($LASTEXITCODE) { throw 'CUTOVER_DESCENDANT_ACL_FAILED' }
    $null = & $icacls $path /setowner '*S-1-5-32-544' /T /L /Q
    if ($LASTEXITCODE) { throw 'CUTOVER_DESCENDANT_OWNER_FAILED' }
    $inventory = @(Store-Entries $path)
    foreach ($entry in $inventory) { Assert-Private $entry }
    $inventory.Count
}

function Get-Listener {
    $listeners = @(Get-NetTCPConnection -LocalPort 8765 -State Listen -ErrorAction SilentlyContinue)
    if ($listeners.Count -eq 0) { return }
    if ($listeners.Count -ne 1 -or $listeners[0].LocalAddress -ne '127.0.0.1') { throw 'CUTOVER_LISTENER_AMBIGUOUS' }
    $listeners[0]
}

function Read-Status([string]$token,[string]$image,[string]$sid,[int]$expectedPid = 0) {
    $c = [Net.Sockets.TcpClient]::new([Net.Sockets.AddressFamily]::InterNetwork)
    try {
        if (!$c.ConnectAsync([Net.IPAddress]::Loopback,8765).Wait(2500)) { throw 'CUTOVER_STATUS_CONNECT_TIMEOUT' }
        $peer = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 8765 -RemoteAddress '127.0.0.1' -RemotePort $c.Client.LocalEndPoint.Port -State Established)
        if ($peer.Count -ne 1) { throw 'CUTOVER_PEER_UNVERIFIED' }
        $pidFound = [int]$peer[0].OwningProcess
        $process = Get-CimInstance Win32_Process -Filter "ProcessId = $pidFound"
        if ($null -eq $process -or $process.ExecutablePath -ne $image -or
            ($expectedPid -ne 0 -and $pidFound -ne $expectedPid) -or
            (Invoke-CimMethod -InputObject $process -MethodName GetOwnerSid).Sid -ne $sid) { throw 'CUTOVER_PEER_UNVERIFIED' }
        if ($token -cnotmatch '^[A-Za-z0-9_-]{32,128}$') { throw 'CUTOVER_CREDENTIAL_FORMAT' }
        $request = [Text.Encoding]::ASCII.GetBytes((@('GET /v1/status HTTP/1.0','Host: 127.0.0.1:8765',
            "Authorization: Bearer $token",'Connection: close','','') -join [Environment]::NewLine))
        $stream = $c.GetStream()
        $stream.ReadTimeout = 5000
        $stream.WriteTimeout = 5000
        try { $stream.Write($request,0,$request.Length) }
        finally { [Array]::Clear($request,0,$request.Length) }
        $status = Read-BoundedStatus $stream
        if ($status.writer.pid -ne $pidFound -or $status.acceptance_identity -ne $acceptance) { throw 'CUTOVER_STATUS_BINDING' }
        $status
    } finally { $c.Dispose() }
}

function Heads($status) {
    [ordered]@{main=$status.journal_head;memory=$status.memory.journal_head;events=[long]$status.journal_events}
}

function Assert-SameHeads($expected,$actual) {
    if ($expected.main -cne $actual.main -or $expected.memory -cne $actual.memory -or $expected.events -ne $actual.events) {
        throw 'CUTOVER_HEAD_MISMATCH'
    }
}

function Register-Task([string]$name,[string]$command,[TimeSpan]$limit,$triggers = $null) {
    $arg = '-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -EncodedCommand ' +
        [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
    $opts = @{
        TaskName=$name
        Action=New-ScheduledTaskAction -Execute $ps -Argument $arg -WorkingDirectory $live
        Principal=New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        Settings=New-ScheduledTaskSettingsSet -ExecutionTimeLimit $limit -MultipleInstances IgnoreNew -StartWhenAvailable
    }
    if ($null -ne $triggers) { $opts.Trigger = $triggers }
    $null = Register-ScheduledTask @opts
}

function Verify-Store([string]$path) {
    $out = Join-Path $live 'final-verify-v02.stdout.log'
    $err = Join-Path $live 'final-verify-v02.stderr.log'
    $start = @{FilePath=$verify;ArgumentList=@('verify','--v2',$path);WindowStyle='Hidden';PassThru=$true;
        RedirectStandardOutput=$out;RedirectStandardError=$err;Wait=$true}
    $worker = Start-Process @start
    if ($worker.ExitCode -ne 0) { throw 'CUTOVER_OFFLINE_VERIFY_FAILED' }
    foreach ($rel in 'recovery','objects\recovery','journal\main\recovery','journal\memory\recovery','journal\receipts\recovery') {
        if (Test-Path -LiteralPath (Join-Path $path $rel)) { throw 'CUTOVER_RECOVERY_TAIL_PRESENT' }
    }
    $text = [IO.File]::ReadAllText($out)
    $pattern = '(?s)main:\s+JournalReport\s*\{(.*?)\},\s+memory:\s+JournalReport\s*\{(.*?)\},\s+objects:'
    $match = [regex]::Match($text,$pattern)
    $main = [regex]::Match($match.Groups[1].Value,'sha256:[0-9a-f]{64}').Value
    $memory = [regex]::Match($match.Groups[2].Value,'sha256:[0-9a-f]{64}').Value
    $events = [regex]::Match($match.Groups[1].Value,'events:\s*(\d+)').Groups[1].Value
    if (!$main -or !$memory -or !$events) { throw 'CUTOVER_VERIFY_REPORT_PARSE_FAILED' }
    $report.verification_log_sha256 = (Get-FileHash -LiteralPath $out).Hash.ToLowerInvariant()
    [ordered]@{main=$main;memory=$memory;events=[long]$events}
}

try {
    $previousPath = Join-Path $review 'live-cutover-receipt-v01.json'
    $prior = Get-Content -Raw -LiteralPath $previousPath | ConvertFrom-Json
    if ($prior.status -ne 'LIVE_CUTOVER_INCOMPLETE' -or $prior.failure_code -ne 'CUTOVER_OFFLINE_VERIFY_FAILED' -or
        $prior.stage -ne 'TRANSFER_AND_VERIFY_CURRENT_HEAD' -or !$prior.legacy_writer_exit_verified -or
        $prior.current_store -ne $newStore -or $prior.listener_pid_at_exit) { throw 'CUTOVER_RESUME_PREDECESSOR_MISMATCH' }
    $moved = $true
    $report.predecessor_receipt_sha256 = (Get-FileHash -LiteralPath $previousPath).Hash.ToLowerInvariant()
    $report.last_online_heads = $prior.last_online_heads
    $report.current_store = $newStore
    $report.legacy_writer_exit_verified = $true
    $report.protected_store_entries = $prior.protected_store_entries
    if ($null -ne (Get-Listener) -or (Get-Process -Id $ExpectedLegacyPid -ErrorAction SilentlyContinue) -or
        (Test-Path -LiteralPath (Join-Path $oldStore 'STORE.json'))) { throw 'CUTOVER_RESUME_FENCE_UNAVAILABLE' }
    $legacyMonitor = Get-ScheduledTask -TaskName $oldMonitor
    if ($legacyMonitor.State.ToString() -ne 'Disabled') { throw 'CUTOVER_RESUME_MONITOR_STILL_ENABLED' }
    $newMaster = Join-Path $live 'master.secret'
    $newSigner = Join-Path $live 'signing.secret'
    $newMonitor = Join-Path $live 'Invoke-KammiProtectedMonitor-v03.ps1'
    $config = Join-Path $live 'writer.json'
    foreach ($p in $root,$runtime,$live,$launcher,$newStore,$newMaster,$newSigner,$newMonitor,$config) {
        Assert-Direct $p
        Assert-Private $p
    }
    $entries = @(Store-Entries $newStore)
    foreach ($p in $entries) { Assert-Private $p }
    $report.protected_store_entries = $entries.Count
    if ((Get-FileHash -LiteralPath $verify).Hash -ne 'A9FFE2DD59BC444D97BDF1DC39ED6B4B109037C7381E084AACDF834DBEB7916B' -or
        (Get-FileHash -LiteralPath $newExe).Hash -ne $writerHash -or
        (Get-FileHash -LiteralPath $newMonitor).Hash -ne $monitorHash) { throw 'CUTOVER_RESUME_IDENTITY_MISMATCH' }
    $writerBinding = Get-Content -Raw -LiteralPath $config | ConvertFrom-Json
    if ($writerBinding.store -ne $newStore -or $writerBinding.port -ne 8765 -or
        $writerBinding.token_file -ne $newMaster -or $writerBinding.signing_key_file -ne $newSigner -or
        $writerBinding.log_prefix -ne 'live-v01') { throw 'CUTOVER_RESUME_WRITER_CONFIG_MISMATCH' }
    $report.signer_seed_preserved = (Get-FileHash -LiteralPath $oldSigner).Hash -eq (Get-FileHash -LiteralPath $newSigner).Hash
    if (!$report.signer_seed_preserved) { throw 'CUTOVER_SIGNER_MISMATCH' }
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($newMonitor,[ref]$null,[ref]$null)
    $parser = $ast.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Read-BoundedStatus'},$false)
    . ([ScriptBlock]::Create($parser.Extent.Text))
    $oldToken = [IO.File]::ReadAllText($oldMaster).Trim()
    $freshToken = [IO.File]::ReadAllText($newMaster).Trim()
    $report.stage = 'REVERIFY_CURRENT_OFFLINE_HEADS'
    $report.final_offline_heads = Verify-Store $newStore
    Assert-SameHeads $report.last_online_heads $report.final_offline_heads

    $report.stage = 'START_BOUND_SYSTEM_WRITER'
    if ($null -ne (Get-Listener)) { throw 'CUTOVER_PORT_OCCUPIED_BEFORE_START' }
    Register-Task $writerTask "& '$launcher' -ConfigPath '$config'" ([TimeSpan]::Zero)
    Start-ScheduledTask -TaskName $writerTask
    $deadline = [DateTime]::UtcNow.AddSeconds(120)
    $newStatus = $null
    do {
        try { $newStatus = Read-Status $freshToken $newExe $system.Value }
        catch { Start-Sleep -Milliseconds 500 }
    } while ($null -eq $newStatus -and [DateTime]::UtcNow -lt $deadline)
    if ($null -eq $newStatus -or $newStatus.flight_gate -ne 'OPEN') { throw 'CUTOVER_SYSTEM_WRITER_UNAVAILABLE' }
    $report.protected_writer_pid = $newStatus.writer.pid
    $report.first_protected_heads = Heads $newStatus
    Assert-SameHeads $report.final_offline_heads $report.first_protected_heads

    $report.stage = 'VERIFY_BEARER_RETIREMENT_AND_MONITOR'
    try {
        $null = Read-Status $oldToken $newExe $system.Value $newStatus.writer.pid
        throw 'CUTOVER_RETIRED_BEARER_ACCEPTED'
    } catch {
        if ($_.Exception.GetBaseException().Message -cne 'STATUS_AUTH_REJECTED') { throw }
    }
    $report.retired_bearer_http_status = 401
    $retired = Join-Path $live 'retired'
    New-Private $retired
    foreach ($item in $oldMaster,$oldSigner) {
        Assert-Direct $item
        $target = Join-Path $retired ([IO.Path]::GetFileName($item))
        [IO.File]::Move($item,$target)
        $null = & $icacls $target /reset /L /Q
        if ($LASTEXITCODE) { throw 'CUTOVER_RETIRED_FILE_ACL_FAILED' }
        $null = & $icacls $target /setowner '*S-1-5-32-544' /L /Q
        if ($LASTEXITCODE) { throw 'CUTOVER_RETIRED_FILE_OWNER_FAILED' }
        Assert-Private $target
    }
    Register-Task $monitorTask "& '$newMonitor' -ReviewReaderSid '$($operator.Value)'" ([TimeSpan]::FromSeconds(35)) $legacyMonitor.Triggers
    Start-ScheduledTask -TaskName $monitorTask
    $deadline = [DateTime]::UtcNow.AddSeconds(55)
    $health = $null
    $healthPath = Join-Path $review 'live-health-v01.json'
    do {
        Start-Sleep -Milliseconds 400
        if (Test-Path -LiteralPath $healthPath -PathType Leaf) {
            $health = Get-Content -Raw -LiteralPath $healthPath | ConvertFrom-Json
            if ($health.status -eq 'HEALTHY' -and $health.writer_pid -eq $newStatus.writer.pid) { break }
        }
    } while ([DateTime]::UtcNow -lt $deadline)
    if ($null -eq $health -or $health.status -ne 'HEALTHY' -or $health.writer_pid -ne $newStatus.writer.pid) {
        throw 'CUTOVER_SYSTEM_MONITOR_UNHEALTHY'
    }
    $null = Set-ScheduledTask -TaskName $writerTask -Trigger (New-ScheduledTaskTrigger -AtStartup)
    $report.status = 'LIVE_CUTOVER_SYSTEM_CHECKS_PASS'
    $report.stage = 'COMPLETE'
} catch {
    $cause = $_.Exception.GetBaseException().Message
    $report.failure_code = if ($cause -cmatch '^[A-Z][A-Z_]{3,100}$') { $cause } else { $_.Exception.GetBaseException().GetType().Name }
    $report.failure_line = $_.InvocationInfo.ScriptLineNumber
    $listener = Get-Listener
    if ($legacyMonitorDisabled -and !$moved -and $null -ne $listener -and $listener.OwningProcess -eq $ExpectedLegacyPid) {
        $null = Enable-ScheduledTask -TaskName $oldMonitor -ErrorAction SilentlyContinue
    }
    if ($legacyExited -and !$moved -and $null -eq $listener -and (Test-Path -LiteralPath (Join-Path $oldStore 'STORE.json'))) {
        try {
            $fallback = Join-Path $live 'pre-transfer-recovery.json'
            $fallbackTask = 'KammiLibraryPreTransferRecovery-v01'
            Write-Text $fallback ((@{port=8765;store=$oldStore;token_file=$oldMaster;
                signing_key_file=$oldSigner;log_prefix='pre-transfer-recovery-v01'} | ConvertTo-Json -Compress))
            Register-Task $fallbackTask "& '$launcher' -ConfigPath '$fallback'" ([TimeSpan]::Zero)
            Start-ScheduledTask -TaskName $fallbackTask
            $until = [DateTime]::UtcNow.AddSeconds(90)
            $restored = $null
            do {
                try { $restored = Read-Status $oldToken $newExe $system.Value }
                catch { Start-Sleep -Milliseconds 600 }
            } while ($null -eq $restored -and [DateTime]::UtcNow -lt $until)
            if ($null -eq $restored -or $restored.flight_gate -ne 'OPEN') { throw 'CUTOVER_PRE_TRANSFER_RECOVERY_UNAVAILABLE' }
            $report.pre_transfer_recovery_heads = Heads $restored
            $report.pre_transfer_recovery = 'LEGACY_STORE_SERVING'
            $null = Enable-ScheduledTask -TaskName $oldMonitor -ErrorAction SilentlyContinue
        } catch { $report.pre_transfer_recovery = 'RECOVERY_REQUIRED' }
    }
} finally {
    $listener = Get-Listener
    $report.listener_pid_at_exit = if ($null -ne $listener) { $listener.OwningProcess } else { $null }
    $report.utc = [DateTime]::UtcNow.ToString('o')
    Write-Text (Join-Path $review 'live-cutover-receipt-v02.json') (($report | ConvertTo-Json -Depth 6) + [Environment]::NewLine)
}
if ($report.status -ne 'LIVE_CUTOVER_SYSTEM_CHECKS_PASS') { exit 1 }
