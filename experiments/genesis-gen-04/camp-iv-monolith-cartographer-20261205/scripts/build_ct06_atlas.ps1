param(
    [Parameter(Mandatory = $true)][string]$InputJsonl,
    [Parameter(Mandatory = $true)][string]$OutputJson
)
$ErrorActionPreference = 'Stop'
$Universe = 100000
$ChannelNames = @{ 0 = 'lexical'; 1 = 'alias'; 2 = 'morph'; 3 = 'stem'; 4 = 'compound' }
$Rows = @{}
foreach ($Channel in 0..4) {
    $Rows[$Channel] = [ordered]@{
        posting_count = [long]0
        term_count = [long]0
        nonempty_term_count = [long]0
        lower_bits = [long]0
        upper_bits = [long]0
        densities = [System.Collections.Generic.List[double]]::new()
        lengths = [System.Collections.Generic.List[long]]::new()
    }
}

foreach ($Line in [System.IO.File]::ReadLines($InputJsonl)) {
    if ([string]::IsNullOrWhiteSpace($Line)) { continue }
    $Row = ConvertFrom-Json -InputObject $Line
    $Channel = [int]$Row.channel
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
    $DensityValues = $Stats.densities.ToArray()
    $LengthValues = [double[]]$Stats.lengths.ToArray()
    $LowerBytes = [long][math]::Ceiling($Stats.lower_bits / 64.0) * 8
    $UpperBytes = [long][math]::Ceiling($Stats.upper_bits / 64.0) * 8
    $DescriptorBytes = [long]$Stats.term_count * 16
    [ordered]@{
        channel = $Channel
        name = $ChannelNames[$Channel]
        posting_count = $Stats.posting_count
        term_descriptor_count = $Stats.term_count
        nonempty_term_count = $Stats.nonempty_term_count
        density_p50 = Get-Percentile $DensityValues 0.50
        density_p95 = Get-Percentile $DensityValues 0.95
        posting_length_p50 = Get-Percentile $LengthValues 0.50
        posting_length_p95 = Get-Percentile $LengthValues 0.95
        posting_length_max = if ($LengthValues.Length) { [long](($LengthValues | Measure-Object -Maximum).Maximum) } else { 0 }
        lower_payload_bits = $Stats.lower_bits
        upper_payload_bits = $Stats.upper_bits
        ef_payload_bytes_word_aligned = $LowerBytes + $UpperBytes
        ef_descriptor_bytes_16_each = $DescriptorBytes
        ef_modeled_total_bytes = $LowerBytes + $UpperBytes + $DescriptorBytes
        raw_u32_identifier_bytes = [long]$Stats.posting_count * 4
        interpretation = 'Offline structural model only; excludes complete-engine structures, access acceleration, allocator rounding, construction workspace, and query cost.'
    }
}

$InputItem = Get-Item -LiteralPath $InputJsonl
$InputHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $InputJsonl).Hash.ToLowerInvariant()
$Result = [ordered]@{
    schema = 'genesis.cartographer.atlas-handoff/v1'
    classification = 'developmental structural model and future measurement schema'
    input = [ordered]@{ path = $InputItem.FullName; bytes = $InputItem.Length; sha256 = $InputHash; population_source_sha256 = '76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef' }
    population = [ordered]@{ document_universe = $Universe; term_descriptors = ($ChannelResults | Measure-Object -Property term_descriptor_count -Sum).Sum; postings = ($ChannelResults | Measure-Object -Property posting_count -Sum).Sum }
    channels = @($ChannelResults)
    scaling_model = [ordered]@{
        lower_width_rule = 'L_t=floor(log2(floor(N/n_t))) for n_t>0; L_t=0 for empty lists'
        upper_bit_length_rule = 'floor((N-1)/2^L_t)+n_t'
        physical_model = '8*ceil(sum(lower_bits)/64)+8*ceil(sum(upper_bits)/64)+16*term_descriptor_count per channel; this is a format-cost model, not an allocator result'
        density_preserving_hypothesis = 'For n=rho*N, approximate payload bits per posting are log2(1/rho)+2, subject to integer widths, word rounding, and metadata.'
        rare_fixed_count_hypothesis = 'For fixed n while N grows, low-part widths can grow with N; measure rather than extrapolate the density-preserving law.'
        populations = @(100000, 250000, 500000, 750000, 1000000, 1500000, 2000000, 3000000)
        status = 'Only 100K is measured in this flight. All higher rungs are future design points, not observations or forecasts.'
    }
    future_measurement_fields = @('source and generator hashes', 'N and per-channel vocabulary/posting counts', 'per-term density and list-length distributions', 'chosen L_t and upper lengths', 'payload bits and word rounding', 'descriptors/select support/alignment/fallback bytes', 'allocator-live retained bytes', 'construction peak and temporary workspace', 'sequential visits and throughput', 'select/seek/membership frequencies and costs', 'native p50/p95/p99 latency', 'process commit/working set and residency', 'exact E0-E5 parity')
    limitations = @('No higher-rung corpus was built or measured.', 'No cloud upload or paid compute was used.', 'The model does not validate scaling discontinuities or complete-engine behavior.')
}
$OutputItem = Get-Item -LiteralPath (Split-Path -Parent $OutputJson) -ErrorAction SilentlyContinue
if (-not $OutputItem) { [System.IO.Directory]::CreateDirectory((Split-Path -Parent $OutputJson)) | Out-Null }
$Json = $Result | ConvertTo-Json -Depth 8
[System.IO.File]::WriteAllText($OutputJson, $Json + "`n", [System.Text.UTF8Encoding]::new($false))
Write-Output ("wrote=" + $OutputJson)
Write-Output ("input_sha256=" + $InputHash)
Write-Output ("channel_count=" + $ChannelResults.Count)
