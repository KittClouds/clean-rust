[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ReviewReaderSid
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$custodyRoot = 'C:\ProgramData\Kammi-Library-Custody-v03'
$liveRoot = Join-Path $custodyRoot 'live-v01'
$writerPath = Join-Path $custodyRoot 'runtime\bin\kammi-ledgerd.exe'
$writerSha256 = '407129CB327E4776F1A0D7F66F0F9774B243F17796E6422C26A7C848188451FC'
$expectedAcceptance = 'sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7'
$tokenPath = Join-Path $liveRoot 'master.secret'
$reviewRoot = Join-Path $custodyRoot 'review'
$healthPath = Join-Path $reviewRoot 'live-health-v01.json'
$systemSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$adminSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$readerSid = [Security.Principal.SecurityIdentifier]::new($ReviewReaderSid)
$loopback = [Net.IPAddress]::Loopback
$port = 8765

function Assert-PlainPath([string]$Path) {
    for ($current = [IO.Path]::GetFullPath($Path); $current; $current = [IO.Path]::GetDirectoryName($current)) {
        if ([IO.File]::GetAttributes($current) -band [IO.FileAttributes]::ReparsePoint) {
            throw 'BOUND_PATH_REPARSE_POINT'
        }
    }
}

function Assert-RestrictedAcl([string]$Path, [bool]$ReviewAccess = $false) {
    $acl = Get-Acl -LiteralPath $Path
    if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin @($systemSid.Value, $adminSid.Value)) {
        throw 'BOUND_PATH_OWNER_MISMATCH'
    }
    $reviewRights = [Security.AccessControl.FileSystemRights]::ReadAndExecute -bor
        [Security.AccessControl.FileSystemRights]::Synchronize
    foreach ($rule in $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
        $sid = $rule.IdentityReference.Value
        if ($rule.AccessControlType -eq 'Deny' -or $sid -in @($systemSid.Value, $adminSid.Value)) { continue }
        if ($ReviewAccess -and $sid -eq $readerSid.Value -and ($rule.FileSystemRights -band (-bnot $reviewRights)) -eq 0) { continue }
        throw 'BOUND_PATH_ACL_MISMATCH'
    }
}

function Read-BoundedStatus([IO.Stream]$Stream) {
    $header = [Collections.Generic.List[byte]]::new(512)
    $suffix = [long]0
    do {
        $value = $Stream.ReadByte()
        if ($value -lt 0 -or $header.Count -ge 8192) { throw 'INVALID_STATUS_RESPONSE' }
        $header.Add([byte]$value)
        $suffix = (($suffix -shl 8) -bor $value) -band [long]4294967295
    } until ($suffix -eq 0x0D0A0D0A)

    $text = [Text.Encoding]::ASCII.GetString($header.ToArray())
    $lines = $text.TrimEnd([char[]]@([char]13, [char]10)) -split '\r\n'
    if ($lines[0] -match '^HTTP/1\.[01] 401(?: |$)') { throw 'STATUS_AUTH_REJECTED' }
    if ($lines[0] -notmatch '^HTTP/1\.[01] 200(?: |$)') { throw 'INVALID_STATUS_RESPONSE' }
    $length = $null
    foreach ($line in ($lines | Select-Object -Skip 1)) {
        if ($line -match '^Transfer-Encoding:') { throw 'INVALID_STATUS_RESPONSE' }
        if ($line -match '^Content-Length: *([0-9]{1,6}) *$') {
            if ($null -ne $length) { throw 'INVALID_STATUS_RESPONSE' }
            $length = [int]$Matches[1]
        } elseif ($line -match '^Content-Length:') {
            throw 'INVALID_STATUS_RESPONSE'
        }
    }
    if ($null -eq $length -or $length -lt 1 -or $length -gt 65536) { throw 'INVALID_STATUS_RESPONSE' }
    $body = [byte[]]::new($length)
    $offset = 0
    while ($offset -lt $length) {
        $read = $Stream.Read($body, $offset, $length - $offset)
        if ($read -le 0) { throw 'INVALID_STATUS_RESPONSE' }
        $offset += $read
    }
    $utf8 = [Text.UTF8Encoding]::new($false, $true)
    ConvertFrom-Json -InputObject ($utf8.GetString($body))
}

function ConvertTo-HealthStatus($Status, [int]$PeerPid) {
    foreach ($number in $Status.writer.pid, $Status.journal_events, $Status.projection_lag) {
        if (($number -isnot [int] -and $number -isnot [long]) -or $number -lt 0) {
            throw 'STATUS_IDENTITY_MISMATCH'
        }
    }
    foreach ($head in $Status.journal_head, $Status.memory.journal_head) {
        if ($head -isnot [string] -or $head -cnotmatch '^sha256:[0-9a-f]{64}$') {
            throw 'STATUS_IDENTITY_MISMATCH'
        }
    }
    $gate = if ($Status.flight_gate -ceq 'OPEN') { 'OPEN' } else { 'CLOSED' }
    $acceptance = $Status.acceptance_identity
    $expected = $acceptance -is [string] -and $acceptance -ceq $expectedAcceptance
    $pending = $null -eq $acceptance -and $Status.flight_gate -ceq 'CLOSED_PENDING_ACCEPTANCE'
    if ($Status.writer.pid -ne $PeerPid -or (!$expected -and !$pending)) {
        throw 'STATUS_IDENTITY_MISMATCH'
    }
    [ordered]@{
        status = if ($gate -eq 'OPEN' -and $Status.projection_lag -eq 0) { 'HEALTHY' } else { 'NOT_READY' }
        writer_pid = $PeerPid
        gate = $gate
        journal_events = [long]$Status.journal_events
        journal_head = $Status.journal_head
        memory_head = $Status.memory.journal_head
        acceptance_identity = $Status.acceptance_identity
        projection_lag = [long]$Status.projection_lag
    }
}

