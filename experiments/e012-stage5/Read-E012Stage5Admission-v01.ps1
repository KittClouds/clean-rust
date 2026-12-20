#Requires -Version 5.1
#Requires -RunAsAdministrator
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = 'C:\ProgramData\Kammi-Library-Custody-v03'
$review = Join-Path $root 'review'
$live = Join-Path $root 'live-v01'
$monitor = Join-Path $live 'Invoke-KammiProtectedMonitor-v03.ps1'
$writerPath = Join-Path $root 'runtime\bin\kammi-ledgerd.exe'
$master = Join-Path $live 'master.secret'
$systemSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$port = 8765
$run = 'rdc.e012.pc.family0.stage5.v1'
$seal = 'sha256:40a671e4ac76ca98973180fb7a3b2ceb6e3a4007287c9ba7004ffcc8447fa868'
$publicBinding = 'sha256:aedacc233dcf782af150ac1e9c436a84131004db746f3ab8190a09af3dec4b8a'
$ids = @(
    'bea451c31f077e5d130a969af322d7cd',
    '945b957329a25fd9f17c88d0475f3ea1',
    '0853c564a8856a6a2aec1abf73c663a0',
    'e746771b06dcc6b36232b3bcafd215a6'
)

function Read-AdmissionRecord([string]$Path) {
    $client = [Net.Sockets.TcpClient]::new([Net.Sockets.AddressFamily]::InterNetwork)
    try {
        if (!$client.ConnectAsync([Net.IPAddress]::Loopback,$port).Wait(2500)) {
            throw 'ADMISSION_CONNECT_TIMEOUT'
        }
        $observed = Assert-ConnectedWriter $client
        if ($observed -ne $expectedWriter) { throw 'ADMISSION_WRITER_CHANGED' }
        $secret = [IO.File]::ReadAllText($master).Trim()
        if ($secret -cnotmatch '^[0-9a-f]{64}$') { throw 'ADMISSION_SECRET_FORMAT_MISMATCH' }
        $lines = @("GET $Path HTTP/1.0",'Host: 127.0.0.1:8765',"Authorization: Bearer $secret",'Connection: close','','')
        $request = [Text.Encoding]::ASCII.GetBytes(($lines -join [Environment]::NewLine))
        $stream = $client.GetStream()
        $stream.ReadTimeout = 5000
        $stream.WriteTimeout = 5000
        try { $stream.Write($request,0,$request.Length) }
        finally { [Array]::Clear($request,0,$request.Length); $secret = $null }
        Read-BoundedStatus $stream
    } finally { $client.Dispose() }
}

$report = [ordered]@{
    schema='kammi.e012-stage5-admission.v1'
    status='ADMISSION_METADATA_INCOMPLETE'
    run_id=$run
    owner_authorization='E012 Stage 5 owner directive, 2026-11-21'
    protected_execution_attempted=$false
    protected_content_opened=$false
    grants_issued_by_probe=0
}
try {
    if ((Get-FileHash -LiteralPath $monitor).Hash -ne '7260B2054B1E639852291D20310989D9AF9BEC3257CF7765EBECB26A439267D8') {
        throw 'ADMISSION_MONITOR_HASH_MISMATCH'
    }
    if ((Get-FileHash -LiteralPath $writerPath).Hash -ne '407129CB327E4776F1A0D7F66F0F9774B243F17796E6422C26A7C848188451FC') {
        throw 'ADMISSION_WRITER_IMAGE_MISMATCH'
    }
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($monitor,[ref]$null,[ref]$null)
    foreach ($name in 'Assert-ConnectedWriter','Read-BoundedStatus') {
        $helper = $ast.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name},$false)
        . ([ScriptBlock]::Create($helper.Extent.Text))
    }
    $closeout = Get-Content -Raw -LiteralPath (Join-Path $review 'live-cutover-receipt-v03.json') | ConvertFrom-Json
    if ($closeout.status -ne 'LIVE_CUTOVER_SYSTEM_CHECKS_PASS') { throw 'ADMISSION_CUSTODY_NOT_VERIFIED' }
    $publicHealth = Get-Content -Raw -LiteralPath (Join-Path $review 'live-health-v01.json') | ConvertFrom-Json
    if ($publicHealth.status -ne 'HEALTHY') { throw 'ADMISSION_PROTECTED_MONITOR_UNHEALTHY' }
    $expectedWriter = [int]$publicHealth.writer_pid
    $s = Read-AdmissionRecord '/v1/status'
    if ($s.writer.pid -ne $expectedWriter -or $s.flight_gate -ne 'OPEN' -or $s.projection_lag -ne 0 -or
        $s.acceptance_identity -ne 'sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7') {
        throw 'ADMISSION_LIVE_ACCEPTANCE_MISMATCH'
    }
    $report.writer_pid = $expectedWriter
    $report.live_journal_head = $s.journal_head
    $report.live_journal_events = $s.journal_events
    $lineage = Read-AdmissionRecord "/v1/seals/$seal/lineage"
    if ($lineage.root -ne $seal -or $publicBinding -notin $lineage.closure) { throw 'ADMISSION_PUBLIC_BINDING_NOT_IN_SEAL' }
    $report.public_binding_artifact = $publicBinding
    $report.public_binding_seal = $seal
    $history = Read-AdmissionRecord "/v1/runs/$run/history/summary"
    $report.run_summary = [ordered]@{
        current_heads = @($history.heads).Count
        other_attempts = @($history.other_attempts).Count
        stopped_attempts = @($history.stopped_attempts).Count
        contact_assertions = @($history.contact_assertions).Count
    }
    $report.panels = @(
        foreach ($id in $ids) {
            $panelId = "rdc.e012.stage5.family0.$id"
            $exposure = Read-AdmissionRecord "/v1/panels/$panelId/exposure"
            if ($exposure.panel_id -ne $panelId) { throw 'ADMISSION_PANEL_IDENTITY_MISMATCH' }
            [ordered]@{panel_id=$panelId; recorded_openings=$exposure.count; recorded_denials=@($exposure.denials).Count}
        }
    )
    $report.status = 'STAGE5_ADMISSION_METADATA_VERIFIED'
} catch {
    $message = $_.Exception.GetBaseException().Message
    $report.failure_code = if ($message -cmatch '^[A-Z][A-Z_]{3,99}$') { $message } else { $_.Exception.GetBaseException().GetType().Name }
} finally {
    $report.utc = [DateTime]::UtcNow.ToString('o')
    $outPath = Join-Path $review 'e012-stage5-admission-metadata-v01.json'
    $writer = [IO.File]::Open($outPath,'CreateNew','Write','None')
    try {
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes(($report | ConvertTo-Json -Depth 6) + [Environment]::NewLine)
        $writer.Write($bytes,0,$bytes.Length)
        $writer.Flush($true)
    } finally { $writer.Dispose() }
}
if ($report.status -ne 'STAGE5_ADMISSION_METADATA_VERIFIED') { exit 1 }
