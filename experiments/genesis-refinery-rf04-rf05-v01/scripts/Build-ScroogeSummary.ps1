$ErrorActionPreference = 'Stop'
$base = 'D:\genesis-refinery-rf04-rf05-v01\measurements'
function Get-Median([double[]] $Values) {
    $sorted = @($Values | Sort-Object)
    if ($sorted.Count % 2) { return [double]$sorted[[int][math]::Floor($sorted.Count / 2)] }
    return ([double]$sorted[$sorted.Count / 2 - 1] + [double]$sorted[$sorted.Count / 2]) / 2
}
function Get-NearestRank([object[]] $Values, [double] $P) {
    $sorted = @($Values | Sort-Object)
    return [double]$sorted[[int][math]::Ceiling($P * $sorted.Count) - 1]
}
$specs = @(
    [pscustomobject]@{name='S01'; control=@('s01-c0-q01-b01.json','s01-c0-q01-b04.json','s01-c0-q01-b05.json'); treatment=@('s01-c1-q01-b02.json','s01-c1-q01-b03.json','s01-c1-q01-b06.json')},
    [pscustomobject]@{name='LONGPROSE'; control=@('longprose-r02-c0-repeat5-b01.json','longprose-r02-c0-repeat5-b04.json','longprose-r02-c0-repeat5-b05.json'); treatment=@('longprose-r02-c1-repeat5-b02.json','longprose-r02-c1-repeat5-b03.json','longprose-r02-c1-repeat5-b06.json')}
)
$rows = foreach ($spec in $specs) {
    $c = @($spec.control | ForEach-Object { Get-Content -LiteralPath (Join-Path $base $_) -Raw | ConvertFrom-Json })
    $t = @($spec.treatment | ForEach-Object { Get-Content -LiteralPath (Join-Path $base $_) -Raw | ConvertFrom-Json })
    $cP50 = @(); $tP50 = @(); $cOpen = @(); $tOpen = @(); $tDelta = @(); $tNs = @()
    $digestMatch = $true; $artifactMatch = $true; $reopenParity = $true
    for ($i = 0; $i -lt 3; $i++) {
        $cTimes = @($c[$i].query_results | ForEach-Object { $_.elapsed_ns })
        $tTimes = @($t[$i].query_results | ForEach-Object { $_.elapsed_ns })
        $cP50 += Get-NearestRank $cTimes 0.50; $tP50 += Get-NearestRank $tTimes 0.50
        $cOpen += [double]$c[$i].fresh_process_open.open_ns; $tOpen += [double]$t[$i].fresh_process_open.open_ns
        $tDelta += [double]$t[$i].capacity_treatment_live_delta_bytes
        $tNs += [double]$t[$i].capacity_treatment_ns
        if ($c[$i].query_result_digest -ne $t[$i].query_result_digest) { $digestMatch = $false }
        if ($c[$i].artifact_sha256 -ne $t[$i].artifact_sha256) { $artifactMatch = $false }
    }
    foreach ($measurement in @($c) + @($t)) { if (-not $measurement.fresh_process_exact_query_parity) { $reopenParity = $false } }
    [pscustomobject]@{
        population = $spec.name; document_count = $c[0].document_count
        population_sha256 = $c[0].population_source_sha256; query_schedule_count = $c[0].query_schedule_count
        artifact_bytes = $c[0].artifact_bytes; artifact_sha256 = $c[0].artifact_sha256
        paired_blocks = 3
        control_p50_ns_median = Get-Median ([double[]]$cP50)
        compacted_p50_ns_median = Get-Median ([double[]]$tP50)
        control_open_ns_median = Get-Median ([double[]]$cOpen)
        compacted_open_ns_median = Get-Median ([double[]]$tOpen)
        compacted_live_delta_bytes_median = Get-Median ([double[]]$tDelta)
        capacity_bytes_saved = -(Get-Median ([double[]]$tDelta))
        compaction_time_ns_median = Get-Median ([double[]]$tNs)
        exact_query_digests_match = $digestMatch; artifact_sha256_match = $artifactMatch
        fresh_open_exact_parity = $reopenParity
    }
}
$doc = [ordered]@{
    schema = 'genesis.refinery.rf04-rf05.scrooge-transfer/v1'
    method = 'Three alternating paired blocks per population; each query p50 is nearest-rank within its run, aggregated by median across blocks; capacity bytes and compaction time come from allocation instrumentation.'
    populations = @($rows)
}
$out = Join-Path $base 'scrooge-capacity-transfer-v01.json'
$doc | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $out -Encoding utf8
Get-FileHash -LiteralPath $out -Algorithm SHA256 | Format-List Path,Hash
Get-Content -LiteralPath $out -Raw
