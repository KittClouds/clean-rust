param(
    [ValidateRange(3, 9)]
    [int]$Repetitions = 5,
    [string]$RustExe    = 'C:\orraea-odin-target\chrysalis-bench-rust\release\chrysalis-rust-bench.exe',
    [string]$OdinV2Exe  = 'C:\orraea-odin-target\chrysalis-odin-bench-v2.exe',
    [string]$OdinM1Exe  = 'C:\orraea-odin-target\chrysalis-odin-bench-m1.exe',
    [string]$ChryXExe   = 'C:\orraea-odin-target\chrysalis-x-bench.exe',
    [string]$KitsuneExe = 'C:\orraea-odin-target\kitsune-fst-bench.exe'
)

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot

$exes = [ordered]@{
    rust        = $RustExe
    odin_v2     = $OdinV2Exe
    odin_m1     = $OdinM1Exe
    chrysalis_x = $ChryXExe
    kitsune     = $KitsuneExe
}

$binaryInventory = [ordered]@{}
foreach ($kv in $exes.GetEnumerator()) {
    if (-not (Test-Path -LiteralPath $kv.Value)) {
        throw "Missing executable ($($kv.Key)): $($kv.Value)"
    }
    $fi = Get-Item -LiteralPath $kv.Value
    $h = (Get-FileHash -Algorithm SHA256 -LiteralPath $kv.Value).Hash.ToLowerInvariant()
    $binaryInventory[$kv.Key] = [ordered]@{
        path       = $kv.Value
        size_bytes = [int64]$fi.Length
        sha256     = $h
    }
}

$stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ')
$runDir = Join-Path $project "results\lab-$stamp"
New-Item -ItemType Directory -Path $runDir -Force | Out-Null

function Invoke-MeasuredProcess([string]$Tag, [string]$Exe, [string]$CmdArgs, [string]$ExpectedScenario) {
    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $Exe
    $psi.Arguments = $CmdArgs
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true

    $proc = [System.Diagnostics.Process]::new()
    $proc.StartInfo = $psi
    $wall = [System.Diagnostics.Stopwatch]::StartNew()
    if (-not $proc.Start()) { throw "Failed to start $Exe $Args" }

    $peak = 0L
    while (-not $proc.HasExited) {
        $proc.Refresh()
        try {
            $pw = [int64]$proc.PeakWorkingSet64
            if ($pw -gt $peak) { $peak = $pw }
        } catch { }
        Start-Sleep -Milliseconds 1
    }
    $stdout = $proc.StandardOutput.ReadToEnd().Trim()
    $stderr = $proc.StandardError.ReadToEnd().Trim()
    $proc.WaitForExit()
    $wall.Stop()
    $proc.Refresh()
    try {
        $pw = [int64]$proc.PeakWorkingSet64
        if ($pw -gt $peak) { $peak = $pw }
    } catch { }

    if ($proc.ExitCode -ne 0) {
        throw "$Tag ($Exe $CmdArgs) failed (exit $($proc.ExitCode)): stdout=[$stdout] stderr=[$stderr]"
    }
    $fields = @{}
    foreach ($m in [regex]::Matches($stdout, '([A-Za-z0-9_]+)=([^\s]+)')) {
        $fields[$m.Groups[1].Value] = $m.Groups[2].Value
    }
    if (-not $fields.ContainsKey('scenario') -or $fields.scenario -ne $ExpectedScenario) {
        throw "Scenario mismatch in '$Tag': expected '$ExpectedScenario', got stdout='$stdout'"
    }
    if (-not $fields.ContainsKey('elapsed_ns')) {
        throw "Missing elapsed_ns in '$Tag': stdout='$stdout'"
    }

    return [pscustomobject]([ordered]@{
        tag               = $Tag
        scenario          = $ExpectedScenario
        args              = $CmdArgs
        elapsed_ns        = [int64]$fields.elapsed_ns
        build_ns          = if ($fields.ContainsKey('build_ns')) { [int64]$fields.build_ns } else { $null }
        eager_ns          = if ($fields.ContainsKey('eager_ns')) { [int64]$fields.eager_ns } else { $null }
        count             = if ($fields.ContainsKey('count')) { [int64]$fields.count } else { $null }
        hits              = if ($fields.ContainsKey('hits')) { [int64]$fields.hits } else { $null }
        checksum          = if ($fields.ContainsKey('checksum')) { [uint64]$fields.checksum } else { $null }
        final_len         = if ($fields.ContainsKey('final_len')) { [int64]$fields.final_len } else { $null }
        recomputed_nodes  = if ($fields.ContainsKey('recomputed_nodes')) { [int64]$fields.recomputed_nodes } else { $null }
        peak_rss_bytes    = $peak
        wall_ms           = [math]::Round($wall.Elapsed.TotalMilliseconds, 3)
        stdout            = $stdout
    })
}

