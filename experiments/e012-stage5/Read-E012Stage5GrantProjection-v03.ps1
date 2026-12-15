#Requires -Version 5.1
#Requires -RunAsAdministrator
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = 'C:\ProgramData\Kammi-Library-Custody-v03'
$review = Join-Path $root 'review'
$journal = Join-Path $root 'live-v01\store\journal\main'
$run = 'rdc.e012.pc.family0.stage5.v1'
$evidence = Join-Path $review 'e012-stage5-admission-metadata-v01.json'
$known = @('RunCreated','GrantIssued','GrantRevoked','SpecBound','SealVerifiedForRun',
    'AuthorizationIssued','AuthorizationDenied','LeaseGranted','AttemptStarted','PanelRegistered')
$tag = [Text.Encoding]::ASCII.GetBytes("kammi-event-v1" + [char]0)
$utf8 = [Text.UTF8Encoding]::new($false,$true)
$scopeMarker = '"run_id":"' + $run + '"'
$sha = [Security.Cryptography.SHA256]::Create()

function ShaId([byte[]]$bytes) {
    'sha256:' + [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
}

function Read-Exact([IO.BinaryReader]$reader,[int]$count) {
    $bytes = $reader.ReadBytes($count)
    if ($bytes.Length -ne $count) { throw 'GRANT_PROJECTION_TRUNCATED_FRAME' }
    return ,$bytes
}

$report = [ordered]@{schema='kammi.e012-stage5-grant-projection.v3';status='GRANT_PROJECTION_INCOMPLETE';
    run_id=$run;read_only=$true;protected_artifact_bodies_opened=$false}
try {
    $binding = Get-Content -Raw -LiteralPath $evidence | ConvertFrom-Json
    if ($binding.status -ne 'STAGE5_ADMISSION_METADATA_VERIFIED' -or $binding.run_id -ne $run) {
        throw 'GRANT_PROJECTION_ADMISSION_MISMATCH'
    }
    $health = Get-Content -Raw -LiteralPath (Join-Path $review 'live-health-v01.json') | ConvertFrom-Json
    if ($health.status -ne 'HEALTHY' -or $health.journal_head -ne $binding.live_journal_head -or
        $health.journal_events -ne $binding.live_journal_events) { throw 'GRANT_PROJECTION_HEAD_CHANGED' }
    $panelIds = @($binding.panels | ForEach-Object { $_.panel_id })
    if ($panelIds.Count -ne 4 -or @($panelIds | Select-Object -Unique).Count -ne 4) {
        throw 'GRANT_PROJECTION_PANEL_SCOPE_MISMATCH'
    }
    $panels = [Collections.Generic.List[object]]::new()
    $seq = [long]0
    $head = 'sha256:' + ('0' * 64)
    $scopedRecords = [Collections.Generic.List[object]]::new()
    $afterBoundHead = $false
    $files = @(Get-ChildItem -LiteralPath $journal -File -Filter 'seg-*.seg' | Sort-Object Name)
    if ($files.Count -eq 0) { throw 'GRANT_PROJECTION_JOURNAL_MISSING' }
    foreach ($segment in $files) {
        if ($segment.Name -cnotmatch '^seg-[0-9]{8}\.seg$' -or $segment.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw 'GRANT_PROJECTION_SEGMENT_IDENTITY'
        }
        $stream = [IO.File]::Open($segment.FullName,'Open','Read',
            ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
        $reader = [IO.BinaryReader]::new($stream)
        try {
            $header = $utf8.GetString((Read-Exact $reader 8))
            if ($header -cne 'KMJSEG02' -or $reader.ReadUInt64() -ne ($seq + 1)) { throw 'GRANT_PROJECTION_SEGMENT_HEADER' }
            while ($stream.Position -lt $stream.Length) {
                if ($seq -eq $health.journal_events) { $afterBoundHead = $true; break }
                $len = [long]$reader.ReadUInt32()
                $dataStart = $stream.Position
                if ($len -lt 6 -or ($dataStart + $len + 32) -gt $stream.Length -or $reader.ReadByte() -ne 1) {
                    throw 'GRANT_PROJECTION_INVALID_FRAME'
                }
                $elen = [int]$reader.ReadUInt32()
                if ($elen -lt 1 -or $elen -gt 1048576 -or $elen -gt ($len - 5)) { throw 'GRANT_PROJECTION_ENVELOPE_SIZE' }
                $event = Read-Exact $reader $elen
                $envelope = ConvertFrom-Json -InputObject $utf8.GetString($event)
                $seq++
                if ($envelope.schema -cne 'KAMMI_EVENT_V1' -or $envelope.seq -ne $seq -or $envelope.prev -cne $head) {
                    throw 'GRANT_PROJECTION_EVENT_CHAIN'
                }
                $head = ShaId ([byte[]]($tag + $event))
                if ($envelope.type -cin $known) {
                    $remaining = $len - 5 - $elen
                    if ($remaining -gt 65536) { throw 'GRANT_PROJECTION_METADATA_SIZE' }
                    $payloadBytes = Read-Exact $reader ([int]$remaining)
                    if ((ShaId $payloadBytes) -cne $envelope.payload_artifact) { throw 'GRANT_PROJECTION_METADATA_HASH' }
                    $payloadText = $utf8.GetString($payloadBytes)
                if ($envelope.type -ceq 'PanelRegistered') {
                    $panel = $payloadText | ConvertFrom-Json
                    if ($panel.panel_id -cin $panelIds) {
                        $panels.Add([ordered]@{panel_id=$panel.panel_id;lab=$panel.lab;event_id=$head;
                            artifact_id=$panel.artifact_id;seq=$seq})
                    }
                }
                    if ($payloadText.Contains($scopeMarker)) {
                        $payload = $payloadText | ConvertFrom-Json
                        $record = [ordered]@{seq=$seq;kind=$envelope.type;event_id=$head}
                        foreach ($field in 'run_id','stage_id','actor_id','action','grant_id','policy_hash','expires_utc','spec_kind') {
                            if ($payload.PSObject.Properties.Name -contains $field) { $record[$field] = $payload.$field }
                        }
                        if ($record.Contains('run_id') -and $record['run_id'] -ceq $run) { $scopedRecords.Add($record) }
                    }
                }
                $null = $stream.Seek($dataStart + $len + 32,[IO.SeekOrigin]::Begin)
            }
        } finally { $reader.Dispose() }
        if ($afterBoundHead) { break }
    }
    if ($seq -ne $health.journal_events -or $head -cne $health.journal_head -or $afterBoundHead) {
        throw 'GRANT_PROJECTION_BOUND_HEAD_NOT_CURRENT'
    }
    $report.bound_head = $head
    $report.events_followed = $seq
    $report.scoped_records = $scopedRecords.ToArray()
    $report.scoped_panel_metadata = $panels.ToArray()
    $report.scoped_panels_registered = $panels.Count
    $report.scoped_grants = @($scopedRecords | Where-Object kind -EQ 'GrantIssued').Count
    $report.scoped_authorizations = @($scopedRecords | Where-Object kind -EQ 'AuthorizationIssued').Count
    $report.status = 'STAGE5_SCOPED_GRANT_METADATA_VERIFIED'
} catch {
    $e = $_.Exception.GetBaseException()
    $report.failure_code = if ($e.Message -cmatch '^[A-Z][A-Z_]{3,99}$') { $e.Message } else { $e.GetType().Name }
    $report.failure_line = $_.InvocationInfo.ScriptLineNumber
} finally {
    $sha.Dispose()
    $report.utc = [DateTime]::UtcNow.ToString('o')
    $receipt = Join-Path $review 'e012-stage5-grant-projection-v03.json'
    $f = [IO.File]::Open($receipt,'CreateNew','Write','None')
    try {
        $data = [Text.UTF8Encoding]::new($false).GetBytes(($report | ConvertTo-Json -Depth 6) + [Environment]::NewLine)
        $f.Write($data,0,$data.Length);$f.Flush($true)
    } finally { $f.Dispose() }
}
if ($report.status -ne 'STAGE5_SCOPED_GRANT_METADATA_VERIFIED') { exit 1 }
