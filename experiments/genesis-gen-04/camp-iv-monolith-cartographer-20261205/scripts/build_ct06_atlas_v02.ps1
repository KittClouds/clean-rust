param(
    [Parameter(Mandatory = $true)][string]$InputJsonl,
    [Parameter(Mandatory = $true)][string]$OutputJson
)
$ErrorActionPreference = 'Stop'
$Universe = 100000
$ChannelNames = @{ 0 = 'lexical'; 1 = 'alias'; 2 = 'morph'; 3 = 'stem'; 4 = 'compound' }
$Expected = @(5489941, 5009, 0, 389886, 10018)
$Rows = @{}
foreach ($Channel in 0..4) {
    $Rows[$Channel] = [ordered]@{
        posting_count = [long]0; term_count = [long]0; nonempty_term_count = [long]0
        lower_bits = [long]0; upper_bits = [long]0
        densities = [System.Collections.Generic.List[double]]::new()
        lengths = [System.Collections.Generic.List[long]]::new()
    }
}
foreach ($Line in [System.IO.File]::ReadLines($InputJsonl)) {
    if ([string]::IsNullOrWhiteSpace($Line)) { continue }
    $Row = ConvertFrom-Json -InputObject $Line
    $Channel = [int]$Row.channel
    if (-not $Rows.ContainsKey($Channel)) { throw "unexpected channel $Channel" }
    $Count = [long]$Row.posting_count
    $Stats = $Rows[$Channel]
    $Stats.term_count++
    $Stats.posting_count += $Count
    if ($Count -eq 0) { continue }
    $Stats.nonempty_term_count++
    $Stats.lengths.Add($Count)
    $Stats.densities.Add([double]$Count / $Universe)
    $Ratio = [long][math]::Floor($Universe / $Count)
    $Width = 0
    while (($Ratio -shr ($Width + 1)) -gt 0) { $Width++ }
    $Stats.lower_bits += $Count * $Width
    $Stats.upper_bits += [long][math]::Floor(($Universe - 1) / [math]::Pow(2, $Width)) + $Count
}
function Get-Percentile([double[]]$Values, [double]$P) {
    if ($Values.Length -eq 0) { return $null }
    [array]::Sort($Values)
    $At = $P * ($Values.Length - 1)
    $Lo = [int][math]::Floor($At)
    $Hi = [int][math]::Ceiling($At)
    return $Values[$Lo] + (($Values[$Hi] - $Values[$Lo]) * ($At - $Lo))
}
$ChannelResults = foreach ($Channel in 0..4) {
    $Stats = $Rows[$Channel]
    if ($Stats.posting_count -ne $Expected[$Channel]) { throw "channel $Channel posting count mismatch" }
    $DensityValues = $Stats.densities.ToArray()
    $LengthValues = [double[]]$Stats.lengths.ToArray()
    $LowerBytes = [long][math]::Ceiling($Stats.lower_bits / 64.0) * 8
    $UpperBytes = [long][math]::Ceiling($Stats.upper_bits / 64.0) * 8
    $DescriptorBytes = [long]$Stats.term_count * 16
    [ordered]@{
        channel = $Channel; name = $ChannelNames[$Channel]
        posting_count = $Stats.posting_count; term_descriptor_count = $Stats.term_count
        nonempty_term_count = $Stats.nonempty_term_count
        density_p50 = Get-Percentile $DensityValues 0.50
        density_p95 = Get-Percentile $DensityValues 0.95
        posting_length_p50 = Get-Percentile $LengthValues 0.50
        posting_length_p95 = Get-Percentile $LengthValues 0.95
        posting_length_max = if ($LengthValues.Length) { [long](($LengthValues | Measure-Object -Maximum).Maximum) } else { 0 }
        lower_payload_bits = $Stats.lower_bits; upper_payload_bits = $Stats.upper_bits
        ef_payload_bytes_word_aligned = $LowerBytes + $UpperBytes
        ef_descriptor_bytes_16_each = $DescriptorBytes
        ef_modeled_total_bytes = $LowerBytes + $UpperBytes + $DescriptorBytes
        raw_u32_identifier_bytes = [long]$Stats.posting_count * 4
        interpretation = 'Offline structural model only; excludes allocator rounding, construction workspace, and query cost.'
    }
}
$TotalTerms = [long]0
$TotalPostings = [long]0
foreach ($Channel in 0..4) {
    $TotalTerms += [long]$Rows[$Channel].term_count
    $TotalPostings += [long]$Rows[$Channel].posting_count
}
if ($TotalTerms -ne 83280 -or $TotalPostings -ne 5894854) { throw 'global posting or term-descriptor count mismatch' }
$RawAll = [long]$TotalPostings * 4
$CandidateIds = [long]0
foreach ($Channel in 0..4) {
    if ($Channel -in @(0, 3)) { $CandidateIds += [long]$ChannelResults[$Channel].ef_modeled_total_bytes }
    else { $CandidateIds += [long]$ChannelResults[$Channel].raw_u32_identifier_bytes }
}
$InputItem = Get-Item -LiteralPath $InputJsonl
$InputHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $InputJsonl).Hash.ToLowerInvariant()
$Result = [ordered]@{
    schema = 'genesis.cartographer.atlas-handoff/v2'
    classification = 'developmental structural model and future measurement schema'
    input = [ordered]@{ path = $InputItem.FullName; bytes = $InputItem.Length; sha256 = $InputHash; population_source_sha256 = '76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef' }
    population = [ordered]@{ document_universe = $Universe; term_descriptors = $TotalTerms; postings = $TotalPostings }
    model_comparison = [ordered]@{
        raw_u32_all_channels_bytes = $RawAll
        ct1_layout_model_bytes = $CandidateIds
        ct1_layout_model_saving_bytes = $RawAll - $CandidateIds
        ct1_layout_model = '16-byte descriptor plus word-aligned channel-global EF streams for lexical/stem; raw u32 payload for alias/morph/compound.'
        'inherited_offline_atlas_all_channel_candidate_bytes' = 7004672
        inherited_offline_atlas_saving_bytes = 16574744
        difference_ct1_layout_vs_inherited_saving_bytes = ($RawAll - $CandidateIds) - 16574744
        warning = 'Both are payload models, not complete-engine allocation. The native CT1 full-engine saving is measured separately; it includes posting-record layout and capacity effects and must not be attributed to this payload model alone.'
    }
    channels = @($ChannelResults)
    scaling_model = [ordered]@{
        lower_width_rule = 'L_t=floor(log2(floor(N/n_t))) for n_t>0; L_t=0 for empty lists'
        upper_bit_length_rule = 'floor((N-1)/2^L_t)+n_t'
        physical_model = '8*ceil(sum(lower_bits)/64)+8*ceil(sum(upper_bits)/64)+16*term_descriptor_count per channel.'
        density_preserving_hypothesis = 'For n=rho*N, approximate EF payload bits per posting are log2(1/rho)+2, before descriptor and word-rounding costs.'
        rare_fixed_count_hypothesis = 'For fixed n while N grows, low-part widths can grow with N; measure separately from density-preserving populations.'
        populations = @(100000, 250000, 500000, 750000, 1000000, 1500000, 2000000, 3000000)
        status = 'Only 100K is measured in this flight. Higher rungs are future design points, not observations or forecasts.'
    }
    future_measurement_fields = @('source and generator hashes', 'N and per-channel vocabulary/posting counts', 'per-term density and list-length distributions', 'chosen L_t and upper lengths', 'payload bits and word rounding', 'descriptors/select support/alignment/fallback bytes', 'allocator-live retained bytes', 'construction peak and temporary workspace', 'sequential visits and throughput', 'select/seek/membership frequencies and costs', 'native p50/p95/p99 latency', 'process commit/working set and residency', 'exact E0-E5 parity')
    limitations = @('Only the exposed SCALE100K seed-102 population is measured.', 'No higher-rung corpus was built.', 'No cloud upload or paid compute was used.', 'The model does not validate scaling discontinuities or complete-engine behavior.')
}
[System.IO.File]::WriteAllText($OutputJson, ($Result | ConvertTo-Json -Depth 8) + "`n", [System.Text.UTF8Encoding]::new($false))
Write-Output ("wrote=" + $OutputJson)
Write-Output ("input_sha256=" + $InputHash)
Write-Output ("raw_u32_bytes=" + $RawAll)
Write-Output ("ct1_modeled_bytes=" + $CandidateIds)
Write-Output ("ct1_modeled_saving_bytes=" + ($RawAll - $CandidateIds))