function Get-Median([double[]]$Values) {
    $sorted = $Values | Sort-Object
    $n = $sorted.Count
    if ($n -eq 0) { return 0.0 }
    if ($n % 2 -eq 1) { return [double]$sorted[($n - 1) / 2] }
    return ([double]$sorted[$n / 2 - 1] + [double]$sorted[$n / 2]) / 2.0
}

Write-Host "=== Ginger Kitsune Lab Final Bake-Off ($Repetitions rotated reps) ==="

# 1. Core 4-Way FST/Dictionary Comparison
$coreScenarios = @('build', 'lookup', 'map_lookup', 'stream', 'scale200')
$coreEngines = @('rust', 'odin_v2', 'odin_m1', 'chrysalis_x')
$coreSamples = [System.Collections.Generic.List[object]]::new()
$coreParityOk = $true

for ($rep = 0; $rep -lt $Repetitions; $rep++) {
    foreach ($scn in $coreScenarios) {
        $rot = @()
        for ($i = 0; $i -lt $coreEngines.Count; $i++) {
            $rot += $coreEngines[($i + $rep) % $coreEngines.Count]
        }
        $repMap = @{}
        foreach ($eng in $rot) {
            $res = Invoke-MeasuredProcess $eng $exes[$eng] $scn $scn
            $res | Add-Member -NotePropertyName repetition -NotePropertyValue $rep
            $coreSamples.Add($res)
            $repMap[$eng] = $res
        }
        $ref = $repMap['rust']
        foreach ($eng in $coreEngines) {
            $r = $repMap[$eng]
            if ($r.count -ne $ref.count -or $r.checksum -ne $ref.checksum -or $r.final_len -ne $ref.final_len) {
                $coreParityOk = $false
                throw "Core parity mismatch on $scn rep $rep between rust ($($ref.stdout)) and $eng ($($r.stdout))"
            }
        }
    }
    Write-Host "  Core 4-way rep $($rep + 1)/$Repetitions complete"
}

$coreSummary = [ordered]@{}
foreach ($scn in $coreScenarios) {
    $entry = [ordered]@{}
    foreach ($eng in $coreEngines) {
        $rows = @($coreSamples | Where-Object { $_.scenario -eq $scn -and $_.tag -eq $eng })
        $ms = @($rows | ForEach-Object { [double]$_.elapsed_ns / 1e6 })
        $rss = @($rows | ForEach-Object { [double]$_.peak_rss_bytes / 1048576.0 })
        $entry[$eng] = [ordered]@{
            median_ms      = [math]::Round((Get-Median $ms), 4)
            min_ms         = [math]::Round((($ms | Measure-Object -Minimum).Minimum), 4)
            max_ms         = [math]::Round((($ms | Measure-Object -Maximum).Maximum), 4)
            median_rss_mib = [math]::Round((Get-Median $rss), 2)
        }
    }
    $rustMed = $entry['rust'].median_ms
    if ($rustMed -gt 0) {
        foreach ($eng in @('odin_v2', 'odin_m1', 'chrysalis_x')) {
            $entry["speedup_${eng}_vs_rust"] = [math]::Round(($rustMed / $entry[$eng].median_ms), 2)
        }
    }
    $coreSummary[$scn] = $entry
}

