#Requires -Version 5.1
#Requires -RunAsAdministrator
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$preservationRoot = 'D:\kammi-preservation\bank06-dsa01-lineage-v02-20261126'
$payloadRoot = Join-Path $preservationRoot 'payload'
$archivePath = Join-Path $preservationRoot 'BANK-06-DSA01-FULL-LINEAGE-v02.zip'
$manifestPath = Join-Path $payloadRoot 'BANK-06-DSA01-ARCHIVE-MANIFEST-v02.json'
$originalBuildReceiptPath = Join-Path $preservationRoot 'BANK-06-DSA01-ARCHIVE-BUILD-RECEIPT-v02.json'
$correctedBuildReceiptPath = Join-Path $preservationRoot 'BANK-06-DSA01-ARCHIVE-BUILD-RECEIPT-v02-CORRECTED.json'
$stagingReceiptPath = Join-Path $preservationRoot 'BANK-06-DSA01-D-PAYLOAD-STAGING-RECEIPT-v01.json'
$registrationRequestPath = Join-Path $preservationRoot 'BANK-06-DSA01-REGISTRATION-REQUEST-v04.json'
$receiptPath = Join-Path $preservationRoot 'BANK-06-DSA01-REGISTRATION-EXECUTION-RECEIPT-v04.json'
$workspaceReceiptPath = Join-Path $PSScriptRoot 'BANK-06-DSA01-REGISTRATION-EXECUTION-RECEIPT-v04.json'
$writerPath = 'C:\ProgramData\Kammi-Library-Custody-v03\runtime\bin\kammi-ledgerd.exe'
$tokenPath = 'C:\ProgramData\Kammi-Library-Custody-v03\live-v01\master.secret'
$expectedWriterSha = '407129cb327e4776f1a0d7f66f0f9774b243f17796e6422c26a7c848188451fc'
$writerSid = 'S-1-5-18'
$port = 8765
$actor = 'ChiefKammi'
$parentRoot = 'sha256:28cc6971a5935969028df8fe5ae02ff1bd645bbcc0523862a0742695b504435c'
$expectedArchiveSha = '255ed36b4a397f210aab9e8bcc39b88972dac95b19e5d749da3d2d67af54daea'
$expectedArchiveBytes = 2756984L
$expectedManifestSha = 'f443641bfda3afce64a11bcfa9ddbeb2582f0c2d7897164db430fffcb82666ed'
$expectedManifestBytes = 63767L
$expectedPayloadFiles = 127

$report = [ordered]@{
    schema = 'kammi.bank06.lineage_registration_execution_receipt.v04'
    receipt_id = 'BANK06_DSA01_LINEAGE_REGISTRATION_EXECUTION_V04'
    started_utc = [DateTime]::UtcNow.ToString('o')
    status = 'IN_PROGRESS'
    stage = 'LOCAL_BINDING_PREFLIGHT'
    actor = $actor
    parent_seal_root = $parentRoot
    writer_pid = $null
    writer_image_sha256 = $null
    server_status_verified = $false
    payload_file_count = 0
    imported_count = 0
    direct_member_count = 0
    direct_member_ids = @()
    imported_artifacts = @()
    seal_root = $null
    seal_event_id = $null
    seal_closure_count = $null
    all_direct_members_in_verified_closure = $false
    v3_graph_write_performed = $false
    v3_graph_blocker = 'Current V3 token resolves to Reader role; graph_upsert_node was denied with JSON-RPC -32003.'
    failure_stage = $null
    failure_type = $null
    failure_hresult = $null
    failure_line = $null
    failure_message = $null
    completed_utc = $null
}
$token = $null
$writerPid = 0
$imports = [System.Collections.Generic.List[object]]::new()
$directMembers = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)

