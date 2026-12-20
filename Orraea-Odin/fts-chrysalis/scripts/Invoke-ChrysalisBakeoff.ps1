param(
    [ValidateRange(3, 9)]
    [int]$Repetitions = 5,
    [switch]$Scale200K
)

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$rustExe = 'C:\orraea-odin-target\chrysalis-bench-rust\release\chrysalis-rust-bench.exe'
$odinExe = 'C:\orraea-odin-target\chrysalis-odin-bench.exe'
if (-not (Test-Path -LiteralPath $rustExe) -or -not (Test-Path -LiteralPath $odinExe)) {
    throw 'Build both release benchmark executables before running this script.'
}

$stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ')
$runDir = Join-Path $project "results\paired-$stamp"
New-Item -ItemType Directory -Path $runDir -Force | Out-Null
$scenarios = @('build', 'lookup', 'mixed', 'map_lookup', 'map_mixed', 'prefix', 'substring', 'match_all', 'match_none', 'stream', 'bulk', 'rebuild')
$samples = [System.Collections.Generic.List[object]]::new()
$pairs = [System.Collections.Generic.List[object]]::new()

function Invoke-Sample([string]$Engine, [string]$Exe, [string]$Scenario, [int]$Rep) {
    $info = [System.Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $Exe
    $info.ArgumentList.Add($Scenario)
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
    $record = [ordered]@{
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
    }
    return [pscustomobject]$record
}

foreach ($scenario in $scenarios) {
    for ($rep = 0; $rep -lt $Repetitions; $rep++) {
        if (($rep % 2) -eq 0) {
            $rust = Invoke-Sample 'rust' $rustExe $scenario $rep
            $odin = Invoke-Sample 'odin' $odinExe $scenario $rep
        } else {
            $odin = Invoke-Sample 'odin' $odinExe $scenario $rep
            $rust = Invoke-Sample 'rust' $rustExe $scenario $rep
        }
        foreach ($field in @('count', 'checksum', 'final_len', 'rebuilds')) {
            if ($rust.$field -ne $odin.$field) {
                throw "Parity mismatch for $scenario/${field}: Rust=$($rust.$field), Odin=$($odin.$field)"
            }
        }
        $samples.Add($rust)
        $samples.Add($odin)
        $pairs.Add([pscustomobject]@{
            scenario = $scenario
            repetition = $rep
            count = $rust.count
            checksum = $rust.checksum
            final_len = $rust.final_len
            rebuilds = $rust.rebuilds
            rust_elapsed_ns = $rust.elapsed_ns
            odin_elapsed_ns = $odin.elapsed_ns
            rust_peak_working_set_bytes = $rust.process_peak_working_set_bytes
            odin_peak_working_set_bytes = $odin.process_peak_working_set_bytes
        })
    }
}

if ($Scale200K) {
    $rust = Invoke-Sample 'rust' $rustExe 'scale200' 0
    $odin = Invoke-Sample 'odin' $odinExe 'scale200' 0
    foreach ($field in @('count', 'checksum', 'final_len', 'rebuilds')) {
        if ($rust.$field -ne $odin.$field) {
            throw "Scale-200K parity mismatch for ${field}: Rust=$($rust.$field), Odin=$($odin.$field)"
        }
    }
    $samples.Add($rust)
    $samples.Add($odin)
    $pairs.Add([pscustomobject]@{
        scenario = 'scale200'
        repetition = 0
        count = $rust.count
        checksum = $rust.checksum
        final_len = $rust.final_len
        rebuilds = $rust.rebuilds
        rust_elapsed_ns = $rust.elapsed_ns
        odin_elapsed_ns = $odin.elapsed_ns
        rust_peak_working_set_bytes = $rust.process_peak_working_set_bytes
        odin_peak_working_set_bytes = $odin.process_peak_working_set_bytes
        rust_set_build_ns = $rust.set_build_ns
        odin_set_build_ns = $odin.set_build_ns
        rust_map_build_ns = $rust.map_build_ns
        odin_map_build_ns = $odin.map_build_ns
        rust_set_base_bytes = $rust.set_base_bytes
        odin_set_base_bytes = $odin.set_base_bytes
        rust_map_base_bytes = $rust.map_base_bytes
        odin_map_base_bytes = $odin.map_base_bytes
    })
}

$sourceRecords = foreach ($file in Get-ChildItem (Join-Path $project 'src') -Filter '*.odin' -File | Sort-Object Name) {
    [pscustomobject]@{ path = "src/$($file.Name)"; sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant() }
}
$benchSources = @(
    [pscustomobject]@{ path = 'bench/odin/main.odin'; sha256 = (Get-FileHash (Join-Path $project 'bench/odin/main.odin') -Algorithm SHA256).Hash.ToLowerInvariant() },
    [pscustomobject]@{ path = 'bench/rust/src/main.rs'; sha256 = (Get-FileHash (Join-Path $project 'bench/rust/src/main.rs') -Algorithm SHA256).Hash.ToLowerInvariant() },
    [pscustomobject]@{ path = 'bench/rust/Cargo.toml'; sha256 = (Get-FileHash (Join-Path $project 'bench/rust/Cargo.toml') -Algorithm SHA256).Hash.ToLowerInvariant() },
    [pscustomobject]@{ path = 'bench/rust/Cargo.lock'; sha256 = (Get-FileHash (Join-Path $project 'bench/rust/Cargo.lock') -Algorithm SHA256).Hash.ToLowerInvariant() }
)
$incumbentRoot = Join-Path (Split-Path -Parent (Split-Path -Parent $project)) 'rust\incremental-fst'
$incumbentSources = foreach ($file in Get-ChildItem $incumbentRoot -Recurse -File | Where-Object { $_.Extension -eq '.rs' } | Sort-Object FullName) {
    [pscustomobject]@{
        path = 'rust/incremental-fst/' + $file.FullName.Substring($incumbentRoot.Length + 1).Replace('\', '/')
        sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    }
}
$incumbentPackage = @(
    [pscustomobject]@{ path = 'rust/incremental-fst/Cargo.toml'; sha256 = (Get-FileHash (Join-Path $incumbentRoot 'Cargo.toml') -Algorithm SHA256).Hash.ToLowerInvariant() },
    [pscustomobject]@{ path = 'rust/incremental-fst/Cargo.lock'; sha256 = (Get-FileHash (Join-Path $incumbentRoot 'Cargo.lock') -Algorithm SHA256).Hash.ToLowerInvariant() },
    [pscustomobject]@{ path = 'scripts/Invoke-ChrysalisBakeoff.ps1'; sha256 = (Get-FileHash $PSCommandPath -Algorithm SHA256).Hash.ToLowerInvariant() },
    [pscustomobject]@{ path = 'CHRY-SCOPE.md'; sha256 = (Get-FileHash (Join-Path $project 'CHRY-SCOPE.md') -Algorithm SHA256).Hash.ToLowerInvariant() },
    [pscustomobject]@{ path = 'README.md'; sha256 = (Get-FileHash (Join-Path $project 'README.md') -Algorithm SHA256).Hash.ToLowerInvariant() }
)
$processor = Get-CimInstance Win32_Processor | Select-Object -First 1
$environment = [ordered]@{
    os = [System.Runtime.InteropServices.RuntimeInformation]::OSDescription
    architecture = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
    processor = $processor.Name
    logical_processors = $processor.NumberOfLogicalProcessors
    odin = ((& 'C:\Tools\Odin\dev-2026-12\odin.exe' version 2>&1 | Out-String).Trim())
    rustc = ((& rustc --version 2>&1 | Out-String).Trim())
    cargo = ((& cargo --version 2>&1 | Out-String).Trim())
    rust_benchmark_target = 'release, --offline --locked'
    odin_benchmark_target = 'optimized, -o:speed'
}
$workload = "50,000 eight-byte little-endian keys; fixed seeds; $Repetitions sequential paired runs per scenario, alternating engine order. Internal elapsed time excludes key-pool construction and base setup for lookup/search/mutation/rebuild scenarios; build includes inserts and final compact build."
if ($Scale200K) { $workload += ' One additional non-statistical 200,000-key capacity pair builds set and map sequentially, then checks sampled map values.' }
$receipt = [ordered]@{
    title = 'Chrysalis Odin paired bakeoff'
    run_id = $stamp
    repetitions_per_scenario = $Repetitions
    workload = $workload
    parity_gate = 'PASS for each pair: returned count, checksum, final logical length, and rebuild count matched.'
    source_commit = (& git -C (Split-Path -Parent (Split-Path -Parent $project)) rev-parse HEAD).Trim()
    environment = $environment
    rust_executable = [ordered]@{ path = $rustExe; size_bytes = (Get-Item $rustExe).Length; sha256 = (Get-FileHash $rustExe -Algorithm SHA256).Hash.ToLowerInvariant() }
    odin_executable = [ordered]@{ path = $odinExe; size_bytes = (Get-Item $odinExe).Length; sha256 = (Get-FileHash $odinExe -Algorithm SHA256).Hash.ToLowerInvariant() }
    source_files = @($sourceRecords) + $benchSources + @($incumbentSources) + $incumbentPackage
    notes = @(
        'base_bytes_reported differs by representation: Rust reports serialized FST bytes; Odin reports allocated node and arc array capacities. Treat these as descriptive, not byte-for-byte equivalent storage formats.',
        'process_peak_working_set_bytes is Windows process peak working set, not allocator live heap.',
        'One scenario per process. No concurrent benchmark processes are launched.',
        'Windows PeakWorkingSet64 is sampled while each child is alive and describes the full child process lifecycle, including workload setup; it is not isolated live-heap attribution.',
        'Search scenarios exercise specialized prefix, unanchored byte-substring, match-all and match-none predicates; generic Rust Automaton extensibility is not claimed for Odin.',
        'Odin map values use output pushing on arcs and the root; its checkpoint format is version 2. Map lookup parity is checked against exact u64 values.',
        'Odin reuses closed builder-frontier nodes and arcs during sorted construction; this implementation change was motivated by the preserved earlier peak-working-set receipt.',
        'The rebuild scenario times the threshold-crossing insertion after a 50,000-key base and 9,999 prepared additions.',
        'The persistent formats differ; checkpoint byte compatibility and checkpoint encode/decode cost are outside this timing comparison.',
        'Compiler/runtime defaults differ; both binaries are optimized release builds, but code generation flags are not made identical.'
    )
    samples = @($samples)
    matched_pairs = @($pairs)
}
$jsonPath = Join-Path $runDir 'BAKEOFF-RECEIPT.json'
[System.IO.File]::WriteAllText($jsonPath, ($receipt | ConvertTo-Json -Depth 8))
Write-Output $jsonPath
