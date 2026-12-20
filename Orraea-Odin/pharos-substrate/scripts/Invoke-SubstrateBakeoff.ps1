param(
    [int]$Reps = 5,
    [int]$ItersPerRep = 5
)

$ErrorActionPreference = 'Stop'

$rustExe = 'C:\orraea-odin-target\rust-target\release\pharos-substrate-rust-bench.exe'
$odinExe = 'C:\orraea-odin-target\pharos-substrate-bench.exe'
$receiptPath = 'C:\code land\clean-rust\Orraea-Odin\pharos-substrate\SUBSTRATE-BAKEOFF-RECEIPT.json'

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
            if ($proc.PeakWorkingSet64 -gt $peakBytes) { $peakBytes = $proc.PeakWorkingSet64 }
        } catch {}
        Start-Sleep -Milliseconds 5
    }
    $proc.WaitForExit()
    try {
        $proc.Refresh()
        if ($proc.PeakWorkingSet64 -gt $peakBytes) { $peakBytes = $proc.PeakWorkingSet64 }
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

$workloads = @('P1_narrative_64kb', 'P2_heavy_256kb')
$results = @()

foreach ($w in $workloads) {
    $rStruct = @(); $oStruct = @()
    $rLens   = @(); $oLens   = @()
    $rTotal  = @(); $oTotal  = @()
    $rRss    = @(); $oRss    = @()
    $oPart   = @()
    $lastR = $null; $lastO = $null

    for ($rep = 0; $rep -lt $Reps; $rep++) {
        if ($rep % 2 -eq 0) {
            $r = Invoke-TimedProcess -ExePath $rustExe -Workload $w -Iters $ItersPerRep
            $o = Invoke-TimedProcess -ExePath $odinExe -Workload $w -Iters $ItersPerRep
        } else {
            $o = Invoke-TimedProcess -ExePath $odinExe -Workload $w -Iters $ItersPerRep
            $r = Invoke-TimedProcess -ExePath $rustExe -Workload $w -Iters $ItersPerRep
        }
        if ($r.bytes -ne $o.bytes -or $r.chapters -ne $o.chapters -or $r.paragraphs -ne $o.paragraphs -or $r.base_chunks -ne $o.base_chunks -or $r.lens_chunks -ne $o.lens_chunks) {
            throw "STRUCTURAL MISMATCH on $w`: Rust=($($r.bytes)B ch=$($r.chapters) p=$($r.paragraphs) bc=$($r.base_chunks) lc=$($r.lens_chunks)) vs Odin=($($o.bytes)B ch=$($o.chapters) p=$($o.paragraphs) bc=$($o.base_chunks) lc=$($o.lens_chunks))"
        }
        if ($o.part_uncovered_bytes -ne 0) {
            throw "UNCOVERED BYTES $($o.part_uncovered_bytes) on $w"
        }
        $rStruct += [double]$r.struct_median_ms
        $oStruct += [double]$o.struct_median_ms
        $rLens   += [double]$r.lens_median_ms
        $oLens   += [double]$o.lens_median_ms
        $rTotal  += [double]$r.total_median_ms
        $oTotal  += [double]$o.total_median_ms
        $oPart   += [double]$o.part_median_ms
        $rRss    += [double]$r.peak_rss_mib
        $oRss    += [double]$o.peak_rss_mib
        $lastR = $r; $lastO = $o
    }

    $rTotMed = Get-Median $rTotal
    $oTotMed = Get-Median $oTotal
    $speedup = if ($oTotMed -gt 0) { [Math]::Round($rTotMed / $oTotMed, 2) } else { 0.0 }
    $rStrMed = Get-Median $rStruct
    $oStrMed = Get-Median $oStruct
    $strSpeedup = if ($oStrMed -gt 0) { [Math]::Round($rStrMed / $oStrMed, 2) } else { 0.0 }
    $rLnsMed = Get-Median $rLens
    $oLnsMed = Get-Median $oLens
    $lnsSpeedup = if ($oLnsMed -gt 0) { [Math]::Round($rLnsMed / $oLnsMed, 2) } else { 0.0 }

    $results += [PSCustomObject]@{
        workload               = $w
        bytes                  = $lastR.bytes
        chapters               = $lastR.chapters
        paragraphs             = $lastR.paragraphs
        sentences              = $lastR.sentences
        rust_base_chunks       = $lastR.base_chunks
        odin_base_chunks       = $lastO.base_chunks
        rust_uncovered_bytes   = $lastR.uncovered_bytes
        odin_partitions        = $lastO.partitions
        odin_part_uncovered    = $lastO.part_uncovered_bytes
        rust_lens_chunks       = $lastR.lens_chunks
        odin_lens_chunks       = $lastO.lens_chunks
        rust_struct_ms         = [Math]::Round($rStrMed, 3)
        odin_struct_ms         = [Math]::Round($oStrMed, 3)
        struct_speedup         = $strSpeedup
        rust_lens_ms           = [Math]::Round($rLnsMed, 3)
        odin_lens_ms           = [Math]::Round($oLnsMed, 3)
        lens_speedup           = $lnsSpeedup
        odin_part_ms           = [Math]::Round((Get-Median $oPart), 3)
        rust_total_ms          = [Math]::Round($rTotMed, 3)
        odin_total_ms          = [Math]::Round($oTotMed, 3)
        total_speedup          = $speedup
        rust_peak_rss_mib      = (Get-Median $rRss)
        odin_peak_rss_mib      = (Get-Median $oRss)
    }
}

$receipt = [PSCustomObject]@{
    campaign      = 'orraenix-pharos-substrate-a009'
    reps          = $Reps
    iters_per_rep = $ItersPerRep
    odin_flags    = '-o:speed -microarch:native (bounds checks ON)'
    results       = $results
}

$receipt | ConvertTo-Json -Depth 6 | Set-Content -Encoding UTF8 $receiptPath
$hash = (Get-FileHash $receiptPath -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Output "Receipt: $receiptPath"
Write-Output "SHA256:  $hash"
$results | Format-Table workload, bytes, rust_struct_ms, odin_struct_ms, struct_speedup, rust_lens_ms, odin_lens_ms, lens_speedup, rust_total_ms, odin_total_ms, total_speedup, rust_uncovered_bytes, odin_part_uncovered -AutoSize