function Get-FileIdentity([string]$path) {
    $info = Get-Item -LiteralPath $path -Force -ErrorAction Stop
    if ($info.PSIsContainer -or ($info.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'IMPORT_SOURCE_NOT_ORDINARY_FILE' }
    return [pscustomobject]@{ Bytes=[long]$info.Length; Sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant() }
}

function Assert-FileBinding([string]$path, [string]$sha256, [long]$bytes) {
    $identity = Get-FileIdentity $path
    if ($identity.Bytes -ne $bytes -or $identity.Sha256 -cne $sha256) { throw 'LOCAL_IMPORT_FILE_BINDING_MISMATCH' }
    return $identity
}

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
    do {
        $serverSide = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort $port -RemoteAddress '127.0.0.1' -RemotePort $clientPort -State Established -ErrorAction SilentlyContinue | Where-Object OwningProcess -eq $expectedPid)
        $clientSide = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort $clientPort -RemoteAddress '127.0.0.1' -RemotePort $port -State Established -ErrorAction SilentlyContinue | Where-Object OwningProcess -eq $PID)
        if ($serverSide.Count -eq 1 -and $clientSide.Count -eq 1) { break }
        Start-Sleep -Milliseconds 50
    } while ([DateTime]::UtcNow -lt $deadline)
    if ($serverSide.Count -ne 1 -or $clientSide.Count -ne 1) { $client.Dispose(); throw 'ESTABLISHED_SOCKET_OWNER_MISMATCH' }
    if ((Assert-WriterBinding) -ne $expectedPid) { $client.Dispose(); throw 'WRITER_PID_CHANGED' }
    return $client
}

