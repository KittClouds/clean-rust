param(
    [ValidateRange(3, 9)]
    [int]$Repetitions = 5,
    [switch]$Scale200K,
    [string]$RustExe = 'C:\orraea-odin-target\chrysalis-bench-rust\release\chrysalis-rust-bench.exe',
    [string]$OdinExe = 'C:\orraea-odin-target\chrysalis-odin-bench-repaired.exe',
    [string]$GooseExe = 'C:\orraea-odin-target\chrysalis-goose-bench.exe'
)

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$rustExe = $RustExe
$odinExe = $OdinExe
$gooseExe = $GooseExe

foreach ($exe in @($rustExe, $odinExe, $gooseExe)) {
    if (-not (Test-Path -LiteralPath $exe)) {
        throw "Missing executable: $exe"
    }
}

$stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ')
$runDir = Join-Path $project "results\threeway-$stamp"
New-Item -ItemType Directory -Path $runDir -Force | Out-Null

$scenarios = @('build', 'lookup', 'mixed', 'map_lookup', 'map_mixed', 'prefix', 'substring', 'match_all', 'match_none', 'stream', 'bulk', 'rebuild')
$samples = [System.Collections.Generic.List[object]]::new()
$triples = [System.Collections.Generic.List[object]]::new()

function Invoke-Sample([string]$Engine, [string]$Exe, [string]$Scenario, [int]$Rep) {
    $info = [System.Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $Exe
    $info.Arguments = $Scenario
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $proc = [System.Diagnostics.Process]::new()
    $proc.StartInfo = $info
    $wall = [System.Diagnostics.Stopwatch]::StartNew()
    if (-not $proc.Start()) { throw "Could not start $Exe" }
    $peak = 0L
    while (-not $proc.HasExited) {
        $proc.Refresh()
        try {
            $observedPeak = [int64]$proc.PeakWorkingSet64
            if ($observedPeak -gt $peak) { $peak = $observedPeak }
        } catch { }
        Start-Sleep -Milliseconds 1
    }
    $stdout = $proc.StandardOutput.ReadToEnd().Trim()
    $proc.WaitForExit()
    $wall.Stop()
    $proc.Refresh()
    try {
        $finalPeak = [int64]$proc.PeakWorkingSet64
        if ($finalPeak -gt $peak) { $peak = $finalPeak }
    } catch { }
    if ($proc.ExitCode -ne 0) { throw "$Engine/$Scenario exited $($proc.ExitCode): $stdout" }
    $fields = @{}
    foreach ($match in [regex]::Matches($stdout, '([A-Za-z_]+)=([^\s]+)')) {
        $fields[$match.Groups[1].Value] = $match.Groups[2].Value
    }
    foreach ($required in @('scenario', 'elapsed_ns', 'count', 'checksum', 'final_len', 'rebuilds')) {
        if (-not $fields.ContainsKey($required)) { throw "Malformed $Engine output: $stdout" }
    }
    if ($fields.scenario -ne $Scenario) { throw "Scenario mismatch in output: $stdout" }
    if ($peak -eq 0) { $peak = $null }
    return [pscustomobject]([ordered]@{
        engine = $Engine
        scenario = $Scenario
        repetition = $Rep
        elapsed_ns = [int64]$fields.elapsed_ns
        finish_ns = if ($fields.ContainsKey('finish_ns')) { [int64]$fields.finish_ns } else { $null }
        count = [int64]$fields.count
        checksum = [uint64]$fields.checksum
        final_len = [int64]$fields.final_len
        rebuilds = [int64]$fields.rebuilds
        base_bytes_reported = if ($fields.ContainsKey('base_bytes')) { [int64]$fields.base_bytes } else { $null }
        set_build_ns = if ($fields.ContainsKey('set_build_ns')) { [int64]$fields.set_build_ns } else { $null }
        map_build_ns = if ($fields.ContainsKey('map_build_ns')) { [int64]$fields.map_build_ns } else { $null }
        set_base_bytes = if ($fields.ContainsKey('set_base_bytes')) { [int64]$fields.set_base_bytes } else { $null }
        map_base_bytes = if ($fields.ContainsKey('map_base_bytes')) { [int64]$fields.map_base_bytes } else { $null }
        process_peak_working_set_bytes = $peak
        process_wall_ms = [math]::Round($wall.Elapsed.TotalMilliseconds, 3)
        stdout = $stdout
    })
}

$orders = @(
    @('rust', 'odin', 'goose'),
    @('odin', 'goose', 'rust'),
    @('goose', 'rust', 'odin')
)
$exeMap = @{ rust = $rustExe; odin = $odinExe; goose = $gooseExe }

foreach ($scenario in $scenarios) {
    for ($rep = 0; $rep -lt $Repetitions; $rep++) {
        $order = $orders[$rep % 3]
        $res = @{}
        foreach ($eng in $order) {
            $res[$eng] = Invoke-Sample $eng $exeMap[$eng] $scenario $rep
        }
        foreach ($field in @('count', 'checksum', 'final_len', 'rebuilds')) {
            if (($res.rust.$field -ne $res.odin.$field) -or ($res.rust.$field -ne $res.goose.$field)) {
                throw "Parity mismatch for $scenario/${field}: Rust=$($res.rust.$field), Odin=$($res.odin.$field), Goose=$($res.goose.$field)"
            }
        }
        foreach ($eng in $order) { $samples.Add($res[$eng]) }
        $triples.Add([pscustomobject]@{
            scenario = $scenario
            repetition = $rep
            order = ($order -join ',')
            count = $res.rust.count
            checksum = $res.rust.checksum
            final_len = $res.rust.final_len
            rebuilds = $res.rust.rebuilds
            rust_elapsed_ns = $res.rust.elapsed_ns
            odin_elapsed_ns = $res.odin.elapsed_ns
            goose_elapsed_ns = $res.goose.elapsed_ns
            rust_peak_working_set_bytes = $res.rust.process_peak_working_set_bytes
            odin_peak_working_set_bytes = $res.odin.process_peak_working_set_bytes
            goose_peak_working_set_bytes = $res.goose.process_peak_working_set_bytes
        })
    }
}

if ($Scale200K) {
    $res = @{
        rust = Invoke-Sample 'rust' $rustExe 'scale200' 0
        odin = Invoke-Sample 'odin' $odinExe 'scale200' 0
        goose = Invoke-Sample 'goose' $gooseExe 'scale200' 0
    }
    foreach ($field in @('count', 'checksum', 'final_len', 'rebuilds')) {
        if (($res.rust.$field -ne $res.odin.$field) -or ($res.rust.$field -ne $res.goose.$field)) {
            throw "Scale-200K parity mismatch for ${field}: Rust=$($res.rust.$field), Odin=$($res.odin.$field), Goose=$($res.goose.$field)"
        }
    }
    $samples.Add($res.rust)
    $samples.Add($res.odin)
    $samples.Add($res.goose)
    $triples.Add([pscustomobject]@{
        scenario = 'scale200'
        repetition = 0
        order = 'rust,odin,goose'
        count = $res.rust.count
        checksum = $res.rust.checksum
        final_len = $res.rust.final_len
        rebuilds = $res.rust.rebuilds
        rust_elapsed_ns = $res.rust.elapsed_ns
        odin_elapsed_ns = $res.odin.elapsed_ns
        goose_elapsed_ns = $res.goose.elapsed_ns
        rust_peak_working_set_bytes = $res.rust.process_peak_working_set_bytes
        odin_peak_working_set_bytes = $res.odin.process_peak_working_set_bytes
        goose_peak_working_set_bytes = $res.goose.process_peak_working_set_bytes
        rust_set_build_ns = $res.rust.set_build_ns
        odin_set_build_ns = $res.odin.set_build_ns
        goose_set_build_ns = $res.goose.set_build_ns
        rust_map_build_ns = $res.rust.map_build_ns
        odin_map_build_ns = $res.odin.map_build_ns
        goose_map_build_ns = $res.goose.map_build_ns
        rust_set_base_bytes = $res.rust.set_base_bytes
        odin_set_base_bytes = $res.odin.set_base_bytes
        goose_set_base_bytes = $res.goose.set_base_bytes
        rust_map_base_bytes = $res.rust.map_base_bytes
        odin_map_base_bytes = $res.odin.map_base_bytes
        goose_map_base_bytes = $res.goose.map_base_bytes
    })
}

function Get-Median([double[]]$vals) {
    $sorted = $vals | Sort-Object
    $n = $sorted.Count
    if ($n -eq 0) { return $null }
    if (($n % 2) -eq 1) { return $sorted[[int][math]::Floor($n / 2)] }
    return ($sorted[$n / 2 - 1] + $sorted[$n / 2]) / 2.0
}

$summary = foreach ($sc in ($scenarios + $(if ($Scale200K) { @('scale200') } else { @() }))) {
    $scSamples = $samples | Where-Object { $_.scenario -eq $sc }
    $rNs = Get-Median ([double[]]($scSamples | Where-Object { $_.engine -eq 'rust' } | ForEach-Object { [double]$_.elapsed_ns }))
    $oNs = Get-Median ([double[]]($scSamples | Where-Object { $_.engine -eq 'odin' } | ForEach-Object { [double]$_.elapsed_ns }))
    $gNs = Get-Median ([double[]]($scSamples | Where-Object { $_.engine -eq 'goose' } | ForEach-Object { [double]$_.elapsed_ns }))
    $rPeak = Get-Median ([double[]]($scSamples | Where-Object { $_.engine -eq 'rust' -and $null -ne $_.process_peak_working_set_bytes } | ForEach-Object { [double]$_.process_peak_working_set_bytes }))
    $oPeak = Get-Median ([double[]]($scSamples | Where-Object { $_.engine -eq 'odin' -and $null -ne $_.process_peak_working_set_bytes } | ForEach-Object { [double]$_.process_peak_working_set_bytes }))
    $gPeak = Get-Median ([double[]]($scSamples | Where-Object { $_.engine -eq 'goose' -and $null -ne $_.process_peak_working_set_bytes } | ForEach-Object { [double]$_.process_peak_working_set_bytes }))
    [ordered]@{
        scenario = $sc
        rust_median_ms = [math]::Round($rNs / 1e6, 3)
        odin_median_ms = [math]::Round($oNs / 1e6, 3)
        goose_median_ms = [math]::Round($gNs / 1e6, 3)
        odin_vs_rust = if ($rNs -gt 0) { [math]::Round($oNs / $rNs, 3) } else { $null }
        goose_vs_rust = if ($rNs -gt 0) { [math]::Round($gNs / $rNs, 3) } else { $null }
        rust_peak_mib = if ($null -ne $rPeak) { [math]::Round($rPeak / 1048576.0, 2) } else { $null }
        odin_peak_mib = if ($null -ne $oPeak) { [math]::Round($oPeak / 1048576.0, 2) } else { $null }
        goose_peak_mib = if ($null -ne $gPeak) { [math]::Round($gPeak / 1048576.0, 2) } else { $null }
    }
}

$receipt = [ordered]@{
    title = 'Chrysalis 3-Way Paired Bakeoff (Rust vs Repaired Odin vs Goose)'
    run_id = $stamp
    repetitions_per_scenario = $Repetitions
    parity_gate = 'PASS for every triple: count, checksum, final_len, and rebuilds matched across all 3 engines.'
    executables = [ordered]@{
        rust = [ordered]@{ path = $rustExe; sha256 = (Get-FileHash $rustExe -Algorithm SHA256).Hash.ToLowerInvariant() }
        odin = [ordered]@{ path = $odinExe; sha256 = (Get-FileHash $odinExe -Algorithm SHA256).Hash.ToLowerInvariant() }
        goose = [ordered]@{ path = $gooseExe; sha256 = (Get-FileHash $gooseExe -Algorithm SHA256).Hash.ToLowerInvariant() }
    }
    summary = @($summary)
    samples = @($samples)
    matched_triples = @($triples)
}
$jsonPath = Join-Path $runDir 'BAKEOFF-3WAY-RECEIPT.json'
[System.IO.File]::WriteAllText($jsonPath, ($receipt | ConvertTo-Json -Depth 8))
$summary | Format-Table -AutoSize
Write-Output "RECEIPT=$jsonPath"