function Assert-ConnectedWriter([Net.Sockets.TcpClient]$Connection) {
    $clientPort = $Connection.Client.LocalEndPoint.Port
    $peer = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort $port -RemoteAddress '127.0.0.1' -RemotePort $clientPort -State Established)
    if ($peer.Count -ne 1) { throw 'MONITOR_PEER_UNVERIFIED' }
    $ownerPid = [int]$peer[0].OwningProcess
    $process = Get-CimInstance Win32_Process -Filter "ProcessId = $ownerPid"
    if ($null -eq $process -or $process.ExecutablePath -ne $writerPath) { throw 'MONITOR_PEER_UNVERIFIED' }
    $owner = Invoke-CimMethod -InputObject $process -MethodName GetOwnerSid
    if ($owner.ReturnValue -ne 0 -or $owner.Sid -ne $systemSid.Value) { throw 'MONITOR_PEER_UNVERIFIED' }
    $ownerPid
}

function Publish-Health($Record) {
    $tempPath = Join-Path $liveRoot ("health-" + [Guid]::NewGuid().ToString('N') + '.tmp')
    $Record.schema = 'kammi.live-health.v1'
    $Record.sampled_utc = [DateTime]::UtcNow.ToString('o')
    $data = [Text.UTF8Encoding]::new($false).GetBytes(($Record | ConvertTo-Json -Compress) + [Environment]::NewLine)
    try {
        $file = [IO.File]::Open($tempPath, 'CreateNew', 'Write', 'None')
        try { $file.Write($data, 0, $data.Length); $file.Flush($true) }
        finally { $file.Dispose() }

        $acl = [Security.AccessControl.FileSecurity]::new()
        $acl.SetOwner($systemSid)
        $acl.SetAccessRuleProtection($true, $false)
        foreach ($sid in $systemSid, $adminSid) {
            $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid, 'FullControl', 'Allow'))
        }
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($readerSid, 'Read', 'Allow'))
        Set-Acl -LiteralPath $tempPath -AclObject $acl
        if (Test-Path -LiteralPath $healthPath) {
            Assert-PlainPath $healthPath
            Assert-RestrictedAcl $healthPath $true
            [IO.File]::Replace($tempPath, $healthPath, [NullString]::Value)
        } else {
            [IO.File]::Move($tempPath, $healthPath)
        }
    } finally {
        if ([IO.File]::Exists($tempPath)) { [IO.File]::Delete($tempPath) }
    }
}

try {
    if ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value -ne $systemSid.Value -or
        $PSCommandPath -ne (Join-Path $liveRoot 'Invoke-KammiProtectedMonitor-v03.ps1')) { exit 2 }
    foreach ($path in $custodyRoot, $liveRoot, $PSCommandPath, $reviewRoot) {
        Assert-PlainPath $path
        Assert-RestrictedAcl $path ($path -eq $reviewRoot)
    }
} catch {
    exit 2
}

$connection = $null
$token = $null
$request = $null
$record = [ordered]@{status = 'MONITOR_UNAVAILABLE'}
try {
    Assert-PlainPath $writerPath
    Assert-RestrictedAcl $writerPath
    if ((Get-FileHash -LiteralPath $writerPath).Hash -ne $writerSha256) { throw 'WRITER_IMAGE_MISMATCH' }
    $connection = [Net.Sockets.TcpClient]::new([Net.Sockets.AddressFamily]::InterNetwork)
    $pending = $connection.ConnectAsync($loopback, $port)
    if (!$pending.Wait(2500)) { throw 'MONITOR_CONNECT_TIMEOUT' }
    $peerPid = Assert-ConnectedWriter $connection

    # The checked TCP connection is the one that carries the bearer. It cannot reconnect.
    Assert-PlainPath $tokenPath
    Assert-RestrictedAcl $tokenPath
    if ([IO.FileInfo]::new($tokenPath).Length -notin @(64, 65, 66)) { throw 'STATUS_CREDENTIAL_INVALID' }
    $token = [IO.File]::ReadAllText($tokenPath).Trim()
    if ($token -cnotmatch '^[0-9a-f]{64}$') { throw 'STATUS_CREDENTIAL_INVALID' }
    $crlf = [string][char]13 + [char]10
    $message = @('GET /v1/status HTTP/1.0', 'Host: 127.0.0.1:8765', "Authorization: Bearer $token", 'Connection: close', '', '') -join $crlf
    $request = [Text.Encoding]::ASCII.GetBytes($message)
    $message = $null
    $stream = $connection.GetStream()
    $stream.ReadTimeout = 5000
    $stream.WriteTimeout = 5000
    $stream.Write($request, 0, $request.Length)
    $record = ConvertTo-HealthStatus (Read-BoundedStatus $stream) $peerPid
} catch {
    $reason = $_.Exception.GetBaseException().Message
    $record.status = switch -CaseSensitive ($reason) {
        'MONITOR_CONNECT_TIMEOUT' { 'CONNECT_TIMEOUT' }
        'MONITOR_PEER_UNVERIFIED' { 'PEER_UNVERIFIED' }
        'STATUS_AUTH_REJECTED' { 'AUTH_REJECTED' }
        default { 'MONITOR_UNAVAILABLE' }
    }
} finally {
    if ($null -ne $request) { [Array]::Clear($request, 0, $request.Length) }
    $token = $null
    if ($null -ne $connection) { $connection.Dispose() }
}

try { Publish-Health $record }
catch { exit 3 }
if ($record.status -ne 'HEALTHY') { exit 1 }
