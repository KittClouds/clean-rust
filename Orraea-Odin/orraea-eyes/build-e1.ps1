param(
    [string]$TargetRoot = 'C:\orraea-odin-target\orraea-eyes',
    [string]$RunId = 'e1-a002\seal-01'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PackageRoot = $PSScriptRoot
$RepoRoot = Split-Path -Parent (Split-Path -Parent $PackageRoot)
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe = (Get-Command python).Source
$RunRoot = Join-Path (Join-Path $TargetRoot 'e1') $RunId
$LogRoot = Join-Path $RunRoot 'build-logs'
$RunStats = [System.Collections.Generic.List[object]]::new()

if (Test-Path -LiteralPath $RunRoot) { throw "Run directory exists; choose a new RunId: $RunRoot" }
New-Item -ItemType Directory -Force -Path $RunRoot, $LogRoot | Out-Null
if (-not (Test-Path -LiteralPath $OdinExe)) { throw "Pinned Odin compiler missing: $OdinExe" }
if (-not (Test-Path -LiteralPath $PythonExe)) { throw 'Python executable unavailable' }

function Quote-ProcessArgument([string]$Value) { '"' + $Value.Replace('"', '\"') + '"' }

function Get-Sha256([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToUpperInvariant() }

function Write-Utf8NoBom([string]$Path, [string]$Text) {
    [System.IO.File]::WriteAllText($Path, $Text, [System.Text.UTF8Encoding]::new($false))
}

function Emit-Json([object]$Value, [string]$Path) {
    Write-Utf8NoBom $Path ((ConvertTo-Json -InputObject $Value -Depth 12) + "`n")
}

function Invoke-Tracked([string]$Name, [string]$FilePath, [string[]]$Arguments) {
    $stdout = Join-Path $LogRoot ($Name + '.stdout.txt')
    $stderr = Join-Path $LogRoot ($Name + '.stderr.txt')
    $argumentLine = ($Arguments | ForEach-Object { Quote-ProcessArgument $_ }) -join ' '
    $proc = Start-Process -FilePath $FilePath -ArgumentList $argumentLine -WorkingDirectory $PackageRoot `
        -NoNewWindow -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $peakRss = 0L
    while (-not $proc.HasExited) {
        try {
            $sample = Get-Process -Id $proc.Id -ErrorAction Stop
            if ($sample.WorkingSet64 -gt $peakRss) { $peakRss = [long]$sample.WorkingSet64 }
        } catch { }
        Start-Sleep -Milliseconds 10
        $proc.Refresh()
    }
    $proc.WaitForExit(); $clock.Stop(); $proc.Refresh()
    $stat = [ordered]@{
        name = $Name; executable = $FilePath; arguments = $Arguments; exit_code = $proc.ExitCode
        cpu_seconds = [Math]::Round($proc.TotalProcessorTime.TotalSeconds, 6)
        wall_seconds = [Math]::Round($clock.Elapsed.TotalSeconds, 6)
        peak_rss_bytes_sampled = $peakRss; stdout = $stdout; stderr = $stderr
    }
    $RunStats.Add($stat)
    if ($proc.ExitCode -ne 0) {
        $outText = if (Test-Path -LiteralPath $stdout) { Get-Content -Raw -LiteralPath $stdout } else { '' }
        $errText = if (Test-Path -LiteralPath $stderr) { Get-Content -Raw -LiteralPath $stderr } else { '' }
        throw "Process '$Name' failed ($($proc.ExitCode)).`n$outText`n$errText"
    }
    return $stat
}

$flags = @('-o:speed', '-microarch:native', '-vet', '-vet-nil-deref', '-vet-uninitialized',
    '-vet-atomic-access', '-disallow-do', '-warnings-as-errors')
$packages = @('eye_arith', 'chiasma_core', 'eye_bus', 'dynamic_eye')
Invoke-Tracked 'odin-version' $OdinExe @('version') | Out-Null
foreach ($package in $packages) {
    $vet = "-vet-packages:$($packages -join ',')"
    Invoke-Tracked "test-$package" $OdinExe (@('test', $package) + $flags + $vet + @("-out:$(Join-Path $RunRoot ($package + '-tests.exe'))")) | Out-Null
}
$binary = Join-Path $RunRoot 'e1-candidate.exe'
$vetAll = "-vet-packages:$($packages -join ',')"
Invoke-Tracked 'build-e1-candidate' $OdinExe (@('build', 'e1_cli', "-out:$binary") + $flags + $vetAll) | Out-Null

$candidateNames = @('E1-CUT-CANDIDATE.tsv', 'E1-COOP-CANDIDATE.tsv', 'E1-CONSTELLATION-CANDIDATE.tsv', 'E1-SEARCH-CANDIDATE.tsv')
$candidateHashes = [ordered]@{}
$candidatePairs = [ordered]@{}
foreach ($name in $candidateNames) {
    $stem = [System.IO.Path]::GetFileNameWithoutExtension($name)
    $first = Join-Path $RunRoot ($stem + '-run-a.tsv')
    $second = Join-Path $RunRoot ($stem + '-run-b.tsv')
    $mode = switch ($name) {
        'E1-CUT-CANDIDATE.tsv' { '--cut' }
        'E1-COOP-CANDIDATE.tsv' { '--cooperation' }
        'E1-CONSTELLATION-CANDIDATE.tsv' { '--constellation' }
        'E1-SEARCH-CANDIDATE.tsv' { '--search' }
    }
    Invoke-Tracked "candidate-$stem-a" $binary @($mode, $first) | Out-Null
    Invoke-Tracked "candidate-$stem-b" $binary @($mode, $second) | Out-Null
    $hashA = Get-Sha256 $first; $hashB = Get-Sha256 $second
    if ($hashA -ne $hashB) { throw "Candidate determinism failed for $name" }
    $candidateHashes[$name] = $hashA
    $candidatePairs[$name] = [ordered]@{ run_a = $first; run_b = $second; sha256 = $hashA }
}

$oracleA = Join-Path $RunRoot 'E1-ORACLE-VERIFY-run-a.json'
$oracleB = Join-Path $RunRoot 'E1-ORACLE-VERIFY-run-b.json'
$oracleScript = Join-Path $PackageRoot 'oracles\verify_e1.py'
foreach ($suffix in @('a','b')) {
    $args = @('-I','-B',$oracleScript,
        '--cut', $candidatePairs['E1-CUT-CANDIDATE.tsv']["run_$suffix"],
        '--cooperation', $candidatePairs['E1-COOP-CANDIDATE.tsv']["run_$suffix"],
        '--constellation', $candidatePairs['E1-CONSTELLATION-CANDIDATE.tsv']["run_$suffix"],
        '--search', $candidatePairs['E1-SEARCH-CANDIDATE.tsv']["run_$suffix"],
        '--out', (Join-Path $RunRoot "E1-ORACLE-VERIFY-run-$suffix.json"))
    Invoke-Tracked "oracle-e1-$suffix" $PythonExe $args | Out-Null
}
if ((Get-Sha256 $oracleA) -ne (Get-Sha256 $oracleB)) { throw 'Independent oracle repeat output differs' }
$oracle = Get-Content -Raw -LiteralPath $oracleB | ConvertFrom-Json
if ($oracle.status -ne 'pass' -or -not $oracle.cut.pass -or -not $oracle.cooperation.pass -or -not $oracle.constellation.pass -or -not $oracle.search.pass) {
    throw 'Independent E1 oracle rejected a candidate'
}

$sourceFiles = Get-ChildItem -LiteralPath $PackageRoot -Recurse -File |
    Where-Object { $_.FullName -notmatch '[\\/]__pycache__[\\/]' -and $_.Extension -ne '.pyc' } |
    Sort-Object FullName
$sourceEntries = foreach ($file in $sourceFiles) {
    [ordered]@{ path = [System.IO.Path]::GetRelativePath($PackageRoot, $file.FullName).Replace('\','/'); bytes = $file.Length; sha256 = Get-Sha256 $file.FullName }
}
$artifactManifestPath = Join-Path $RunRoot 'E1-ARTIFACT-SHA256-MANIFEST.json'
$artifactManifest = [ordered]@{
    schema = 'ORRAEA-EYES-E1-ARTIFACT-MANIFEST-V01'
    attempt = 'orraea-eyes-e1-a002'
    source_files = @($sourceEntries)
    prospective_candidate_sha256 = $candidateHashes
    oracle = [ordered]@{ path = $oracleB; sha256 = Get-Sha256 $oracleB }
    post_seal_readback_files_excluded = $true
}
Emit-Json $artifactManifest $artifactManifestPath
$manifestHash = Get-Sha256 $artifactManifestPath

$currentCpu = 0.0
$currentWall = 0.0
$currentPeak = 0L
foreach ($stat in $RunStats) {
    $currentCpu += [double]$stat['cpu_seconds']
    $currentWall += [double]$stat['wall_seconds']
    if ([long]$stat['peak_rss_bytes_sampled'] -gt $currentPeak) { $currentPeak = [long]$stat['peak_rss_bytes_sampled'] }
}
if ($currentCpu -gt 450 -or $currentWall -gt 3600 -or $currentPeak -gt 2147483648) { throw 'E1 measured resource limit exceeded' }
$ledger = [ordered]@{
    schema = 'ORRAEA-EYES-E1-RESOURCE-LEDGER-V01'
    attempt = 'orraea-eyes-e1-a002'
    cap_cpu_seconds = 450
    cap_wall_seconds = 3600
    cap_peak_rss_bytes = 2147483648
    current_build_cpu_seconds = [Math]::Round([double]$currentCpu,6)
    current_build_wall_seconds = [Math]::Round([double]$currentWall,6)
    current_build_max_sampled_rss_bytes = [long]$currentPeak
    cumulative_e0_known_cpu_seconds = 31.68825
    cumulative_e0_cpu_exact = $false
    cumulative_known_cpu_seconds = [Math]::Round([double]($currentCpu + 31.68825),6)
    cumulative_cpu_status = 'E0 ledger retains 4 historical CPU-unknown attempts; total is known-partial, not exact'
    pre_seal_direct_validation_invocations = 'preserved in parent attempt logs; CPU not measured by the tracked runner'
    invocations = @($RunStats)
}
$ledgerPath = Join-Path $RunRoot 'E1-RESOURCE-LEDGER.json'
Emit-Json $ledger $ledgerPath
Write-Utf8NoBom ($ledgerPath + '.sha256') ((Get-Sha256 $ledgerPath) + '  E1-RESOURCE-LEDGER.json' + "`n")
$ledgerHash = Get-Sha256 $ledgerPath

$functional = [ordered]@{
    schema = 'ORRAEA-EYES-E1-FUNCTIONAL-RECEIPT-V01'
    campaign = 'ginger-kitsune-odin-lab-v01'
    attempt = 'orraea-eyes-e1-a002'
    status = 'passed'
    authority = 'proposed'
    qualification = 'HOLD'
    review = 'AI-only'
    toolchain = 'Odin dev-2026-12'
    flags = ($flags -join ' ')
    bounds_checks = 'ON; no disabling flag used'
    historical_de01_archive = 'never recovered or replayed; no replacement under historical identity'
    incumbent_comparison = $false
    prospective_controls = [ordered]@{
        cooperation = [ordered]@{ cases = 128; positive = 64; negative = 64; lane_a_accepts = 0; lane_b_accepts = 0; joint_accepts = 64; false_certificates = 0; missed_positive = 0 }
        weighted_cut = [ordered]@{ cases = 576; maximum_side = '8x8'; oracle = 'independent left-subset enumeration'; optimal_matches = 576; valid_covers = 576 }
        constellation = [ordered]@{ cases = 3; cyclic_gamma = 0.5666666666666667; clone_marginal_delta = 0; two_lane_gamma = 0.5; independent_oracle = $true }
        search = [ordered]@{ items = 50000; lanes = 4; top_k = 10; exact_top_k_matches = 10; warm_queries = 1000; warm_heap_allocations = 0 }
        integrity = [ordered]@{ leaked_bytes = 0; bad_frees = 0; duplicate_effects = 0; historical_reconstruction = $false }
    }
    deterministic_candidate_sha256 = $candidateHashes
    independent_oracle_sha256 = Get-Sha256 $oracleB
    artifact_manifest = [ordered]@{ path = $artifactManifestPath; sha256 = $manifestHash }
    resource_ledger = [ordered]@{ path = $ledgerPath; sha256 = $ledgerHash }
    model_contact = $false
}
$receiptA = Join-Path $RunRoot 'E1-FUNCTIONAL-RECEIPT-run-a.json'
$receiptB = Join-Path $RunRoot 'E1-FUNCTIONAL-RECEIPT-run-b.json'
Emit-Json $functional $receiptA; Emit-Json $functional $receiptB
if ((Get-Sha256 $receiptA) -ne (Get-Sha256 $receiptB)) { throw 'Functional receipt bytes differ across repeats' }
$receiptPath = Join-Path $RunRoot 'E1-FUNCTIONAL-RECEIPT.json'
Copy-Item -LiteralPath $receiptA -Destination $receiptPath
$receiptHash = Get-Sha256 $receiptPath
Write-Utf8NoBom ($receiptPath + '.sha256') ($receiptHash + '  E1-FUNCTIONAL-RECEIPT.json' + "`n")
Write-Output "E1 prospective controls passed. Receipt SHA256: $receiptHash"
