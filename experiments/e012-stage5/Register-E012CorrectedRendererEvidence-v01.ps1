#Requires -Version 5.1
#Requires -RunAsAdministrator
param(
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{64}$')][string]$ReviewSha256,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{64}$')][string]$BuildSha256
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
$dest = Join-Path $root 'review\e012-stage5-family0-corrected-render-custody-v01.json'
$report = [ordered]@{schema='kammi.e012.family0.corrected-render-custody.v1';status='INCOMPLETE';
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
        actor='chief-kammi';request_id="e012-family0-corrected-render-v1:$Kind`:$digest"}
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
    $report.diagnostic = Register-ReviewArtifact 'D:\kammi-preservation\e012-large-startup-diagnostic-v01\receipt.json' '4ae902d7e8c9e5c640a13813210dece8ca57e60fa8e621ce83662591b341c565' 'e012-large-startup-diagnostic'
    $report.build = Register-ReviewArtifact 'D:\kammi-preservation\e012-prism-render-only-v01\build-identity.json' $BuildSha256 'e012-corrected-render-build'
    $report.guard_smoke = Register-ReviewArtifact 'D:\kammi-preservation\e012-prism-render-only-v01\guard-smoke\run-v02.log' 'c0f4de8367f5a887621e46a340aa91be60f116bb05ab47d9576423df6f740a50' 'e012-decode-guard-smoke'
    $report.initial_render_attempt = Register-ReviewArtifact 'D:\kammi-preservation\e012-family0-corrected-prism-render-v01\receipt.json' 'b333491c0b4abcd55809449a0905d2a3917d278a510beba927d12a48aa397ce2' 'e012-initial-corrected-render-attempt'
    $report.render = Register-ReviewArtifact 'D:\kammi-preservation\e012-family0-corrected-prism-render-v02\receipt.json' '8e65162898795ee54572410479a136b0dd7ff2527bde78612b6749e5b78e0f7b' 'e012-corrected-render-receipt'
    $report.independent_review = Register-ReviewArtifact 'D:\kammi-preservation\20261121-e012-family0-corrected-prism-independent-review-v01.json' $ReviewSha256 'e012-corrected-render-review'
    $members = @($report.diagnostic.artifact_id,$report.build.artifact_id,$report.guard_smoke.artifact_id,
        $report.initial_render_attempt.artifact_id,$report.render.artifact_id,$report.independent_review.artifact_id)
    $report.seal = Send-CustodyRequest 'POST' '/v1/seals' ([ordered]@{direct_members=$members;parents=@($parent);
        actor='chief-kammi';request_id="e012-family0-corrected-render-review-seal-v1:$ReviewSha256"})
    $lineage = Send-CustodyRequest 'GET' "/v1/seals/$($report.seal.root)/lineage" $null
    if ($lineage.root -cne $report.seal.root -or @($members | Where-Object { $_ -notin $lineage.closure }).Count) {
        throw 'E012_PUBLIC_EVIDENCE_SEAL_READBACK_FAILED'
    }
    $report.status = 'PUBLIC_RENDER_EVIDENCE_SEALED'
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
if ($report.status -ne 'PUBLIC_RENDER_EVIDENCE_SEALED') { exit 1 }
