param(
    [int]$Reps = 5
)

$ErrorActionPreference = "Stop"
$OdinExe = "C:\Tools\Odin\dev-2026-12\odin.exe"
$PkgDir = "C:\code land\clean-rust\Orraea-Odin\kitsune-origin-slp"
$TargetDir = "C:\orraea-odin-target"
$BenchExe = Join-Path $TargetDir "kitsune-origin-slp-bench.exe"

if (-not (Test-Path $TargetDir)) { New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null }

Write-Host "[1/3] Building kitsune-origin-slp-bench.exe (-o:speed, bounds checks ON)..."
Push-Location $PkgDir
& $OdinExe build bench -collection:kitsune_origin_slp=src -collection:kitsune="..\kitsune-fst\src" -o:speed -out:$BenchExe
if ($LASTEXITCODE -ne 0) { Pop-Location; exit $LASTEXITCODE }
Pop-Location

$ExeHash = (Get-FileHash -Path $BenchExe -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host "  Built $BenchExe (sha256: $ExeHash)"

function Get-Median([double[]]$Values) {
    $sorted = $Values | Sort-Object
    $n = $sorted.Count
    if ($n -eq 0) { return 0.0 }
    if ($n % 2 -eq 1) { return [double]$sorted[[int]($n / 2)] }
    return ([double]$sorted[$n / 2 - 1] + [double]$sorted[$n / 2]) / 2.0
}

function Invoke-BenchProcess([string]$ArgLine) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $BenchExe
    $psi.Arguments = $ArgLine
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    $proc.Start() | Out-Null
    $peakBytes = [int64]0
    while (-not $proc.HasExited) {
        try {
            $proc.Refresh()
            if ($proc.PeakWorkingSet64 -gt $peakBytes) { $peakBytes = $proc.PeakWorkingSet64 }
        } catch {}
        Start-Sleep -Milliseconds 10
    }
    try {
        $proc.Refresh()
        if ($proc.PeakWorkingSet64 -gt $peakBytes) { $peakBytes = $proc.PeakWorkingSet64 }
    } catch {}
    $stdout = $proc.StandardOutput.ReadToEnd().Trim()
    $stderr = $proc.StandardError.ReadToEnd().Trim()
    if ($proc.ExitCode -ne 0) {
        throw "Bench exited $($proc.ExitCode): $stderr"
    }
    $obj = $stdout | ConvertFrom-Json
    if (-not ($obj.PSObject.Properties.Name -contains "peak_rss_mib")) {
        $obj | Add-Member -NotePropertyName "peak_rss_mib" -NotePropertyValue ([math]::Round($peakBytes / (1024.0 * 1024.0), 2))
    }
    return $obj
}

Write-Host "[2/3] Running $Reps repetitions of Gate D3 benchmarks..."
$benchRuns = @()
$gbRuns = @()

