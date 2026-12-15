#Requires -Version 5.1
#Requires -RunAsAdministrator
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$archive = 'C:\code land\clean-rust\program-infrastructure\kammi-v3-qualification-v01\kammi-v3-operational-qualification-evidence-v01.zip'
$archiveManifest = 'C:\code land\clean-rust\program-infrastructure\kammi-v3-qualification-v01\operational-qualification-v01\delivery-v01\EVIDENCE-MANIFEST.json'
$archiveSha = '05ed096914bfe9c99022c576514c06151b57572c3a9c4c4e0fda5c89965b8dd8'
$archiveBytes = 1471224
$archiveManifestSha = '2f421cce8c7ee652ab55ad7810212a0398a3b03dd4c846b72301b1c969cee4e1'
$writerPath = 'C:\ProgramData\Kammi-Library-Custody-v03\runtime\bin\kammi-ledgerd.exe'
$tokenPath = 'C:\ProgramData\Kammi-Library-Custody-v03\live-v01\master.secret'
$expectedWriterSha = '407129cb327e4776f1a0d7f66f0f9774b243f17796e6422c26a7c848188451fc'
$writerSid = 'S-1-5-18'
$port = 8765
$actor = 'ChiefKammi'
$importRequest = 'kammi-v3-ops-qual-package-import-v01-20261123'
$sealRequest = 'kammi-v3-ops-qual-seal-v01-20261123'
$requestPath = 'C:\code land\clean-rust\program-infrastructure\kammi-v3-qualification-v01\operational-qualification-v01\library-registration-request-v01.json'
$requestSha = 'e3f72acb6019a3d1b897531458ab38b5dc773825995f49a3b558703b33d9983b'
$requestBytes = 1078
$requestImportRequest = 'kammi-v3-ops-qual-request-import-v01-20261123'
$receiptPath = Join-Path $PSScriptRoot 'operational-qualification-registration-receipt-v01.json'
$report = [ordered]@{
    schema = 'kammi.v3.operational-qualification-registration-receipt/v01'
    operation = 'KAMMI_V3_OPERATIONAL_QUALIFICATION_SUCCESSOR_IMPORT_AND_SEAL_V01'
    started_utc = [DateTime]::UtcNow.ToString('o')
    status = 'IN_PROGRESS'
    stage = 'INITIAL_PREFLIGHT'
    archive_sha256 = $archiveSha
    archive_bytes = $archiveBytes
    archive_manifest_sha256 = $archiveManifestSha
    actor = $actor
    writer_pid = $null
    writer_image_sha256 = $null
    writer_sid = $writerSid
    server_status_verified = $false
    artifact_id = $null
    artifact_event_id = $null
    request_artifact_id = $null
    request_artifact_event_id = $null
    registration_script_artifact_id = $null
    registration_script_artifact_event_id = $null
    seal_contains_request = $false
    seal_contains_registration_script = $false
    seal_root = $null
    seal_event_id = $null
    seal_entry_count = $null
    seal_contains_archive = $false
    failure_stage = $null
    failure_type = $null
    failure_line = $null
    failure_error_id = $null
}
$token = $null
$writerPid = 0

function Assert-WriterBinding {
    $listeners = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort $port -State Listen -ErrorAction Stop)
    if ($listeners.Count -ne 1) { throw 'WRITER_LISTENER_CARDINALITY' }
    $pidValue = [int]$listeners[0].OwningProcess
    $proc = Get-CimInstance Win32_Process -Filter "ProcessId = $pidValue" -ErrorAction Stop
    if ($proc.ExecutablePath -cne $writerPath) { throw 'WRITER_IMAGE_PATH_MISMATCH' }
    $owner = Invoke-CimMethod -InputObject $proc -MethodName GetOwnerSid -ErrorAction Stop
    if ($owner.Sid -cne $writerSid) { throw 'WRITER_OWNER_SID_MISMATCH' }
    $actual = (Get-FileHash -LiteralPath $writerPath -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
    if ($actual -cne $expectedWriterSha) { throw 'WRITER_IMAGE_HASH_MISMATCH' }
    return $pidValue
}

