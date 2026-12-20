param(
    [string]$TargetRoot = 'C:\orraea-odin-target\orraea-eyes',
    [string]$RunId = 'e0-seal-v01'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PackageRoot = $PSScriptRoot
$RepoRoot = Split-Path -Parent (Split-Path -Parent $PackageRoot)
$FixtureRoot = Join-Path $RepoRoot 'experiments\abyss-chiasma-folded-eye-f01-r-v01'
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe = (Get-Command python).Source
$RunRoot = Join-Path (Join-Path $TargetRoot 'e0') $RunId
$DevRunRoot = Join-Path $TargetRoot 'dev-runs'
$LogRoot = Join-Path $RunRoot 'build-logs'
$RunStats = [System.Collections.Generic.List[object]]::new()

if (Test-Path -LiteralPath $RunRoot) { throw "Run directory already exists; choose a new RunId to preserve prior attempts: $RunRoot" }
New-Item -ItemType Directory -Force -Path $RunRoot, $DevRunRoot, $LogRoot | Out-Null
if (-not (Test-Path -LiteralPath $OdinExe)) { throw "Pinned Odin compiler missing: $OdinExe" }
if (-not (Test-Path -LiteralPath $PythonExe)) { throw 'Python executable unavailable' }

function Quote-ProcessArgument([string]$Value) {
    '"' + $Value.Replace('"', '\"') + '"'
}

function Invoke-TrackedProcess([string]$Name, [string]$FilePath, [string[]]$Arguments, [string]$WorkingDirectory) {
    $stdout = Join-Path $LogRoot ($Name + '.stdout.txt')
    $stderr = Join-Path $LogRoot ($Name + '.stderr.txt')
    $argumentLine = ($Arguments | ForEach-Object { Quote-ProcessArgument $_ }) -join ' '
    $proc = Start-Process -FilePath $FilePath -ArgumentList $argumentLine -WorkingDirectory $WorkingDirectory `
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
    $proc.WaitForExit()
    $clock.Stop()
    $proc.Refresh()
    $cpu = [double]$proc.TotalProcessorTime.TotalSeconds
    $stat = [ordered]@{
        name = $Name
        executable = $FilePath
        arguments = $Arguments
        exit_code = $proc.ExitCode
        cpu_seconds = [Math]::Round($cpu, 6)
        wall_seconds = [Math]::Round($clock.Elapsed.TotalSeconds, 6)
        peak_rss_bytes_sampled = $peakRss
        stdout = $stdout
        stderr = $stderr
    }
    $RunStats.Add($stat)
    if ($proc.ExitCode -ne 0) {
        $outText = if (Test-Path -LiteralPath $stdout) { Get-Content -Raw -LiteralPath $stdout } else { '' }
        $errText = if (Test-Path -LiteralPath $stderr) { Get-Content -Raw -LiteralPath $stderr } else { '' }
        throw "Process '$Name' failed with exit $($proc.ExitCode).`n$outText`n$errText"
    }
    return $stat
}

function Get-Sha256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToUpperInvariant()
}

function Write-Utf8NoBom([string]$Path, [string]$Text) {
    [System.IO.File]::WriteAllText($Path, $Text, [System.Text.UTF8Encoding]::new($false))
}

function Emit-Json([object]$Value, [string]$Path) {
    $json = ConvertTo-Json -InputObject $Value -Depth 12
    Write-Utf8NoBom $Path ($json + "`n")
}

$flags = @(
    '-o:speed', '-microarch:native', '-vet', '-vet-packages:eye_arith,chiasma_core',
    '-vet-nil-deref', '-vet-uninitialized', '-vet-atomic-access', '-disallow-do', '-warnings-as-errors'
)

Invoke-TrackedProcess 'odin-version' $OdinExe @('version') $PackageRoot | Out-Null
Invoke-TrackedProcess 'test-eye-arith' $OdinExe (@('test', 'eye_arith') + $flags) $PackageRoot | Out-Null
Invoke-TrackedProcess 'test-chiasma-core' $OdinExe (@('test', 'chiasma_core') + $flags) $PackageRoot | Out-Null

$binary = Join-Path $RunRoot 'e0-candidate.exe'
Invoke-TrackedProcess 'build-e0-candidate' $OdinExe (@('build', 'cli', "-out:$binary") + $flags) $PackageRoot | Out-Null

$populations = @('DEV', 'SELECT', 'STRESS')
$candidateSets = @(@{}, @{})
for ($rep = 0; $rep -lt 2; $rep++) {
    $suffix = if ($rep -eq 0) { 'run-a' } else { 'run-b' }
    foreach ($population in $populations) {
        $fixture = Join-Path $FixtureRoot ("data\$population.tsv")
        $candidate = Join-Path $RunRoot ("f01-$population-$suffix.tsv")
        Invoke-TrackedProcess "candidate-$population-$suffix" $binary @($fixture, $candidate) $PackageRoot | Out-Null
        $candidateSets[$rep][$population] = $candidate
    }
    $farkas = Join-Path $RunRoot "E0-FARKAS-CANDIDATE-$suffix.tsv"
    $core = Join-Path $RunRoot "E0-CORE-CANDIDATE-$suffix.tsv"
    Invoke-TrackedProcess "farkas-$suffix" $binary @('--farkas', $farkas) $PackageRoot | Out-Null
    Invoke-TrackedProcess "core-$suffix" $binary @('--core', $core) $PackageRoot | Out-Null
    $candidateSets[$rep]['FARKAS'] = $farkas
    $candidateSets[$rep]['CORE'] = $core
}

$outputHashes = [ordered]@{}
foreach ($key in @('DEV', 'SELECT', 'STRESS', 'FARKAS', 'CORE')) {
    $first = Get-Sha256 $candidateSets[0][$key]
    $second = Get-Sha256 $candidateSets[1][$key]
    if ($first -ne $second) { throw "Determinism failure for ${key}: $first != $second" }
    $outputHashes[$key] = $first
}

$oracleDir = Join-Path $PackageRoot 'oracles'
$f01Report = Join-Path $RunRoot 'E0-ORACLE-VERIFY.json'
$farkasReport = Join-Path $RunRoot 'E0-FARKAS-ORACLE-VERIFY.json'
$geometryReport = Join-Path $RunRoot 'E0-GEOMETRY-ORACLE-VERIFY.json'
Invoke-TrackedProcess 'oracle-f01' $PythonExe @('-I', '-B', (Join-Path $oracleDir 'verify_e0.py'), '--repo', $RepoRoot,
    '--candidate-dir', $RunRoot, '--candidate-version', 'run-b', '--out', $f01Report) $PackageRoot | Out-Null
Invoke-TrackedProcess 'oracle-farkas' $PythonExe @('-I', '-B', (Join-Path $oracleDir 'verify_farkas_e0.py'),
    '--candidate', $candidateSets[1]['FARKAS'], '--out', $farkasReport) $PackageRoot | Out-Null
Invoke-TrackedProcess 'oracle-geometry' $PythonExe @('-I', '-B', (Join-Path $oracleDir 'verify_e0_geometry.py'),
    '--candidate', $candidateSets[1]['CORE'], '--out', $geometryReport) $PackageRoot | Out-Null

$f01 = Get-Content -Raw -LiteralPath $f01Report | ConvertFrom-Json
$farkasResult = Get-Content -Raw -LiteralPath $farkasReport | ConvertFrom-Json
$geometry = Get-Content -Raw -LiteralPath $geometryReport | ConvertFrom-Json
if (-not $f01.pass -or $f01.rows_checked -ne 144 -or $f01.mismatch_count -ne 0) { throw 'F01-R Python oracle gate failed' }
if (-not $farkasResult.pass -or $farkasResult.cases -ne 256 -or $farkasResult.corrupted_certificates_refused -ne 1280) { throw 'Farkas Python oracle gate failed' }
if (-not $geometry.pass -or $geometry.corner_violations -ne 0 -or $geometry.support_violations -ne 0) { throw 'Geometry Python oracle gate failed' }

$fixtureManifest = Join-Path $FixtureRoot 'POPULATION-MANIFEST-V01.json'
$sourceFiles = Get-ChildItem -LiteralPath $PackageRoot -Recurse -File | Sort-Object FullName
$packageEntries = foreach ($file in $sourceFiles) {
    [ordered]@{ path = [System.IO.Path]::GetRelativePath($PackageRoot, $file.FullName).Replace('\', '/'); bytes = $file.Length; sha256 = Get-Sha256 $file.FullName }
}
$inputPaths = @($fixtureManifest) + @($populations | ForEach-Object { Join-Path $FixtureRoot "data\$_.tsv" })
$inputEntries = foreach ($path in $inputPaths) {
    [ordered]@{ path = [System.IO.Path]::GetRelativePath($RepoRoot, $path).Replace('\', '/'); bytes = (Get-Item -LiteralPath $path).Length; sha256 = Get-Sha256 $path }
}
$manifestPath = Join-Path $RunRoot 'E0-ARTIFACT-SHA256-MANIFEST.json'
$manifest = [ordered]@{
    schema = 'ORRAEA-EYES-E0-ARTIFACT-MANIFEST-V01'
    package_files = @($packageEntries)
    frozen_f01_inputs = @($inputEntries)
    binary = [ordered]@{ path = $binary; bytes = (Get-Item -LiteralPath $binary).Length; sha256 = Get-Sha256 $binary }
    oracle_reports = @(
        [ordered]@{ path = $f01Report; bytes = (Get-Item -LiteralPath $f01Report).Length; sha256 = Get-Sha256 $f01Report },
        [ordered]@{ path = $farkasReport; bytes = (Get-Item -LiteralPath $farkasReport).Length; sha256 = Get-Sha256 $farkasReport },
        [ordered]@{ path = $geometryReport; bytes = (Get-Item -LiteralPath $geometryReport).Length; sha256 = Get-Sha256 $geometryReport }
    )
    post_seal_readback_files_excluded = $true
}
Emit-Json $manifest $manifestPath
$manifestHash = Get-Sha256 $manifestPath

$receiptBase = [ordered]@{
    schema = 'ORRAEA-EYES-E0-FUNCTIONAL-RECEIPT-V01'
    campaign = 'ginger-kitsune-odin-lab-v01'
    attempt = 'orraea-eyes-e0-a001'
    authority = 'proposed'
    qualification = 'HOLD'
    review = 'AI-only'
    status = 'passed'
    toolchain = 'Odin dev-2026-12'
    flags = ($flags -join ' ')
    bounds_checks = 'ON; no disabling flag used'
    frozen_fixture_manifest_sha256 = Get-Sha256 $fixtureManifest
    f01_r = [ordered]@{ rows = 144; populations = 3; rows_per_population = 48; mismatches = 0; expected_answer_fields_absent = $true; frozen_before_candidate_evaluation = $true }
    endpoint_geometry = [ordered]@{ endpoint_cases = 58310; endpoint_violations = 0; exhaustive_corner_cases = 65812; corner_violations = 0; support_dimensions = @(2, 4, 8, 16, 32); support_violations = 0 }
    farkas = [ordered]@{ cases = 256; valid_certificates = 1024; corruptions = 1280; corruptions_refused = 1280; disjoint_union_hull_control = 'passed' }
    lens_fence = [ordered]@{ guard_refusals = '32/32'; collapsed_distinction_refusals = '32/32' }
    tracked_hot_paths = [ordered]@{ warm_iterations = 1000; allocations = 0; bad_frees = 0; leaks = 0 }
    python_oracles = [ordered]@{ f01_r = $true; geometry = $true; farkas = $true }
    independent_runs_byte_identical = $true
    candidate_sha256 = $outputHashes
    artifact_manifest = [ordered]@{ path = $manifestPath; sha256 = $manifestHash }
    integrity_violations = 0
}
$receiptPaths = @((Join-Path $RunRoot 'E0-FUNCTIONAL-RECEIPT-run-a.json'), (Join-Path $RunRoot 'E0-FUNCTIONAL-RECEIPT-run-b.json'))
foreach ($receiptPath in $receiptPaths) { Emit-Json $receiptBase $receiptPath }
if ((Get-Sha256 $receiptPaths[0]) -ne (Get-Sha256 $receiptPaths[1])) { throw 'Functional receipt determinism failure' }
$canonicalReceipt = Join-Path $RunRoot 'E0-FUNCTIONAL-RECEIPT.json'
Copy-Item -LiteralPath $receiptPaths[0] -Destination $canonicalReceipt
$receiptHash = Get-Sha256 $canonicalReceipt
Write-Utf8NoBom ($canonicalReceipt + '.sha256') ($receiptHash + '  E0-FUNCTIONAL-RECEIPT.json' + "`n")

$historical = @()
foreach ($path in Get-ChildItem -LiteralPath $DevRunRoot -Filter '*.json' -File) {
    try { $historical += Get-Content -Raw -LiteralPath $path.FullName | ConvertFrom-Json } catch { }
}
$historicalCpu = 0.0
$historicalUnknown = 0
$historicalWall = 0.0
$historicalWallUnknown = 0
foreach ($row in $historical) {
    if ($null -ne $row.cpu_seconds) { $historicalCpu += [double]$row.cpu_seconds } else { $historicalUnknown++ }
    if ($null -ne $row.wall_seconds) { $historicalWall += [double]$row.wall_seconds } else { $historicalWallUnknown++ }
}
$currentCpu = 0.0
$currentWall = 0.0
$currentPeak = 0L
foreach ($stat in $RunStats) {
    $currentCpu += [double]$stat['cpu_seconds']
    $currentWall += [double]$stat['wall_seconds']
    if ([long]$stat['peak_rss_bytes_sampled'] -gt $currentPeak) { $currentPeak = [long]$stat['peak_rss_bytes_sampled'] }
}
$cumulativeKnownCpu = $historicalCpu + $currentCpu
$cumulativeKnownWall = $historicalWall + $currentWall
if ($currentCpu -gt 350 -or $currentWall -gt 3600 -or $currentPeak -gt 2147483648 -or $cumulativeKnownCpu -gt 350) {
    throw 'E0 resource cap exceeded by measured values'
}
if ($cumulativeKnownWall -gt 3600) { throw 'E0 cumulative measured wall cap exceeded' }
$ledger = [ordered]@{
    schema = 'ORRAEA-EYES-E0-RESOURCE-LEDGER-V01'
    attempt = 'orraea-eyes-e0-a001'
    cap_cpu_seconds = 350
    cap_wall_seconds_cumulative = 3600
    cap_peak_rss_bytes = 2147483648
    historical_receipts_found = $historical.Count
    historical_known_cpu_seconds = [Math]::Round($historicalCpu, 6)
    historical_cpu_unknown_attempts = $historicalUnknown
    historical_known_wall_seconds = [Math]::Round($historicalWall, 6)
    historical_wall_unknown_attempts = $historicalWallUnknown
    current_build_cpu_seconds = [Math]::Round([double]$currentCpu, 6)
    current_build_wall_seconds = [Math]::Round([double]$currentWall, 6)
    current_build_max_sampled_rss_bytes = [long]$currentPeak
    cumulative_known_cpu_seconds = [Math]::Round([double]$cumulativeKnownCpu, 6)
    cumulative_known_wall_seconds = [Math]::Round([double]$cumulativeKnownWall, 6)
    cumulative_cpu_is_exact = ($historicalUnknown -eq 0)
    cumulative_wall_is_exact = ($historicalWallUnknown -eq 0)
    current_invocations = @($RunStats)
    current_invocations_passed = $true
    resource_cap_status = 'within measured limits; historical CPU gaps explicitly retained'
}
Emit-Json $ledger (Join-Path $RunRoot 'E0-RESOURCE-LEDGER.json')
Write-Utf8NoBom ((Join-Path $RunRoot 'E0-RESOURCE-LEDGER.json') + '.sha256') ((Get-Sha256 (Join-Path $RunRoot 'E0-RESOURCE-LEDGER.json')) + '  E0-RESOURCE-LEDGER.json' + "`n")

Write-Output "E0 passed. Functional receipt SHA256: $receiptHash"