for ($r = 1; $r -le $Reps; $r++) {
    if ($r % 2 -eq 1) {
        $g = Invoke-BenchProcess "--mode=17gb"
        $b = Invoke-BenchProcess "--mode=bench"
    } else {
        $b = Invoke-BenchProcess "--mode=bench"
        $g = Invoke-BenchProcess "--mode=17gb"
    }
    $benchRuns += $b
    $gbRuns += $g
    Write-Host ("  rep {0}/{1}: equiv=({2}ms, {3}ms) | slp_100m={4}ms vs flat={5}ms ({6}x) | 17gb_trans={7}ms + 10k_resolve={8}ms ({9}ns/op, rss={10}MiB)" -f `
        $r, $Reps, $b.equiv_pos_ms, $b.equiv_neg_ms, $b.slp_100m_ms, $b.flat_100m_ms, $b.speedup_100m, $g.transduce_ms, $g.resolve_10k_ms, $g.ns_per_resolve, $g.peak_rss_mib)
}

$stamp = (Get-Date).ToString("yyyyMMdd-HHmmss")
$outDir = Join-Path $PkgDir "results\phase-d-$stamp"
New-Item -ItemType Directory -Path $outDir -Force | Out-Null

$medians = [ordered]@{
    origin_equiv_pos_ms   = [math]::Round((Get-Median ($benchRuns | ForEach-Object { [double]$_.equiv_pos_ms })), 4)
    origin_equiv_neg_ms   = [math]::Round((Get-Median ($benchRuns | ForEach-Object { [double]$_.equiv_neg_ms })), 4)
    slp_transduce_100m_ms = [math]::Round((Get-Median ($benchRuns | ForEach-Object { [double]$_.slp_100m_ms })), 4)
    flat_100m_ms          = [math]::Round((Get-Median ($benchRuns | ForEach-Object { [double]$_.flat_100m_ms })), 4)
    speedup_100m          = [math]::Round((Get-Median ($benchRuns | ForEach-Object { [double]$_.speedup_100m })), 2)
    slp_transduce_17gb_ms = [math]::Round((Get-Median ($gbRuns | ForEach-Object { [double]$_.transduce_ms })), 4)
    resolve_10k_ms        = [math]::Round((Get-Median ($gbRuns | ForEach-Object { [double]$_.resolve_10k_ms })), 4)
    ns_per_resolve        = [math]::Round((Get-Median ($gbRuns | ForEach-Object { [double]$_.ns_per_resolve })), 1)
    peak_rss_17gb_mib     = [math]::Round((Get-Median ($gbRuns | ForEach-Object { [double]$_.peak_rss_mib })), 2)
}

$receipt = [ordered]@{
    schema        = "kitsune-origin-slp-phase-d-receipt-v1"
    generated_utc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    odin_version  = (& $OdinExe version) -join " "
    build_flags   = "-o:speed (bounds checks ON)"
    binary_path   = $BenchExe
    binary_sha256 = $ExeHash
    repetitions   = $Reps
    medians       = $medians
    invariants    = [ordered]@{
        in_100m_nodes     = $benchRuns[0].in_100m_nodes
        out_100m_nodes    = $benchRuns[0].out_100m_nodes
        out_100m_len      = $benchRuns[0].out_100m_len
        hash_parity       = $benchRuns[0].hash_parity
        virt_17gb_in      = $gbRuns[0].in_runes
        virt_17gb_out     = $gbRuns[0].out_runes
        virt_17gb_in_nodes = $gbRuns[0].in_nodes
        virt_17gb_out_nodes = $gbRuns[0].out_nodes
        verified_10k_origins = $gbRuns[0].verified_queries
    }
    bench_runs    = $benchRuns
    gb_runs       = $gbRuns
}

$receiptPath = Join-Path $outDir "PHASE-D-RECEIPT.json"
$receipt | ConvertTo-Json -Depth 8 | Set-Content -Path $receiptPath -Encoding UTF8
$receiptHash = (Get-FileHash -Path $receiptPath -Algorithm SHA256).Hash.ToLowerInvariant()
"$receiptHash  PHASE-D-RECEIPT.json" | Set-Content -Path "$receiptPath.sha256" -Encoding ASCII

Write-Host "[3/3] Receipt written: $receiptPath"
Write-Host "  SHA-256: $receiptHash"
Write-Host ("  MEDIANS: equiv=({0}ms / {1}ms) | slp_100m={2}ms vs flat={3}ms ({4}x) | 17gb={5}ms | 10k_resolve={6}ms ({7}ns/op) | 17gb_rss={8}MiB" -f `
    $medians.origin_equiv_pos_ms, $medians.origin_equiv_neg_ms, $medians.slp_transduce_100m_ms, $medians.flat_100m_ms, $medians.speedup_100m, $medians.slp_transduce_17gb_ms, $medians.resolve_10k_ms, $medians.ns_per_resolve, $medians.peak_rss_17gb_mib)