function Open-VerifiedConnection([int]$expectedPid) {
    $client = [System.Net.Sockets.TcpClient]::new()
    $client.NoDelay = $true
    $client.ReceiveTimeout = 10000
    $client.SendTimeout = 10000
    $client.Connect([System.Net.IPAddress]::Parse('127.0.0.1'), $port)
    $clientPort = [int]$client.Client.LocalEndPoint.Port
    $deadline = [DateTime]::UtcNow.AddSeconds(5)
    $verified = $false
    do {
        $serverSide = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort $port -RemoteAddress '127.0.0.1' -RemotePort $clientPort -State Established -ErrorAction SilentlyContinue | Where-Object OwningProcess -eq $expectedPid)
        $clientSide = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort $clientPort -RemoteAddress '127.0.0.1' -RemotePort $port -State Established -ErrorAction SilentlyContinue | Where-Object OwningProcess -eq $PID)
        if ($serverSide.Count -eq 1 -and $clientSide.Count -eq 1) { $verified = $true; break }
        Start-Sleep -Milliseconds 50
    } while ([DateTime]::UtcNow -lt $deadline)
    if (-not $verified) { $client.Dispose(); throw 'ESTABLISHED_SOCKET_OWNER_MISMATCH' }
    $currentPid = Assert-WriterBinding
    if ($currentPid -ne $expectedPid) { $client.Dispose(); throw 'WRITER_PID_CHANGED' }
    return $client
}