# 2. 1M Exact Lookup (Chrysalis_ART vs Shifted-Cut)
$exact1mSamples = [System.Collections.Generic.List[object]]::new()
$exact1mModes = @('art', 'sc')
for ($rep = 0; $rep -lt $Repetitions; $rep++) {
    $rot = if ($rep % 2 -eq 0) { @('art', 'sc') } else { @('sc', 'art') }
    $repMap = @{}
    foreach ($m in $rot) {
        $res = Invoke-MeasuredProcess $m $ChryXExe "scale1m_exact $m" 'scale1m_exact'
        $res | Add-Member -NotePropertyName repetition -NotePropertyValue $rep
        $exact1mSamples.Add($res)
        $repMap[$m] = $res
    }
    if ($repMap['art'].checksum -ne $repMap['sc'].checksum -or $repMap['art'].count -ne $repMap['sc'].count) {
        throw "1M exact parity mismatch rep $rep"
    }
    Write-Host "  1M exact rep $($rep + 1)/$Repetitions complete"
}
$exact1mSummary = [ordered]@{}
foreach ($m in $exact1mModes) {
    $rows = @($exact1mSamples | Where-Object { $_.tag -eq $m })
    $ms = @($rows | ForEach-Object { [double]$_.elapsed_ns / 1e6 })
    $bms = @($rows | ForEach-Object { [double]$_.build_ns / 1e6 })
    $rss = @($rows | ForEach-Object { [double]$_.peak_rss_bytes / 1048576.0 })
    $exact1mSummary[$m] = [ordered]@{
        query_median_ms = [math]::Round((Get-Median $ms), 4)
        build_median_ms = [math]::Round((Get-Median $bms), 2)
        median_rss_mib  = [math]::Round((Get-Median $rss), 2)
    }
}

# 3. Fuzzy Dictionary Bake-Off (#1 Slab Scan vs #1+3 ART Wavefront vs #1+2 Shifted-Cut)
$fuzzyScenarios = @(
    'fuzzy_200k_k1_all',
    'fuzzy_200k_k2_all',
    'fuzzy_200k_k2_top10',
    'fuzzy_200k_lev2_all',
    'fuzzy_1m_k1_all',
    'fuzzy_1m_k2_all',
    'fuzzy_1m_k2_top10'
)
$fuzzyModes = @('slab', 'art', 'sc')
$fuzzySamples = [System.Collections.Generic.List[object]]::new()
$fuzzyParityOk = $true

for ($rep = 0; $rep -lt $Repetitions; $rep++) {
    foreach ($scn in $fuzzyScenarios) {
        $rot = @()
        for ($i = 0; $i -lt $fuzzyModes.Count; $i++) {
            $rot += $fuzzyModes[($i + $rep) % $fuzzyModes.Count]
        }
        $repMap = @{}
        foreach ($m in $rot) {
            $res = Invoke-MeasuredProcess $m $ChryXExe "$scn $m" $scn
            $res | Add-Member -NotePropertyName repetition -NotePropertyValue $rep
            $fuzzySamples.Add($res)
            $repMap[$m] = $res
        }
        $ref = $repMap['slab']
        foreach ($m in $fuzzyModes) {
            $r = $repMap[$m]
            if ($r.hits -ne $ref.hits -or $r.checksum -ne $ref.checksum) {
                $fuzzyParityOk = $false
                throw "Fuzzy parity mismatch on $scn rep $rep between slab ($($ref.stdout)) and $m ($($r.stdout))"
            }
        }
    }
    Write-Host "  Fuzzy 3-way rep $($rep + 1)/$Repetitions complete"
}

