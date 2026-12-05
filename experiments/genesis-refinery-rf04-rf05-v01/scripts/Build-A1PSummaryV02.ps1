$ErrorActionPreference = 'Stop'
$base = 'D:\genesis-refinery-rf04-rf05-v01\measurements'
function Get-Median([double[]] $Values) {
    $sorted = @($Values | Sort-Object)
    if ($sorted.Count % 2) { return [double]$sorted[[int][math]::Floor($sorted.Count / 2)] }
    return ([double]$sorted[$sorted.Count / 2 - 1] + [double]$sorted[$sorted.Count / 2]) / 2
}
function Get-NearestRank([object[]] $Values, [double] $P) {
    $sorted = @($Values | Sort-Object)
    $index = [int][math]::Ceiling($P * $sorted.Count) - 1
    return [double]$sorted[$index]
}
$pairs = foreach ($block in 1..6) {
    $tag = 'b{0:D2}' -f $block
    $c0Path = Join-Path $base "scale100k-native-c0-$tag.json"
    $a1pPath = Join-Path $base "scale100k-native-a1p-$tag.json"
    $c0 = Get-Content -LiteralPath $c0Path -Raw | ConvertFrom-Json
    $a1p = Get-Content -LiteralPath $a1pPath -Raw | ConvertFrom-Json
    $c0Times = @($c0.query_results | ForEach-Object { $_.elapsed_ns })
    $a1pTimes = @($a1p.query_results | ForEach-Object { $_.elapsed_ns })
    $c0Schedule = Join-Path $base "scale100k-native-c0-$tag.queries.synthetic.json"
    $a1pSchedule = Join-Path $base "scale100k-native-a1p-$tag.queries.synthetic.json"
    $c0ScheduleHash = (Get-FileHash -LiteralPath $c0Schedule -Algorithm SHA256).Hash.ToLowerInvariant()
    $a1pScheduleHash = (Get-FileHash -LiteralPath $a1pSchedule -Algorithm SHA256).Hash.ToLowerInvariant()
    $c0p50 = Get-NearestRank $c0Times 0.50
    $a1pp50 = Get-NearestRank $a1pTimes 0.50
    $c0p95 = Get-NearestRank $c0Times 0.95
    $a1pp95 = Get-NearestRank $a1pTimes 0.95
    $c0p99 = Get-NearestRank $c0Times 0.99
    $a1pp99 = Get-NearestRank $a1pTimes 0.99
    [pscustomobject]@{
        block = $block; query_count = $c0Times.Count
        c0_p50_ns = $c0p50; c0_p95_ns = $c0p95; c0_p99_ns = $c0p99
        a1p_p50_ns = $a1pp50; a1p_p95_ns = $a1pp95; a1p_p99_ns = $a1pp99
        p50_ratio = $a1pp50 / $c0p50; p95_ratio = $a1pp95 / $c0p95; p99_ratio = $a1pp99 / $c0p99
        c0_open_ns = [long]$c0.fresh_process_open.open_ns; a1p_open_ns = [long]$a1p.fresh_process_open.open_ns
        c0_live_bytes = [long]$c0.allocator_live_bytes_after_snapshot_write_minus_input_baseline
        a1p_live_bytes = [long]$a1p.allocator_live_bytes_after_snapshot_write_minus_input_baseline
        c0_build_live_bytes = [long]$c0.build_allocator.live_bytes_after_build_minus_prebuild
        a1p_build_live_bytes = [long]$a1p.build_allocator.live_bytes_after_build_minus_prebuild
        c0_build_peak_bytes = [long]$c0.build_allocator.peak_live_bytes_above_prebuild
        a1p_build_peak_bytes = [long]$a1p.build_allocator.peak_live_bytes_above_prebuild
        c0_private_after_query = [long]$c0.fresh_process_open.memory_after_queries.private_bytes
        a1p_private_after_query = [long]$a1p.fresh_process_open.memory_after_queries.private_bytes
        c0_working_set_after_query = [long]$c0.fresh_process_open.memory_after_queries.working_set_bytes
        a1p_working_set_after_query = [long]$a1p.fresh_process_open.memory_after_queries.working_set_bytes
        artifact_sha256_equal = ($c0.artifact_sha256 -eq $a1p.artifact_sha256)
        result_digest_equal = ($c0.query_result_digest -eq $a1p.query_result_digest)
        warmup_digest_equal = ($c0.warmup_result_digest -eq $a1p.warmup_result_digest)
        source_sha256_equal = ($c0.population_source_sha256 -eq $a1p.population_source_sha256)
        generation_manifest_equal = ($c0.generation_manifest_sha256 -eq $a1p.generation_manifest_sha256)
        schedule_sha256_equal = ($c0ScheduleHash -eq $a1pScheduleHash)
        schedule_sha256 = $c0ScheduleHash
        builder_calls_during_open = [int]$c0.fresh_process_open.builder_calls_during_open + [int]$a1p.fresh_process_open.builder_calls_during_open
    }
}
$aggregateFields = @('c0_p50_ns','a1p_p50_ns','p50_ratio','c0_p95_ns','a1p_p95_ns','p95_ratio','c0_p99_ns','a1p_p99_ns','p99_ratio','c0_open_ns','a1p_open_ns','c0_live_bytes','a1p_live_bytes','c0_build_live_bytes','a1p_build_live_bytes','c0_build_peak_bytes','a1p_build_peak_bytes','c0_private_after_query','a1p_private_after_query','c0_working_set_after_query','a1p_working_set_after_query')
$aggregate = [ordered]@{}
foreach ($field in $aggregateFields) { $aggregate[$field] = Get-Median ([double[]]@($pairs | ForEach-Object { [double]$_.${field} })) }
$failedPairs = @($pairs | Where-Object {
    -not ($_.artifact_sha256_equal -and $_.result_digest_equal -and $_.warmup_digest_equal -and $_.source_sha256_equal -and $_.generation_manifest_equal -and $_.schedule_sha256_equal -and $_.builder_calls_during_open -eq 0)
})
$first = Get-Content -LiteralPath (Join-Path $base 'scale100k-native-c0-b01.json') -Raw | ConvertFrom-Json
$scheduleHash = (Get-FileHash -LiteralPath (Join-Path $base 'scale100k-native-c0-b01.queries.synthetic.json') -Algorithm SHA256).Hash.ToLowerInvariant()
$summary = [ordered]@{
    schema = 'genesis.refinery.rf04-rf05.a1p-native-screen/v2'
    summary_method = 'Per-run nearest-rank percentiles over 160 measured calls; aggregate values are medians across six alternating paired blocks; latency ratios are ratios of paired block percentiles.'
    population = 'scale100k-mixed-seed102'; population_sha256 = $first.population_source_sha256
    generation_manifest_sha256 = $first.generation_manifest_sha256; configuration_id = $first.configuration_id
    query_count = 160; warmup_count = 32; query_schedule_sha256 = $scheduleHash
    artifact_sha256 = $first.artifact_sha256; artifact_bytes = $first.artifact_bytes
    paired_blocks = @($pairs); six_block_medians = $aggregate; all_pairs_exact = ($failedPairs.Count -eq 0)
}
$outPath = Join-Path $base 'scale100k-native-a1p-paired-summary-v02.json'
$summary | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $outPath -Encoding utf8
Get-FileHash -LiteralPath $outPath -Algorithm SHA256 | Format-List Path,Hash
Get-Content -LiteralPath $outPath -Raw
