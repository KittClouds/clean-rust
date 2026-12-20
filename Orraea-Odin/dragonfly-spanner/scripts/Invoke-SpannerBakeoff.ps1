param(
    [int]$Reps = 5,
    [int]$ItersPerRep = 5
)

$ErrorActionPreference = 'Stop'

$rustExe = 'C:\orraea-odin-target\rust-target\release\dragonfly-nfa-bench.exe'
$odinExe = 'C:\orraea-odin-target\dragonfly-spanner-bench.exe'
$receiptPath = 'C:\code land\clean-rust\Orraea-Odin\dragonfly-spanner\SPANNER-BAKEOFF-RECEIPT.json'

function Invoke-TimedProcess {
    param([string]$ExePath, [string]$Workload, [int]$Iters)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $ExePath
    $psi.Arguments = "$Workload $Iters"
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    $peakBytes = [int64]0
    $null = $proc.Start()
    $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
    $stderrTask = $proc.StandardError.ReadToEndAsync()
    while (-not $proc.HasExited) {
        try {
            $proc.Refresh()
            if ($proc.PeakWorkingSet64 -gt $peakBytes) {
                $peakBytes = $proc.PeakWorkingSet64
            }
        } catch {}
        Start-Sleep -Milliseconds 5
    }
    $proc.WaitForExit()
    try {
        $proc.Refresh()
        if ($proc.PeakWorkingSet64 -gt $peakBytes) {
            $peakBytes = $proc.PeakWorkingSet64
        }
    } catch {}
    $stdout = $stdoutTask.GetAwaiter().GetResult().Trim()
    $stderr = $stderrTask.GetAwaiter().GetResult().Trim()
    if ($proc.ExitCode -ne 0) {
        throw "Process $ExePath failed ($($proc.ExitCode)): $stderr"
    }
    $obj = $stdout | ConvertFrom-Json
    $obj | Add-Member -NotePropertyName 'peak_rss_mib' -NotePropertyValue ([Math]::Round($peakBytes / 1048576.0, 2)) -Force
    return $obj
}

function Get-Median([double[]]$vals) {
    $s = $vals | Sort-Object
    return [double]$s[[int]($s.Length / 2)]
}

$pairedWorkloads = @('W1_sparse', 'W2_capture_heavy', 'W3_capture_free')
$results = @()

foreach ($w in $pairedWorkloads) {
    $rustMedians = @()
    $odinMedians = @()
    $rustCompile = @()
    $odinCompile = @()
    $rustRss = @()
    $odinRss = @()
    $rustMatches = 0
    $odinMatches = 0
    $rustChecksum = ''
    $odinChecksum = ''

    for ($rep = 0; $rep -lt $Reps; $rep++) {
        if ($rep % 2 -eq 0) {
            $r = Invoke-TimedProcess -ExePath $rustExe -Workload $w -Iters $ItersPerRep
            $o = Invoke-TimedProcess -ExePath $odinExe -Workload $w -Iters $ItersPerRep
        } else {
            $o = Invoke-TimedProcess -ExePath $odinExe -Workload $w -Iters $ItersPerRep
            $r = Invoke-TimedProcess -ExePath $rustExe -Workload $w -Iters $ItersPerRep
        }

        if ($r.matches -ne $o.matches -or $r.checksum -ne $o.checksum) {
            throw "PARITY MISMATCH on $w rep=$rep`: Rust(matches=$($r.matches), sum=$($r.checksum)) vs Odin(matches=$($o.matches), sum=$($o.checksum))"
        }

        $rustMedians += [double]$r.median_ms
        $odinMedians += [double]$o.median_ms
        $rustCompile += [double]$r.compile_ms
        $odinCompile += [double]$o.compile_ms
        $rustRss += [double]$r.peak_rss_mib
        $odinRss += [double]$o.peak_rss_mib
        $rustMatches = $r.matches
        $odinMatches = $o.matches
        $rustChecksum = $r.checksum
        $odinChecksum = $o.checksum
    }

    $rMed = Get-Median $rustMedians
    $oMed = Get-Median $odinMedians
    $speedup = if ($oMed -gt 0) { [Math]::Round($rMed / $oMed, 2) } else { 0.0 }
    $rMtok = [Math]::Round((200000.0 / ($rMed / 1000.0)) / 1000000.0, 2)
    $oMtok = [Math]::Round((200000.0 / ($oMed / 1000.0)) / 1000000.0, 2)

    $results += [PSCustomObject]@{
        workload          = $w
        tokens            = 200000
        matches           = $rustMatches
        checksum          = $rustChecksum
        parity_verified   = ($rustMatches -eq $odinMatches -and $rustChecksum -eq $odinChecksum)
        rust_compile_ms   = [Math]::Round((Get-Median $rustCompile), 3)
        odin_compile_ms   = [Math]::Round((Get-Median $odinCompile), 3)
        rust_median_ms    = [Math]::Round($rMed, 3)
        odin_median_ms    = [Math]::Round($oMed, 3)
        speedup_vs_rust   = $speedup
        rust_mtok_per_s   = $rMtok
        odin_mtok_per_s   = $oMtok
        rust_peak_rss_mib = (Get-Median $rustRss)
        odin_peak_rss_mib = (Get-Median $odinRss)
        rust_reps_ms      = $rustMedians
        odin_reps_ms      = $odinMedians
    }
}

# W4 Layer 2 Showcase (Odin only)
$w4Medians = @()
$w4Compile = @()
$w4Rss = @()
$w4Matches = 0
$w4Sum = ''
for ($rep = 0; $rep -lt $Reps; $rep++) {
    $o4 = Invoke-TimedProcess -ExePath $odinExe -Workload 'W4_layer2_showcase' -Iters $ItersPerRep
    $w4Medians += [double]$o4.median_ms
    $w4Compile += [double]$o4.compile_ms
    $w4Rss += [double]$o4.peak_rss_mib
    $w4Matches = $o4.matches
    $w4Sum = $o4.checksum
}
$w4Med = Get-Median $w4Medians
$w4Mtok = [Math]::Round((200000.0 / ($w4Med / 1000.0)) / 1000000.0, 2)

$receipt = [PSCustomObject]@{
    campaign        = 'orraenix-dragonfly-spanner-a008'
    reps            = $Reps
    iters_per_rep   = $ItersPerRep
    odin_flags      = '-o:speed -microarch:native (bounds checks ON)'
    paired_results  = $results
    layer2_showcase = [PSCustomObject]@{
        workload          = 'W4_layer2_showcase'
        tokens            = 200000
        rules             = 8
        matches           = $w4Matches
        checksum          = $w4Sum
        odin_compile_ms   = [Math]::Round((Get-Median $w4Compile), 3)
        odin_median_ms    = [Math]::Round($w4Med, 3)
        odin_mtok_per_s   = $w4Mtok
        odin_peak_rss_mib = (Get-Median $w4Rss)
        odin_reps_ms      = $w4Medians
    }
}

$receipt | ConvertTo-Json -Depth 6 | Set-Content -Encoding UTF8 $receiptPath
$hash = (Get-FileHash $receiptPath -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Output "Receipt: $receiptPath"
Write-Output "SHA256:  $hash"
$results | Format-Table workload, matches, rust_median_ms, odin_median_ms, speedup_vs_rust, rust_mtok_per_s, odin_mtok_per_s, rust_peak_rss_mib, odin_peak_rss_mib -AutoSize
$receipt.layer2_showcase | Format-Table workload, matches, odin_compile_ms, odin_median_ms, odin_mtok_per_s, odin_peak_rss_mib -AutoSize
