#Requires -Version 5.1
#Requires -RunAsAdministrator
param(
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{64}$')][string]$ReviewSha256,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{64}$')][string]$QualificationSha256
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = 'C:\ProgramData\Kammi-Library-Custody-v03'
$monitor = Join-Path $root 'live-v01\Invoke-KammiProtectedMonitor-v03.ps1'
$writerPath = Join-Path $root 'runtime\bin\kammi-ledgerd.exe'
$master = Join-Path $root 'live-v01\master.secret'
$systemSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$port = 8765
$parent = 'sha256:f7b07c5dc7968a8d614928565575389c767208e66bd4adfd241c53902e30bc74'
$acceptance = 'sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7'
$dest = Join-Path $root 'review\e012-stage5-family0-worker-relay-qualification-custody-v01.json'
$report = [ordered]@{schema='kammi.e012.family0.worker-relay-custody.v1';status='INCOMPLETE';
    parent=$parent;stage5_execution_attempted=$false;panel_bodies_opened=$false;grants_issued=0}

function Send-CustodyRequest([string]$Method, [string]$Path, [System.Collections.IDictionary]$Body) {
    $client = [Net.Sockets.TcpClient]::new([Net.Sockets.AddressFamily]::InterNetwork)
    try {
        if (!$client.ConnectAsync([Net.IPAddress]::Loopback,$port).Wait(2500)) { throw 'E012_WRITER_CONNECT_TIMEOUT' }
        if ((Assert-ConnectedWriter $client) -ne $expectedWriter) { throw 'E012_WRITER_CHANGED' }
        $secret = [IO.File]::ReadAllText($master).Trim()
        if ($secret -cnotmatch '^[0-9a-f]{64}$') { throw 'E012_CUSTODY_CREDENTIAL_INVALID' }
        $lines = @("$Method $Path HTTP/1.0",'Host: 127.0.0.1:8765',"Authorization: Bearer $secret",'Connection: close')
        $contents = if ($Body) { [Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Depth 7 -Compress)) }
        if ($Body) { $lines += 'Content-Type: application/json',"Content-Length: $($contents.Count)" }
        $headers = [Text.Encoding]::ASCII.GetBytes((($lines + '','') -join "`r`n"))
        $stream = $client.GetStream()
        $stream.ReadTimeout = 5000
        $stream.WriteTimeout = 5000
        try { $stream.Write($headers,0,$headers.Length) }
        finally { [Array]::Clear($headers,0,$headers.Length); $secret = $null; $lines = $null }
        if ($Body) { $stream.Write([byte[]]$contents,0,$contents.Count) }
        Read-BoundedStatus $stream
    } finally { $client.Dispose() }
}

function Register-ReviewArtifact([string]$Path,[string]$Sha256,[string]$Kind) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -lt 2 -or $bytes.Length -gt 131072) { throw 'E012_PUBLIC_EVIDENCE_SIZE_LIMIT' }
    $algorithm = [Security.Cryptography.SHA256]::Create()
    try { $digest = [BitConverter]::ToString($algorithm.ComputeHash($bytes)).Replace('-','').ToLowerInvariant() }
    finally { $algorithm.Dispose() }
    if ($digest -cne $Sha256) { throw 'E012_PUBLIC_EVIDENCE_HASH_MISMATCH' }
    $body = [ordered]@{bytes_base64=[Convert]::ToBase64String($bytes);kind=$Kind;
        actor='chief-kammi';request_id="e012-family0-worker-relay-v1:$Kind`:$digest"}
    $reply = Send-CustodyRequest 'POST' '/v1/artifacts/base64' $body
    if ($reply.artifact_id -cne "sha256:$digest") { throw 'E012_PUBLIC_EVIDENCE_REGISTER_MISMATCH' }
    $reply
}

