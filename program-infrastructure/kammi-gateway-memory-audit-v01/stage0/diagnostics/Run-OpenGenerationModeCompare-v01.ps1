param(
    [Parameter(Mandatory=$true)][string]$ProbeExe,
    [Parameter(Mandatory=$true)][string]$StoreDir,
    [Parameter(Mandatory=$true)][string]$GenerationId,
    [Parameter(Mandatory=$true)][string]$OutputRoot,
    [int]$Repeats = 3
)

$ErrorActionPreference = 'Stop'
$ProbeExe = (Resolve-Path -LiteralPath $ProbeExe).Path
$StoreDir = (Resolve-Path -LiteralPath $StoreDir).Path
$manifestPath = Join-Path (Join-Path (Join-Path $StoreDir 'generations') $GenerationId) 'manifest.json'
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
if ($manifest.generation_id -ne $GenerationId) { throw 'Generation identity mismatch.' }
New-Item -ItemType Directory -Force -Path $OutputRoot | Out-Null

function Quote-Argument([string]$Value) { '"' + $Value.Replace('"','\"') + '"' }
$summaries = [System.Collections.Generic.List[object]]::new()
foreach ($mode in @('concurrent','sequential')) {
    for ($run = 1; $run -le $Repeats; $run++) {
        $runDir = Join-Path $OutputRoot (('{0}-r{1:d2}' -f $mode,$run))
        New-Item -ItemType Directory -Force -Path $runDir | Out-Null
        $marker = Join-Path $runDir 'phase.txt'
        $stdoutPath = Join-Path $runDir 'probe.stdout.json'
        $stderrPath = Join-Path $runDir 'probe.stderr.txt'
        $csvPath = Join-Path $runDir 'process-memory.csv'
        Remove-Item -LiteralPath $marker,$stdoutPath,$stderrPath,$csvPath -ErrorAction SilentlyContinue

        $psi = [System.Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $ProbeExe
        $psi.Arguments = @($StoreDir,$GenerationId,$marker | ForEach-Object { Quote-Argument ([string]$_) }) -join ' '
        $psi.WorkingDirectory = (Get-Location).Path
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.EnvironmentVariables['KAMMI_STAGE0_PHASE_MARKER'] = $marker
        $psi.EnvironmentVariables['KAMMI_STAGE0_PHASE_PAUSE_MS'] = '150'
        if ($mode -eq 'sequential') {
            $psi.EnvironmentVariables['KAMMI_STAGE0_SEQUENTIAL_LOAD'] = '1'
        } else {
            $psi.EnvironmentVariables.Remove('KAMMI_STAGE0_SEQUENTIAL_LOAD')
        }

        $process = [System.Diagnostics.Process]::Start($psi)
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()
        $clock = [System.Diagnostics.Stopwatch]::StartNew()
        $samples = [System.Collections.Generic.List[object]]::new()
        while (-not $process.HasExited) {
            $phaseName = 'starting'
            if (Test-Path -LiteralPath $marker) {
                try {
                    $parts = (Get-Content -LiteralPath $marker -Raw).Trim() -split "`t",2
                    if ($parts.Count -gt 1) { $phaseName = $parts[1] } else { $phaseName = $parts[0] }
                } catch { }
            }
            try {
                $p = Get-Process -Id $process.Id -ErrorAction Stop
                $samples.Add([pscustomobject]@{
                    elapsed_ms = $clock.Elapsed.TotalMilliseconds
                    phase = $phaseName
                    private_bytes = [long]$p.PrivateMemorySize64
                    working_set_bytes = [long]$p.WorkingSet64
                })
            } catch { }
            Start-Sleep -Milliseconds 25
        }
        $process.WaitForExit()
        $stdout = $stdoutTask.Result
        $stderr = $stderrTask.Result
        Set-Content -LiteralPath $stdoutPath -Value $stdout -Encoding UTF8
        Set-Content -LiteralPath $stderrPath -Value $stderr -Encoding UTF8
        if ($samples.Count -gt 0) { $samples | Export-Csv -LiteralPath $csvPath -NoTypeInformation -Encoding UTF8 }
        if ($process.ExitCode -ne 0) { throw "Probe failed in $mode run $run; inspect $stderrPath" }

        $probe = $stdout.Trim() | ConvertFrom-Json
        $phasePeaks = @($samples | Group-Object phase | ForEach-Object {
            [pscustomobject]@{
                phase = $_.Name
                samples = $_.Count
                peak_private_bytes = [long](($_.Group | Measure-Object private_bytes -Maximum).Maximum)
                peak_working_set_bytes = [long](($_.Group | Measure-Object working_set_bytes -Maximum).Maximum)
            }
        })
        $summary = [pscustomobject]@{
            mode = $mode
            repeat = $run
            generation_id = $probe.generation_id
            open_ms = $probe.open_ms
            open_timings = $probe.open_timings
            allocator_after_open = $probe.after_open
            allocator_peak = $probe.after_open.peak_requested_bytes
            process_peak_private_bytes = [long](($samples | Measure-Object private_bytes -Maximum).Maximum)
            process_peak_working_set_bytes = [long](($samples | Measure-Object working_set_bytes -Maximum).Maximum)
            phase_peaks = $phasePeaks
            stdout_path = $stdoutPath
            stderr_nonempty = -not [string]::IsNullOrWhiteSpace($stderr)
            sample_count = $samples.Count
        }
        $summaries.Add($summary)
        $summary | ConvertTo-Json -Depth 8 -Compress | Write-Output
    }
}

$final = [ordered]@{
    schema = 'kammi-stage0-open-generation-loader-mode-comparison/v1'
    generation_id = $GenerationId
    manifest_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $manifestPath).Hash
    repeats_per_mode = $Repeats
    source_manifest_file_count = (Get-Member -InputObject $manifest.file_hashes -MemberType NoteProperty | Measure-Object).Count
    mode_summaries = @($summaries)
    limits = @(
        'Private Bytes and Working Set are sampled externally at 25 ms; sub-sample spikes may be missed.',
        'Sequential mode is diagnostic only and is not a serving-path change.',
        'No embedder, retrieval query, corpus text export, or live gateway operation is performed.'
    )
}
$final | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $OutputRoot 'comparison.json') -Encoding UTF8
