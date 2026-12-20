param(
    [int]$Reps = 5
)

$ErrorActionPreference = "Stop"
$OdinExe = "C:\Tools\Odin\dev-2026-12\odin.exe"
$PkgDir = "C:\code land\clean-rust\Orraea-Odin\chrysalis-code"
$TargetDir = "C:\orraea-odin-target"
$BenchExe = Join-Path $TargetDir "chrysalis-code-bench.exe"

if (-not (Test-Path $TargetDir)) { New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null }

Write-Host "[1/3] Building chrysalis-code-bench.exe (-o:speed, bounds checks ON)..."
Push-Location $PkgDir
& $OdinExe build bench -collection:chrysalis_code=. -o:speed -out:$BenchExe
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

Write-Host "[2/3] Running $Reps repetitions of 500k Foundry-scale benchmark..."
$runs = @()
$peakRssList = @()

for ($r = 1; $r -le $Reps; $r++) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $BenchExe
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
        Start-Sleep -Milliseconds 15
    }
    try {
        $proc.Refresh()
        if ($proc.PeakWorkingSet64 -gt $peakBytes) { $peakBytes = $proc.PeakWorkingSet64 }
    } catch {}
    $stdout = $proc.StandardOutput.ReadToEnd().Trim()
    $stderr = $proc.StandardError.ReadToEnd().Trim()
    if ($proc.ExitCode -ne 0) {
        Write-Error "Bench rep $r failed (exit $($proc.ExitCode)): $stderr"
        exit 1
    }
    $obj = $stdout | ConvertFrom-Json
    $peakMib = [math]::Round($peakBytes / (1024.0 * 1024.0), 2)
    $obj | Add-Member -NotePropertyName "peak_rss_mib" -NotePropertyValue $peakMib
    $runs += $obj
    $peakRssList += $peakMib
    Write-Host ("  rep {0}/{1}: build={2}ms exact_100k={3}ms acl_1k={4}ms hump_1k={5}ms fuzzy_200={6}ms tx12={7}ms arena={8}MiB rss={9}MiB" -f `
        $r, $Reps, $obj.build_500k_ms, $obj.exact_100k_ms, $obj.acl_1k_ms, $obj.hump_1k_ms, $obj.fuzzy_200_ms, $obj.tx_replace_12_files_ms, $obj.arena_mib, $peakMib)
}

$stamp = (Get-Date).ToString("yyyyMMdd-HHmmss")
$outDir = Join-Path $PkgDir "results\code-$stamp"
New-Item -ItemType Directory -Path $outDir -Force | Out-Null

$medians = [ordered]@{
    build_500k_ms          = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.build_500k_ms })), 3)
    arena_mib              = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.arena_mib })), 2)
    peak_rss_mib           = [math]::Round((Get-Median $peakRssList), 2)
    exact_100k_ms          = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.exact_100k_ms })), 3)
    acl_1k_ms              = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.acl_1k_ms })), 3)
    hump_1k_ms             = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.hump_1k_ms })), 3)
    fuzzy_200_ms           = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.fuzzy_200_ms })), 3)
    tx_replace_12_files_ms = [math]::Round((Get-Median ($runs | ForEach-Object { [double]$_.tx_replace_12_files_ms })), 3)
}

$receipt = [ordered]@{
    schema                  = "chrysalis-code-bakeoff-receipt-v1"
    generated_utc           = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    odin_version            = (& $OdinExe version) -join " "
    build_flags             = "-o:speed (bounds checks ON)"
    binary_path             = $BenchExe
    binary_sha256           = $ExeHash
    repetitions             = $Reps
    corpus                  = [ordered]@{
        n_syms         = $runs[0].n_syms
        n_files        = $runs[0].n_files
        repos          = 64
        restricted_pct = 1.0
    }
    medians                 = $medians
    invariants              = [ordered]@{
        exact_hits          = $runs[0].exact_hits
        acl_hits            = $runs[0].acl_hits
        acl_pruned_nodes    = $runs[0].acl_pruned_nodes
        acl_violations      = $runs[0].acl_violations
        hump_hits           = $runs[0].hump_hits
        hump_pruned_nodes   = $runs[0].hump_pruned_nodes
        fuzzy_hits          = $runs[0].fuzzy_hits
        fuzzy_pruned_acl    = $runs[0].fuzzy_pruned_acl
        final_symbol_count  = $runs[0].final_symbol_count
    }
    runs                    = $runs
}

$receiptPath = Join-Path $outDir "CHRYSALIS-CODE-RECEIPT.json"
$receipt | ConvertTo-Json -Depth 8 | Set-Content -Path $receiptPath -Encoding UTF8
$receiptHash = (Get-FileHash -Path $receiptPath -Algorithm SHA256).Hash.ToLowerInvariant()
"$receiptHash  CHRYSALIS-CODE-RECEIPT.json" | Set-Content -Path "$receiptPath.sha256" -Encoding ASCII

Write-Host "[3/3] Receipt written: $receiptPath"
Write-Host "  SHA-256: $receiptHash"
Write-Host ("  MEDIANS: build_500k={0}ms | arena={1}MiB | peak_rss={2}MiB | exact_100k={3}ms | acl_1k={4}ms | hump_1k={5}ms | fuzzy_200={6}ms | tx12={7}ms" -f `
    $medians.build_500k_ms, $medians.arena_mib, $medians.peak_rss_mib, $medians.exact_100k_ms, $medians.acl_1k_ms, $medians.hump_1k_ms, $medians.fuzzy_200_ms, $medians.tx_replace_12_files_ms)