if (Test-Path -LiteralPath $dest) { throw 'E012_PUBLIC_EVIDENCE_RECEIPT_EXISTS' }
try {
    if ((Get-FileHash -LiteralPath $monitor).Hash -cne '7260B2054B1E639852291D20310989D9AF9BEC3257CF7765EBECB26A439267D8' -or
        (Get-FileHash -LiteralPath $writerPath).Hash -cne '407129CB327E4776F1A0D7F66F0F9774B243F17796E6422C26A7C848188451FC') {
        throw 'E012_PROTECTED_WRITER_IDENTITY_MISMATCH'
    }
    $ast = [Management.Automation.Language.Parser]::ParseFile($monitor,[ref]$null,[ref]$null)
    foreach ($name in 'Assert-ConnectedWriter','Read-BoundedStatus') {
        $node = $ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$false)
        . ([ScriptBlock]::Create($node.Extent.Text))
    }
    $health = Get-Content -LiteralPath (Join-Path $root 'review\live-health-v01.json') -Raw | ConvertFrom-Json
    if ($health.status -ne 'HEALTHY') { throw 'E012_PROTECTED_WRITER_UNHEALTHY' }
    $expectedWriter = [int]$health.writer_pid
    $live = Send-CustodyRequest 'GET' '/v1/status' $null
    if ($live.acceptance_identity -cne $acceptance -or $live.writer.pid -ne $expectedWriter -or $live.projection_lag -ne 0) {
        throw 'E012_PROTECTED_WRITER_NOT_ACCEPTED'
    }
    $parentLineage = Send-CustodyRequest 'GET' "/v1/seals/$parent/lineage" $null
    if ($parentLineage.root -cne $parent) { throw 'E012_PUBLIC_BINDING_PARENT_MISMATCH' }
    $report.failed_initial_start = Register-ReviewArtifact 'C:\ProgramData\Kammi-E012-Stage5-Relay-Synthetic-v02\review\host-receipt.json' '4a5c34417b3f0f84535d9e5fc326cf832c93325e66f44f6a018a9ed4495c96e9' 'e012-isolated-relay-initial-start-failure'
    $report.failed_worker_start = Register-ReviewArtifact 'C:\ProgramData\Kammi-E012-Stage5-Relay-Synthetic-v02\review\host-recovery-receipt-v01.json' 'd57ae960182a380fd417b7d4fa61ae6996143a15631cd0c9b8249d174e19725b' 'e012-isolated-relay-worker-start-failure'
    $report.failed_task_update = Register-ReviewArtifact 'C:\ProgramData\Kammi-E012-Stage5-Relay-Synthetic-v02\review\task-process-policy-v01.json' 'f9e22c8f1bc1f427fac73e30df56246b855751b41bd098b3e120f3f82eec5211' 'e012-task-process-policy-update-failure'
    $report.qualification = Register-ReviewArtifact 'C:\ProgramData\Kammi-E012-Stage5-Relay-Synthetic-v02\review\host-recovery-receipt-v02.json' $QualificationSha256 'e012-isolated-relay-synthetic-qualification'
    $report.author_denial = Register-ReviewArtifact 'D:\kammi-preservation\20261121-e012-relay-ordinary-boundary-v01.json' 'f730e6c71664508b3d31e15967ceee0656a566b8eae104f4a2a628511193ac13' 'e012-relay-ordinary-author-denial'
    $report.independent_review = Register-ReviewArtifact 'D:\kammi-preservation\20261121-e012-family0-production-relay-independent-review-v01.json' $ReviewSha256 'e012-isolated-relay-independent-review'
    $members = @($report.failed_initial_start.artifact_id,$report.failed_worker_start.artifact_id,
        $report.failed_task_update.artifact_id,$report.qualification.artifact_id,$report.author_denial.artifact_id,
        $report.independent_review.artifact_id)
    $report.seal = Send-CustodyRequest 'POST' '/v1/seals' ([ordered]@{direct_members=$members;parents=@($parent);
        actor='chief-kammi';request_id="e012-family0-worker-relay-review-seal-v1:$ReviewSha256"})
    $lineage = Send-CustodyRequest 'GET' "/v1/seals/$($report.seal.root)/lineage" $null
    if ($lineage.root -cne $report.seal.root -or @($members | Where-Object { $_ -notin $lineage.closure }).Count) {
        throw 'E012_PUBLIC_EVIDENCE_SEAL_READBACK_FAILED'
    }
    $report.status = 'SYNTHETIC_RELAY_QUALIFICATION_SEALED'
} catch {
    $caught = $_.Exception.GetBaseException()
    $report.failure_code = if ($caught.Message -cmatch '^[A-Z][A-Z_]{3,99}$') { $caught.Message } else { $caught.GetType().Name }
    $report.failure_line = $_.InvocationInfo.ScriptLineNumber
} finally {
    $report.utc = [DateTime]::UtcNow.ToString('o')
    $file = [IO.File]::Open($dest,'CreateNew','Write','None')
    try {
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes(($report | ConvertTo-Json -Depth 6) + [Environment]::NewLine)
        $file.Write($bytes,0,$bytes.Length)
        $file.Flush($true)
    } finally { $file.Dispose() }
}
if ($report.status -ne 'SYNTHETIC_RELAY_QUALIFICATION_SEALED') { exit 1 }