$fuzzySummary = [ordered]@{}
foreach ($scn in $fuzzyScenarios) {
    $entry = [ordered]@{}
    foreach ($m in $fuzzyModes) {
        $rows = @($fuzzySamples | Where-Object { $_.scenario -eq $scn -and $_.tag -eq $m })
        $qms = @($rows | ForEach-Object { [double]$_.elapsed_ns / 1e6 })
        $bms = @($rows | ForEach-Object { [double]$_.build_ns / 1e6 })
        $rss = @($rows | ForEach-Object { [double]$_.peak_rss_bytes / 1048576.0 })
        $entry[$m] = [ordered]@{
            query_median_ms = [math]::Round((Get-Median $qms), 4)
            query_min_ms    = [math]::Round((($qms | Measure-Object -Minimum).Minimum), 4)
            build_median_ms = [math]::Round((Get-Median $bms), 2)
            median_rss_mib  = [math]::Round((Get-Median $rss), 2)
            hits            = $rows[0].hits
            checksum        = $rows[0].checksum
        }
    }
    $slabMed = $entry['slab'].query_median_ms
    if ($slabMed -gt 0) {
        $entry['speedup_sc_vs_slab'] = [math]::Round(($slabMed / $entry['sc'].query_median_ms), 2)
        $entry['speedup_art_vs_slab'] = [math]::Round(($slabMed / $entry['art'].query_median_ms), 2)
    }
    $fuzzySummary[$scn] = $entry
}

# 4. Kitsune-FST Microbenchmarks
$kitsuneScenarios = @('lazy_compose_100k', 'monoid_rope_5k')
$kitsuneSamples = [System.Collections.Generic.List[object]]::new()
for ($rep = 0; $rep -lt $Repetitions; $rep++) {
    foreach ($scn in $kitsuneScenarios) {
        $res = Invoke-MeasuredProcess 'kitsune' $KitsuneExe $scn $scn
        $res | Add-Member -NotePropertyName repetition -NotePropertyValue $rep
        $kitsuneSamples.Add($res)
    }
}
$kitsuneSummary = [ordered]@{}
foreach ($scn in $kitsuneScenarios) {
    $rows = @($kitsuneSamples | Where-Object { $_.scenario -eq $scn })
    $ms = @($rows | ForEach-Object { [double]$_.elapsed_ns / 1e6 })
    $eagerMs = if ($rows[0].eager_ns -ne $null) { @($rows | ForEach-Object { [double]$_.eager_ns / 1e6 }) } else { $null }
    $kitsuneSummary[$scn] = [ordered]@{
        median_ms        = [math]::Round((Get-Median $ms), 4)
        eager_median_ms  = if ($eagerMs -ne $null) { [math]::Round((Get-Median $eagerMs), 4) } else { $null }
        checksum         = $rows[0].checksum
        recomputed_nodes = $rows[0].recomputed_nodes
    }
}

$receipt = [ordered]@{
    schema                  = 'ginger-kitsune-lab-bakeoff-v1'
    generated_utc           = $stamp
    odin_version            = (& 'C:\Tools\Odin\dev-2026-12\odin.exe' version | Out-String).Trim()
    repetitions             = $Repetitions
    bounds_checks_disabled  = $false
    core_parity_verified    = $coreParityOk
    fuzzy_parity_verified   = $fuzzyParityOk
    binaries                = $binaryInventory
    core_summary            = $coreSummary
    exact_1m_summary        = $exact1mSummary
    fuzzy_summary           = $fuzzySummary
    kitsune_summary         = $kitsuneSummary
    raw_samples             = [ordered]@{
        core     = $coreSamples
        exact_1m = $exact1mSamples
        fuzzy    = $fuzzySamples
        kitsune  = $kitsuneSamples
    }
}

$receiptPath = Join-Path $runDir 'LAB-BAKEOFF-RECEIPT.json'
$receipt | ConvertTo-Json -Depth 8 | Set-Content -Path $receiptPath -Encoding UTF8
$receiptHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $receiptPath).Hash.ToLowerInvariant()
$shaPath = Join-Path $runDir 'LAB-BAKEOFF-RECEIPT.sha256'
"$receiptHash  LAB-BAKEOFF-RECEIPT.json" | Set-Content -Path $shaPath -Encoding ASCII

Write-Host "Receipt saved: $receiptPath"
Write-Host "Receipt SHA-256: $receiptHash"