function Read-Response([System.IO.Stream]$stream) {
    $buffer = [byte[]]::new(8192)
    $memory = [System.IO.MemoryStream]::new()
    try { while (($n = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) { $memory.Write($buffer, 0, $n) }; $bytes = $memory.ToArray() }
    finally { $memory.Dispose() }
    $headerEnd = -1
    for ($i = 0; $i -le $bytes.Length - 4; $i++) { if ($bytes[$i] -eq 13 -and $bytes[$i+1] -eq 10 -and $bytes[$i+2] -eq 13 -and $bytes[$i+3] -eq 10) { $headerEnd = $i; break } }
    if ($headerEnd -lt 0) { throw 'HTTP_RESPONSE_HEADER_MISSING' }
    $headerLines = [Text.Encoding]::ASCII.GetString($bytes, 0, $headerEnd) -split "`r`n"
    $statusParts = $headerLines[0] -split ' ', 3
    if ($statusParts.Count -lt 2) { throw 'HTTP_STATUS_LINE_INVALID' }
    $statusCode = [int]$statusParts[1]
    $headers = @{}
    foreach ($line in ($headerLines | Select-Object -Skip 1)) { $i = $line.IndexOf(':'); if ($i -gt 0) { $headers[$line.Substring(0,$i).Trim().ToLowerInvariant()] = $line.Substring($i+1).Trim() } }
    $offset = $headerEnd + 4
    $bodyLength = $bytes.Length - $offset
    $bodyBytes = [byte[]]::new($bodyLength)
    if ($bodyLength -gt 0) { [Array]::Copy($bytes, $offset, $bodyBytes, 0, $bodyLength) }
    if ($headers.ContainsKey('transfer-encoding') -and $headers['transfer-encoding'].ToLowerInvariant().Contains('chunked')) {
        $decoded = [IO.MemoryStream]::new()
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
                if ($chunkSize -lt 0 -or $cursor + $chunkSize + 2 -gt $bodyBytes.Length) { throw 'HTTP_CHUNK_TRUNCATED' }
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
    $body = [Text.Encoding]::UTF8.GetString($bodyBytes)
    $json = $null
    if (-not [string]::IsNullOrWhiteSpace($body)) { $json = $body | ConvertFrom-Json -ErrorAction Stop }
    return [pscustomobject]@{ StatusCode=$statusCode; Json=$json }
}

function Invoke-VerifiedRequest([int]$expectedPid, [string]$method, [string]$path, [string]$body, [string]$bearer) {
    $client = Open-VerifiedConnection $expectedPid
    try {
        $stream = $client.GetStream()
        $bodyBytes = [byte[]]::new(0)
        if ($null -ne $body) { $bodyBytes = [Text.Encoding]::UTF8.GetBytes($body) }
        $head = [Text.StringBuilder]::new()
        [void]$head.Append("$method $path HTTP/1.1`r`nHost: 127.0.0.1:$port`r`nConnection: close`r`nAuthorization: Bearer $bearer`r`n")
        if ($null -ne $body) { [void]$head.Append("Content-Type: application/json`r`nContent-Length: $($bodyBytes.Length)`r`n") }
        [void]$head.Append("`r`n")
        $headerBytes = [Text.Encoding]::ASCII.GetBytes($head.ToString())
        $stream.Write($headerBytes, 0, $headerBytes.Length)
        if ($bodyBytes.Length -gt 0) { $stream.Write($bodyBytes, 0, $bodyBytes.Length) }
        $stream.Flush()
        return Read-Response $stream
    } finally { $client.Dispose() }
}

function Import-LocalFile([string]$path, [string]$expectedSha, [long]$expectedBytes, [string]$kind, [string]$requestId) {
    $body = [ordered]@{ path=$path; expected_sha256="sha256:$expectedSha"; expected_bytes=$expectedBytes; kind=$kind; actor=$actor; request_id=$requestId } | ConvertTo-Json -Compress
    $response = Invoke-VerifiedRequest $writerPid 'POST' '/v1/artifacts/import-local' $body $token
    if ($response.StatusCode -ne 200 -or $null -eq $response.Json) { throw "IMPORT_REJECTED_STATUS_$($response.StatusCode)" }
    if ([string]$response.Json.artifact_id -cne "sha256:$expectedSha" -or [long]$response.Json.byte_count -ne $expectedBytes) { throw 'IMPORTED_ARTIFACT_IDENTITY_MISMATCH' }
    [void]$directMembers.Add([string]$response.Json.artifact_id)
    $imports.Add([ordered]@{ path=$path; kind=$kind; request_id=$requestId; artifact_id=[string]$response.Json.artifact_id; event_id=[string]$response.Json.event_id; bytes=$expectedBytes; sha256=$expectedSha })
}

function Write-ReceiptCreateOnly([string]$path, $value) {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes(($value | ConvertTo-Json -Depth 12) + [Environment]::NewLine)
    $file = [IO.File]::Open($path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try { $file.Write($bytes, 0, $bytes.Length); $file.Flush($true) } finally { $file.Dispose() }
}

try {
    if ((Test-Path -LiteralPath $receiptPath -PathType Leaf) -or (Test-Path -LiteralPath $workspaceReceiptPath -PathType Leaf)) { throw 'REGISTRATION_RECEIPT_ALREADY_EXISTS' }
    $request = Get-Content -LiteralPath $registrationRequestPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if ($request.schema -cne 'kammi.bank06.lineage_registration_request.v04' -or $request.parent_seal_root -cne $parentRoot) { throw 'REGISTRATION_REQUEST_IDENTITY_MISMATCH' }
    if ($request.payload_file_count -ne $expectedPayloadFiles -or $request.archive_sha256 -cne $expectedArchiveSha -or $request.manifest_sha256 -cne $expectedManifestSha) { throw 'REGISTRATION_REQUEST_BINDING_MISMATCH' }
    if ((Get-FileIdentity $PSCommandPath).Sha256 -cne $request.registration_script_sha256) { throw 'REGISTRATION_SCRIPT_HASH_MISMATCH' }
    $manifestIdentity = Assert-FileBinding $manifestPath $expectedManifestSha $expectedManifestBytes
    $archiveIdentity = Assert-FileBinding $archivePath $expectedArchiveSha $expectedArchiveBytes
    $manifest = Get-Content -LiteralPath $manifestPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if ($manifest.payload_file_count -ne $expectedPayloadFiles -or @($manifest.files).Count -ne $expectedPayloadFiles) { throw 'PAYLOAD_MANIFEST_COUNT_MISMATCH' }
    if ($request.payload_files.Count -ne $expectedPayloadFiles) { throw 'REQUEST_FILE_PLAN_COUNT_MISMATCH' }
    $manifestByPath = @{}
    foreach ($entry in $manifest.files) { $manifestByPath[[string]$entry.path] = $entry }
    foreach ($entry in $request.payload_files) {
        $boundEntry = $manifestByPath[[string]$entry.path]
        if ($null -eq $boundEntry -or [string]$boundEntry.sha256 -cne [string]$entry.sha256 -or [long]$boundEntry.bytes -ne [long]$entry.bytes) { throw 'REQUEST_FILE_PLAN_DIFFERS_FROM_MANIFEST' }
    }
    $report.payload_file_count = $expectedPayloadFiles
    $report.stage = 'VERIFY_ALL_LOCAL_PAYLOAD_FILES'
    foreach ($entry in $manifest.files) {
        $relative = ([string]$entry.path -replace '/', '\')
        $path = [IO.Path]::GetFullPath((Join-Path $payloadRoot $relative))
        if (-not $path.StartsWith(($payloadRoot.TrimEnd('\') + '\'), [StringComparison]::OrdinalIgnoreCase)) { throw 'PAYLOAD_PATH_ESCAPES_ROOT' }
        [void](Assert-FileBinding $path ([string]$entry.sha256) ([long]$entry.bytes))
    }
    foreach ($extra in $request.additional_artifacts) {
        [void](Assert-FileBinding ([string]$extra.path) ([string]$extra.sha256) ([long]$extra.bytes))
    }
    $stageReceipt = Get-Content -LiteralPath $stagingReceiptPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if ($stageReceipt.status -cne 'D_PRESERVATION_PAYLOAD_COPY_VERIFIED' -or $stageReceipt.regular_files -ne 128 -or -not $stageReceipt.all_source_to_destination_sha256_matches) { throw 'D_PRESERVATION_STAGING_RECEIPT_INVALID' }

    $writerPid = Assert-WriterBinding
    $report.writer_pid = $writerPid
    $report.writer_image_sha256 = $expectedWriterSha
    $report.stage = 'PROTECTED_CREDENTIAL_READ'
    if (-not (Test-Path -LiteralPath $tokenPath -PathType Leaf)) { throw 'PROTECTED_MASTER_CREDENTIAL_MISSING' }
    $probe = Open-VerifiedConnection $writerPid
    $probe.Dispose()
    $token = [IO.File]::ReadAllText($tokenPath).Trim()
    if ($token -notmatch '^[A-Za-z0-9_-]{32,128}$') { throw 'PROTECTED_MASTER_CREDENTIAL_FORMAT' }
    $report.stage = 'AUTHENTICATED_STATUS'
    $status = Invoke-VerifiedRequest $writerPid 'GET' '/v1/status' $null $token
    if ($null -eq $status) { throw 'AUTHENTICATED_STATUS_RESPONSE_OBJECT_NULL' }
    if ($null -eq $status.PSObject.Properties['StatusCode']) { throw 'AUTHENTICATED_STATUS_CODE_FIELD_MISSING' }
    if ($status.StatusCode -ne 200 -or $null -eq $status.Json) { throw 'AUTHENTICATED_STATUS_REJECTED' }
    $report.server_status_verified = $true

    $report.stage = 'IMPORT_INDIVIDUAL_LINEAGE_FILES'
    foreach ($entry in $request.payload_files) {
        $relative = ([string]$entry.path -replace '/', '\')
        $path = [IO.Path]::GetFullPath((Join-Path $payloadRoot $relative))
        Import-LocalFile $path ([string]$entry.sha256) ([long]$entry.bytes) 'Bank06LineageArtifact' ([string]$entry.request_id)
    }
    $report.stage = 'IMPORT_ARCHIVE_AND_REGISTRATION_EVIDENCE'
    foreach ($extra in $request.additional_artifacts) {
        Import-LocalFile ([string]$extra.path) ([string]$extra.sha256) ([long]$extra.bytes) ([string]$extra.kind) ([string]$extra.request_id)
    }
    $report.stage = 'IMPORT_REGISTRATION_REQUEST'
    $requestIdentity = Get-FileIdentity $registrationRequestPath
    Import-LocalFile $registrationRequestPath $requestIdentity.Sha256 $requestIdentity.Bytes 'Bank06LineageRegistrationRequest' ([string]$request.registration_request_import_id)
    $report.imported_artifacts = @($imports.ToArray())
    $report.imported_count = $imports.Count
    $report.direct_member_ids = @($directMembers | Sort-Object)
    $report.direct_member_count = $directMembers.Count

    $report.stage = 'CREATE_SUCCESSOR_SEAL'
    $sealBody = [ordered]@{
        direct_members = @($directMembers | Sort-Object)
        parents = @($parentRoot)
        actor = $actor
        request_id = [string]$request.seal_request_id
    } | ConvertTo-Json -Compress -Depth 6
    $seal = Invoke-VerifiedRequest $writerPid 'POST' '/v1/seals' $sealBody $token
    if ($seal.StatusCode -ne 200 -or $null -eq $seal.Json) { throw 'SUCCESSOR_SEAL_REJECTED' }
    $report.seal_root = [string]$seal.Json.root
    $report.seal_event_id = [string]$seal.Json.event_id

    $report.stage = 'VERIFY_SEAL_LINEAGE'
    $escapedRoot = [Uri]::EscapeDataString($report.seal_root)
    $lineage = Invoke-VerifiedRequest $writerPid 'GET' "/v1/seals/$escapedRoot/lineage" $null $token
    if ($lineage.StatusCode -ne 200 -or $null -eq $lineage.Json) { throw 'SUCCESSOR_LINEAGE_READBACK_REJECTED' }
    $closure = @($lineage.Json.closure | ForEach-Object { [string]$_ })
    $closureSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($id in $closure) { [void]$closureSet.Add($id) }
    $allPresent = $true
    foreach ($id in $directMembers) { if (-not $closureSet.Contains($id)) { $allPresent = $false; break } }
    $report.seal_closure_count = $closure.Count
    $report.all_direct_members_in_verified_closure = $allPresent
    if (-not $allPresent) { throw 'SUCCESSOR_LINEAGE_MISSING_DIRECT_MEMBER' }
    $report.status = 'BANK06_LINEAGE_FILES_AND_ARCHIVE_REGISTERED_AND_SEALED'
    $report.stage = 'COMPLETE'
} catch {
    $report.failure_stage = [string]$report.stage
    $report.failure_type = $_.Exception.GetType().Name
    $report.failure_hresult = ('0x{0:X8}' -f $_.Exception.HResult)
    $report.failure_line = $_.InvocationInfo.ScriptLineNumber
    $message = [string]$_.Exception.Message
    if (-not [string]::IsNullOrEmpty($token)) { $message = $message.Replace($token, '[REDACTED]') }
    if ($message.Length -gt 240) { $message = $message.Substring(0, 240) }
    $report.failure_message = $message
    if ($imports.Count -gt 0 -and -not $report.seal_root) { $report.status = 'PARTIAL_LINEAGE_IMPORT_SEAL_PENDING' }
    elseif ($report.seal_root) { $report.status = 'SEAL_CREATED_LINEAGE_VERIFICATION_INCOMPLETE' }
    else { $report.status = 'LINEAGE_REGISTRATION_BLOCKED_OR_FAILED' }
} finally {
    $report.completed_utc = [DateTime]::UtcNow.ToString('o')
    $report.imported_count = $imports.Count
    $report.imported_artifacts = @($imports.ToArray())
    $report.direct_member_ids = @($directMembers | Sort-Object)
    $report.direct_member_count = $directMembers.Count
    $token = $null
    if (-not (Test-Path -LiteralPath $receiptPath -PathType Leaf)) { Write-ReceiptCreateOnly $receiptPath $report }
    if (-not (Test-Path -LiteralPath $workspaceReceiptPath -PathType Leaf)) { Write-ReceiptCreateOnly $workspaceReceiptPath $report }
}

if ($report.status -cne 'BANK06_LINEAGE_FILES_AND_ARCHIVE_REGISTERED_AND_SEALED') {
    $report | ConvertTo-Json -Depth 12
    exit 1
}
$report | ConvertTo-Json -Depth 12
