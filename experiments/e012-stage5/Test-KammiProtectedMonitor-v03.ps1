Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Import only the pure parser and projection. The deployed script entry point stays dormant.
$source = Join-Path $PSScriptRoot 'Invoke-KammiProtectedMonitor-v03.ps1'
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($source, [ref]$null, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw 'Monitor source did not parse' }
$definitions = $ast.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -in 'Read-BoundedStatus', 'ConvertTo-HealthStatus'
}, $false)
if ($definitions.Count -ne 2) { throw 'Required monitor functions are absent' }
foreach ($definition in $definitions) { . ([ScriptBlock]::Create($definition.Extent.Text)) }

$expectedAcceptance = 'sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7'
$crlf = [string][char]13 + [char]10
$fixture = [ordered]@{
    writer = @{pid = 42}
    journal_events = 15786
    projection_lag = 0
    journal_head = 'sha256:' + ('a' * 64)
    memory = @{journal_head = 'sha256:' + ('b' * 64)}
    acceptance_identity = $expectedAcceptance
    flight_gate = 'OPEN'
    unexpected = 'synthetic-private-canary'
}

function Parse-Response([string]$StatusLine, [string[]]$Headers, [string]$Body) {
    $encoded = [Text.Encoding]::UTF8.GetBytes((@($StatusLine) + $Headers + @('', '') -join $crlf) + $Body)
    $stream = [IO.MemoryStream]::new($encoded)
    try { Read-BoundedStatus $stream }
    finally { $stream.Dispose() }
}

function Assert-Failure([scriptblock]$Action, [string]$Reason) {
    $caught = $null
    try { $null = & $Action }
    catch { $caught = $_.Exception.GetBaseException().Message }
    if ($caught -cne $Reason) { throw "Unexpected disposition for $Reason" }
}

$body = $fixture | ConvertTo-Json -Compress -Depth 3
$length = [Text.Encoding]::UTF8.GetByteCount($body)
$parsed = Parse-Response 'HTTP/1.0 200 OK' "Content-Length: $length" $body
$projection = ConvertTo-HealthStatus $parsed 42
if ($projection.status -ne 'HEALTHY' -or $projection.journal_events -ne 15786 -or
    ($projection | ConvertTo-Json -Compress) -match 'synthetic-private-canary') {
    throw 'Health projection did not match fixture'
}

$parsed.flight_gate = 'unrecognized-gate'
if ((ConvertTo-HealthStatus $parsed 42).status -ne 'NOT_READY' -or
    (ConvertTo-HealthStatus $parsed 42).gate -ne 'CLOSED') { throw 'Gate was not bounded' }
$parsed.flight_gate = 'OPEN'
$parsed.projection_lag = 1
if ((ConvertTo-HealthStatus $parsed 42).status -ne 'NOT_READY') { throw 'Lag was accepted' }
$parsed.projection_lag = 0

Assert-Failure { ConvertTo-HealthStatus $parsed 43 } 'STATUS_IDENTITY_MISMATCH'
$parsed.acceptance_identity = 'sha256:' + ('c' * 64)
Assert-Failure { ConvertTo-HealthStatus $parsed 42 } 'STATUS_IDENTITY_MISMATCH'
$parsed.acceptance_identity = $expectedAcceptance
$parsed.journal_head = @{value = 'invalid'}
Assert-Failure { ConvertTo-HealthStatus $parsed 42 } 'STATUS_IDENTITY_MISMATCH'

Assert-Failure { Parse-Response 'HTTP/1.0 401 Unauthorized' 'Content-Length: 0' '' } 'STATUS_AUTH_REJECTED'
Assert-Failure { Parse-Response 'HTTP/1.0 302 Found' 'Content-Length: 0' '' } 'INVALID_STATUS_RESPONSE'
Assert-Failure { Parse-Response 'HTTP/1.0 200 OK' 'Content-Length: 10' '{}' } 'INVALID_STATUS_RESPONSE'
Assert-Failure { Parse-Response 'HTTP/1.0 200 OK' 'Content-Length: 65537' '{}' } 'INVALID_STATUS_RESPONSE'
Assert-Failure { Parse-Response 'HTTP/1.0 200 OK' @('Content-Length: 2', 'Content-Length: 2') '{}' } 'INVALID_STATUS_RESPONSE'
Assert-Failure { Parse-Response 'HTTP/1.0 200 OK' @('Content-Length: 2', 'Transfer-Encoding: chunked') '{}' } 'INVALID_STATUS_RESPONSE'
Assert-Failure { Parse-Response 'HTTP/1.0 200 OK' ('X-Fill: ' + ('a' * 8192)) '{}' } 'INVALID_STATUS_RESPONSE'

$pending = $body | ConvertFrom-Json
$pending.acceptance_identity = $null
$pending.flight_gate = 'CLOSED_PENDING_ACCEPTANCE'
if ((ConvertTo-HealthStatus $pending 42).status -ne 'NOT_READY') { throw 'Pending fixture was not projected' }
$pending.flight_gate = 'OPEN'
Assert-Failure { ConvertTo-HealthStatus $pending 42 } 'STATUS_IDENTITY_MISMATCH'

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('KammiMonitorTest-' + [Guid]::NewGuid().ToString('N'))
$null = [IO.Directory]::CreateDirectory($tempRoot)
$fresh = Join-Path $tempRoot 'fresh.json'
$prior = Join-Path $tempRoot 'prior.json'
try {
    [IO.File]::WriteAllText($fresh, 'new')
    [IO.File]::WriteAllText($prior, 'old')
    [IO.File]::Replace($fresh, $prior, [NullString]::Value)
    if ([IO.File]::Exists($fresh) -or [IO.File]::ReadAllText($prior) -ne 'new') {
        throw 'Atomic health replacement failed'
    }
} finally {
    [IO.File]::Delete($fresh)
    [IO.File]::Delete($prior)
    [IO.Directory]::Delete($tempRoot)
}

'16 offline monitor assertions passed'
