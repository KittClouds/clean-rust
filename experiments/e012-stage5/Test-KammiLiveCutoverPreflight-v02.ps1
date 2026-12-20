#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param([Parameter(Mandatory = $true)][int]$ExpectedWriterPid)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$custody = 'C:\ProgramData\Kammi-Library-Custody-v03'
$runtime = Join-Path $custody 'runtime'
$review = Join-Path $custody 'review'
$ops = 'C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs-operational'
$writer = Join-Path $ops 'bin\kammi-ledgerd.exe'
$store = Join-Path $ops 'store'
$tokenPath = 'C:\code land\clean-rust\program-infrastructure\kammi-ledger\.kammi-dev\operational\admin.secret'
$system = 'S-1-5-18'
$admins = 'S-1-5-32-544'
$operator = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$receipt = Join-Path $review 'live-cutover-preflight-v02.json'
$expectedAcceptance = 'sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7'

function Assert-DirectPath([string]$Path) {
    for ($p = [IO.Path]::GetFullPath($Path); $p; $p = [IO.Path]::GetDirectoryName($p)) {
        if ([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint) { throw 'PREFLIGHT_REPARSE_POINT' }
    }
}

$report = [ordered]@{schema='kammi.live-cutover-preflight.v1';status='PREFLIGHT_INCOMPLETE';stage='RUNTIME_AND_CUSTODY';live_writer_stopped=$false;stage5_authorized=$false}
try {
    foreach ($path in $custody,$runtime,$store,$tokenPath) { Assert-DirectPath $path }
    foreach ($path in $custody,$runtime) {
        $acl = Get-Acl -LiteralPath $path
        if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $system,$admins) { throw 'PREFLIGHT_CUSTODY_OWNER' }
        foreach ($entry in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
            if ($entry.AccessControlType -eq 'Allow' -and $entry.IdentityReference.Value -notin $system,$admins) { throw 'PREFLIGHT_CUSTODY_ACL' }
        }
    }
    $manifestPath = Join-Path $PSScriptRoot 'KammiLiveCustodyRuntime-v02.json'
    if ((Get-FileHash -LiteralPath $manifestPath).Hash -ne '5BCAF1970E5A8C53928437A5C76E2135C4E2C0BCFC601F5D977E4BAE098560DD' -or
        (Get-FileHash -LiteralPath $writer).Hash -ne '407129CB327E4776F1A0D7F66F0F9774B243F17796E6422C26A7C848188451FC') {
        throw 'PREFLIGHT_RUNTIME_IDENTITY'
    }
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    foreach ($entry in $manifest.files) {
        $path = Join-Path $runtime $entry.destination.Replace('/','\')
        Assert-DirectPath $path
        if ((Get-Item -LiteralPath $path -Force).Length -ne $entry.bytes -or (Get-FileHash -LiteralPath $path).Hash -ne $entry.sha256) {
            throw 'PREFLIGHT_RUNTIME_FILE_MISMATCH'
        }
    }
    $report.runtime_members_verified = @($manifest.files).Count
    $report.stage = 'LIVE_STATUS'
    $monitor = Join-Path $PSScriptRoot 'Invoke-KammiProtectedMonitor-v03.ps1'
    if ((Get-FileHash -LiteralPath $monitor).Hash -ne '7260B2054B1E639852291D20310989D9AF9BEC3257CF7765EBECB26A439267D8') {
        throw 'PREFLIGHT_STATUS_PARSER_MISMATCH'
    }
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($monitor,[ref]$null,[ref]$null)
    $parser = $ast.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Read-BoundedStatus'},$false)
    . ([ScriptBlock]::Create($parser.Extent.Text))
    $connection = [Net.Sockets.TcpClient]::new([Net.Sockets.AddressFamily]::InterNetwork)
    try {
        if (!$connection.ConnectAsync([Net.IPAddress]::Loopback,8765).Wait(2500)) { throw 'PREFLIGHT_LIVE_CONNECT_TIMEOUT' }
        $peer = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 8765 -RemoteAddress '127.0.0.1' -RemotePort $connection.Client.LocalEndPoint.Port -State Established)
        if ($peer.Count -ne 1 -or $peer[0].OwningProcess -ne $ExpectedWriterPid) { throw 'PREFLIGHT_WRITER_PID_MISMATCH' }
        $process = Get-CimInstance Win32_Process -Filter "ProcessId = $ExpectedWriterPid"
        if ($process.ExecutablePath -ne $writer -or
            (Invoke-CimMethod -InputObject $process -MethodName GetOwnerSid).Sid -ne $operator) { throw 'PREFLIGHT_WRITER_OWNER_MISMATCH' }
        $token = [IO.File]::ReadAllText($tokenPath).Trim()
        if ($token -cnotmatch '^[A-Za-z0-9_-]{32,128}$') { throw 'PREFLIGHT_CREDENTIAL_FORMAT' }
        $request = [Text.Encoding]::ASCII.GetBytes((@('GET /v1/status HTTP/1.0','Host: 127.0.0.1:8765',
            "Authorization: Bearer $token",'Connection: close','','') -join [Environment]::NewLine))
        $stream = $connection.GetStream()
        $stream.ReadTimeout = 5000
        $stream.WriteTimeout = 5000
        try { $stream.Write($request,0,$request.Length) }
        finally { [Array]::Clear($request,0,$request.Length); $token = $null }
        $status = Read-BoundedStatus $stream
    } finally { $connection.Dispose() }
    if ($status.writer.pid -ne $ExpectedWriterPid -or $status.acceptance_identity -ne $expectedAcceptance) {
        throw 'PREFLIGHT_LIVE_ACCEPTANCE_MISMATCH'
    }
    $report.writer_pid = $status.writer.pid
    $report.flight_gate = $status.flight_gate
    $report.main_head = $status.journal_head
    $report.memory_head = $status.memory.journal_head
    $report.journal_events = $status.journal_events
    $report.active_lease_resources = @($status.active_lease_resources)
    $report.projection_lag = $status.projection_lag
    if ($status.flight_gate -ne 'OPEN' -or $status.projection_lag -ne 0 -or @($status.active_lease_resources).Count -ne 0) {
        throw 'PREFLIGHT_LIVE_WRITER_NOT_QUIESCENT'
    }
    $report.stage = 'RECOVERY_AND_ACTIVATION'
    $recovery = Get-Content -Raw -LiteralPath 'D:\Kammi-Library-Recovery-v01\review\recovery-receipt-v02.json' | ConvertFrom-Json
    if ($recovery.status -ne 'PROTECTED_RECOVERY_COPY_VERIFIED' -or $recovery.verify_exit -ne 0) {
        throw 'PREFLIGHT_RECOVERY_EVIDENCE'
    }
    $report.recovery_events = $recovery.writer_before.events
    $report.events_after_recovery = [long]$status.journal_events - [long]$recovery.writer_before.events
    if ($report.events_after_recovery -lt 0) { throw 'PREFLIGHT_RECOVERY_IS_AHEAD_OF_LIVE' }
    $task = Get-ScheduledTask -TaskName 'KammiLibraryMonitor'
    if (@($task.Actions | Where-Object Arguments -Match 'rust_service\.py.*monitor').Count -ne 1) {
        throw 'PREFLIGHT_MONITOR_TASK_MISMATCH'
    }
    $report.monitor_task_state = $task.State.ToString()
    $report.status = 'LIVE_CUTOVER_PREFLIGHT_PASS'
    $report.stage = 'COMPLETE'
} catch {
    $reason = $_.Exception.GetBaseException().Message
    $report.failure_code = if ($reason -cmatch '^[A-Z][A-Z_]{3,99}$') { $reason } else { $_.Exception.GetBaseException().GetType().Name }
    $report.failure_line = $_.InvocationInfo.ScriptLineNumber
} finally {
    $report.utc = [DateTime]::UtcNow.ToString('o')
    $data = [Text.UTF8Encoding]::new($false).GetBytes(($report | ConvertTo-Json -Depth 4) + [Environment]::NewLine)
    $output = [IO.File]::Open($receipt,'CreateNew','Write','None')
    try { $output.Write($data,0,$data.Length); $output.Flush($true) }
    finally { $output.Dispose() }
}
if ($report.status -ne 'LIVE_CUTOVER_PREFLIGHT_PASS') { exit 1 }