function Read-Response([System.IO.Stream]$stream) {
    $buffer = [byte[]]::new(4096)
    $memory = [System.IO.MemoryStream]::new()
    try {
        while (($n = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) { $memory.Write($buffer, 0, $n) }
        $bytes = $memory.ToArray()
    } finally { $memory.Dispose() }
    $delimiter = [byte[]](13,10,13,10)
    $headerEnd = -1
    for ($i = 0; $i -le $bytes.Length - 4; $i++) {
        if ($bytes[$i] -eq 13 -and $bytes[$i+1] -eq 10 -and $bytes[$i+2] -eq 13 -and $bytes[$i+3] -eq 10) { $headerEnd = $i; break }
    }
    if ($headerEnd -lt 0) { throw 'HTTP_RESPONSE_HEADER_MISSING' }
    $headerText = [Text.Encoding]::ASCII.GetString($bytes, 0, $headerEnd)
    $headerLines = $headerText -split "`r`n"
    $statusParts = $headerLines[0] -split ' ', 3
    if ($statusParts.Count -lt 2) { throw 'HTTP_STATUS_LINE_INVALID' }
    $statusCode = [int]$statusParts[1]
    $headers = @{}
    foreach ($line in $headerLines | Select-Object -Skip 1) {
        $part = $line.IndexOf(':')
        if ($part -gt 0) { $headers[$line.Substring(0, $part).Trim().ToLowerInvariant()] = $line.Substring($part + 1).Trim() }
    }
    $offset = $headerEnd + 4
    $length = $bytes.Length - $offset
    $bodyBytes = [byte[]]::new($length)
    if ($length -gt 0) { [Array]::Copy($bytes, $offset, $bodyBytes, 0, $length) }
    if ($headers.ContainsKey('transfer-encoding') -and $headers['transfer-encoding'].ToLowerInvariant().Contains('chunked')) {
        $decoded = [System.IO.MemoryStream]::new()
        try {
            $cursor = 0
            while ($cursor -lt $bodyBytes.Length) {
                $lineEnd = -1
                for ($j = $cursor; $j -le $bodyBytes.Length - 2; $j++) { if ($bodyBytes[$j] -eq 13 -and $bodyBytes[$j+1] -eq 10) { $lineEnd = $j; break } }
                if ($lineEnd -lt 0) { throw 'HTTP_CHUNK_LINE_INVALID' }
                $sizeText = [Text.Encoding]::ASCII.GetString($bodyBytes, $cursor, $lineEnd - $cursor).Split(';')[0]
                $chunkSize = [Convert]::ToInt32($sizeText, 16)
                $cursor = $lineEnd + 2
                if ($chunkSize -eq 0) { break }
                if ($cursor + $chunkSize + 2 -gt $bodyBytes.Length) { throw 'HTTP_CHUNK_TRUNCATED' }
                $decoded.Write($bodyBytes, $cursor, $chunkSize)
                $cursor += $chunkSize + 2
            }
            $bodyBytes = $decoded.ToArray()
        } finally { $decoded.Dispose() }
    } elseif ($headers.ContainsKey('content-length')) {
        $declared = [int]$headers['content-length']
        if ($declared -lt 0 -or $declared -gt $bodyBytes.Length) { throw 'HTTP_BODY_LENGTH_INVALID' }
        if ($declared -ne $bodyBytes.Length) { $trimmed = [byte[]]::new($declared); if ($declared -gt 0) { [Array]::Copy($bodyBytes, 0, $trimmed, 0, $declared) }; $bodyBytes = $trimmed }
    }
    $bodyText = [Text.Encoding]::UTF8.GetString($bodyBytes)
    $json = $null
    if (-not [string]::IsNullOrWhiteSpace($bodyText)) { try { $json = $bodyText | ConvertFrom-Json -ErrorAction Stop } catch { throw 'HTTP_JSON_RESPONSE_INVALID' } }
    return [pscustomobject]@{ StatusCode=$statusCode; Json=$json }
}

function Invoke-VerifiedRequest([int]$expectedPid, [string]$method, [string]$path, [string]$body, [string]$bearer) {
    $client = Open-VerifiedConnection $expectedPid
    try {
        $stream = $client.GetStream()
        $bodyBytes = [byte[]]::new(0)
        if ($null -ne $body) { $bodyBytes = [Text.Encoding]::UTF8.GetBytes($body) }
        $request = [Text.StringBuilder]::new()
        [void]$request.Append("$method $path HTTP/1.1`r`nHost: 127.0.0.1:$port`r`nConnection: close`r`n")
        if (-not [string]::IsNullOrEmpty($bearer)) { [void]$request.Append("Authorization: Bearer $bearer`r`n") }
        if ($null -ne $body) { [void]$request.Append("Content-Type: application/json`r`nContent-Length: $($bodyBytes.Length)`r`n") }
        [void]$request.Append("`r`n")
        $headBytes = [Text.Encoding]::ASCII.GetBytes($request.ToString())
        $stream.Write($headBytes, 0, $headBytes.Length)
        if ($bodyBytes.Length -gt 0) { $stream.Write($bodyBytes, 0, $bodyBytes.Length) }
        $stream.Flush()
        return Read-Response $stream
    } finally { $client.Dispose() }
}

function Write-ReceiptCreateOnly([string]$path, $value) {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes(($value | ConvertTo-Json -Depth 8) + [Environment]::NewLine)
    $file = [IO.File]::Open($path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try { $file.Write($bytes, 0, $bytes.Length); $file.Flush($true) } finally { $file.Dispose() }
}

try {
    if (Test-Path -LiteralPath $receiptPath) { throw 'INTEGRATION_RECEIPT_ALREADY_EXISTS' }
    $zipInfo = Get-Item -LiteralPath $archive -ErrorAction Stop
    if (-not $zipInfo.PSIsContainer -and $zipInfo.Length -eq $archiveBytes -and (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant() -ceq $archiveSha) {} else { throw 'ARCHIVE_BINDING_MISMATCH' }
    if ((Get-FileHash -LiteralPath $archiveManifest -Algorithm SHA256).Hash.ToLowerInvariant() -cne $archiveManifestSha) { throw 'ARCHIVE_MANIFEST_BINDING_MISMATCH' }
    $writerPid = Assert-WriterBinding
    $report.writer_pid = $writerPid
    $report.writer_image_sha256 = $expectedWriterSha
    $report.stage = 'PROTECTED_CREDENTIAL_READ'
    if (-not (Test-Path -LiteralPath $tokenPath -PathType Leaf)) { throw 'PROTECTED_MASTER_CREDENTIAL_MISSING' }
    # First establish the exact writer endpoint on an owned loopback connection before reading or sending the bearer.
    $probe = Open-VerifiedConnection $writerPid
    $probe.Dispose()
    $token = [IO.File]::ReadAllText($tokenPath).Trim()
    if ($token -notmatch '^[A-Za-z0-9_-]{32,128}$') { throw 'PROTECTED_MASTER_CREDENTIAL_FORMAT' }
    $report.stage = 'PRE_IMPORT_AUTHENTICATED_STATUS'
    $status = Invoke-VerifiedRequest $writerPid 'GET' '/v1/status' $null $token
    if ($status.StatusCode -ne 200) { throw 'AUTHENTICATED_STATUS_REJECTED' }
    $report.server_status_verified = $true
    $report.stage = 'IMPORT_ARCHIVE'
    $importBody = [ordered]@{
        path = $archive
        expected_sha256 = "sha256:$archiveSha"
        expected_bytes = $archiveBytes
        kind = 'KammiV3OperationalQualificationEvidence'
        actor = $actor
        request_id = $importRequest
    } | ConvertTo-Json -Compress
    $import = Invoke-VerifiedRequest $writerPid 'POST' '/v1/artifacts/import-local' $importBody $token
    if ($import.StatusCode -ne 200 -or $null -eq $import.Json) { throw 'ARCHIVE_IMPORT_REJECTED' }
    if ($import.Json.byte_count -ne $archiveBytes -or $import.Json.artifact_id -cne "sha256:$archiveSha") { throw 'ARCHIVE_IMPORT_IDENTITY_MISMATCH' }
    $report.artifact_id = [string]$import.Json.artifact_id
    $report.artifact_event_id = [string]$import.Json.event_id
    $report.stage = 'IMPORT_REGISTRATION_REQUEST'
    if ((Get-Item -LiteralPath $requestPath -ErrorAction Stop).Length -ne $requestBytes -or (Get-FileHash -LiteralPath $requestPath -Algorithm SHA256).Hash.ToLowerInvariant() -cne $requestSha) { throw 'REQUEST_BINDING_MISMATCH' }
    $requestBody = [ordered]@{ path=$requestPath; expected_sha256="sha256:$requestSha"; expected_bytes=$requestBytes; kind='KammiV3OperationalQualificationRegistrationRequest'; actor=$actor; request_id=$requestImportRequest } | ConvertTo-Json -Compress
    $requestImport = Invoke-VerifiedRequest $writerPid 'POST' '/v1/artifacts/import-local' $requestBody $token
    if ($requestImport.StatusCode -ne 200 -or $null -eq $requestImport.Json) { throw 'REQUEST_IMPORT_REJECTED' }
    if ($requestImport.Json.byte_count -ne $requestBytes -or $requestImport.Json.artifact_id -cne "sha256:$requestSha") { throw 'REQUEST_IMPORT_IDENTITY_MISMATCH' }
    $report.request_artifact_id = [string]$requestImport.Json.artifact_id
    $report.request_artifact_event_id = [string]$requestImport.Json.event_id
    $report.stage = 'IMPORT_REGISTRATION_SCRIPT'
    $scriptPath = $MyInvocation.MyCommand.Path
    $scriptInfo = Get-Item -LiteralPath $scriptPath -ErrorAction Stop
    $scriptSha = (Get-FileHash -LiteralPath $scriptPath -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
    $scriptBytes = [long]$scriptInfo.Length
    $scriptImportRequest = 'kammi-v3-ops-qual-script-import-v01-20261123'
    $scriptBody = [ordered]@{
        path = $scriptPath
        expected_sha256 = "sha256:$scriptSha"
        expected_bytes = $scriptBytes
        kind = 'KammiV3OperationalQualificationRegistrationScript'
        actor = $actor
        request_id = $scriptImportRequest
    } | ConvertTo-Json -Compress
    $scriptImport = Invoke-VerifiedRequest $writerPid 'POST' '/v1/artifacts/import-local' $scriptBody $token
    if ($scriptImport.StatusCode -ne 200 -or $null -eq $scriptImport.Json) { throw 'REGISTRATION_SCRIPT_IMPORT_REJECTED' }
    if ($scriptImport.Json.byte_count -ne $scriptBytes -or $scriptImport.Json.artifact_id -cne "sha256:$scriptSha") { throw 'REGISTRATION_SCRIPT_IDENTITY_MISMATCH' }
    $report.registration_script_artifact_id = [string]$scriptImport.Json.artifact_id
    $report.registration_script_artifact_event_id = [string]$scriptImport.Json.event_id
    $report.stage = 'CREATE_CUSTODY_SEAL'
    $sealBody = [ordered]@{
        direct_members = @([string]$report.artifact_id, [string]$report.request_artifact_id, [string]$report.registration_script_artifact_id)
        parents = @('sha256:d151735992b6c6329b0a2e0be7034eccf8d30da59419bbfcd1e905966b9d7d31')
        actor = $actor
        request_id = $sealRequest
    } | ConvertTo-Json -Compress
    $seal = Invoke-VerifiedRequest $writerPid 'POST' '/v1/seals' $sealBody $token
    if ($seal.StatusCode -ne 200 -or $null -eq $seal.Json) { throw 'CUSTODY_SEAL_REJECTED' }
    $report.seal_root = [string]$seal.Json.root
    $report.seal_event_id = [string]$seal.Json.event_id
    $report.stage = 'VERIFY_SEAL_LINEAGE'
    $escapedRoot = [Uri]::EscapeDataString($report.seal_root)
    $lineage = Invoke-VerifiedRequest $writerPid 'GET' "/v1/seals/$escapedRoot/lineage" $null $token
    if ($lineage.StatusCode -ne 200 -or $null -eq $lineage.Json) { throw 'CUSTODY_LINEAGE_VERIFY_REJECTED' }
    $closure = @($lineage.Json.closure | ForEach-Object { [string]$_ })
    $report.seal_entry_count = $closure.Count
    $report.seal_contains_archive = $closure -ccontains [string]$report.artifact_id
    $report.seal_contains_request = $closure -ccontains [string]$report.request_artifact_id
    $report.seal_contains_registration_script = $closure -ccontains [string]$report.registration_script_artifact_id
    if (-not $report.seal_contains_archive -or -not $report.seal_contains_request -or -not $report.seal_contains_registration_script) { throw 'CUSTODY_LINEAGE_MEMBER_MISSING' }
    $report.status = 'LIVE_CUSTODY_EVIDENCE_AND_REQUEST_REGISTERED_AND_SEALED'
    $report.stage = 'COMPLETE'
} catch {
    $report.failure_stage = [string]$report.stage
    $report.failure_type = $_.Exception.GetType().Name
    $report.failure_line = $_.InvocationInfo.ScriptLineNumber
    $report.failure_error_id = $_.FullyQualifiedErrorId
    if ($report.artifact_id -and -not $report.seal_root) { $report.status = 'PARTIAL_ARCHIVE_IMPORTED_SEAL_PENDING' }
    elseif ($report.seal_root) { $report.status = 'SEAL_CREATED_LINEAGE_VERIFICATION_INCOMPLETE' }
    else { $report.status = 'INTEGRATION_BLOCKED_OR_FAILED' }
} finally {
    $token = $null
    $report.finished_utc = [DateTime]::UtcNow.ToString('o')
    Write-ReceiptCreateOnly $receiptPath $report
}
Write-Output ("INTEGRATION_STATUS=" + $report.status)
Write-Output ("RECEIPT_PATH=" + $receiptPath)
if ($report.seal_root) { Write-Output ("SEAL_ROOT=" + $report.seal_root) }
if ($report.failure_stage) { exit 1 }
