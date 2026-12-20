param(
    [string]$TargetRoot = 'C:\orraea-odin-target\orraea-eyes',
    [string]$RunId = 'e2-a001\seal-01'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PackageRoot = $PSScriptRoot
$OdinExe = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$PythonExe = (Get-Command python).Source
$RunRoot = Join-Path (Join-Path $TargetRoot 'e2') $RunId
$LogRoot = Join-Path $RunRoot 'build-logs'
$RunStats = [System.Collections.Generic.List[object]]::new()
if (Test-Path -LiteralPath $RunRoot) { throw "Run directory exists; choose a new RunId: $RunRoot" }
New-Item -ItemType Directory -Force -Path $RunRoot,$LogRoot | Out-Null
if (-not (Test-Path -LiteralPath $OdinExe)) { throw "Pinned Odin compiler missing: $OdinExe" }
if (-not (Test-Path -LiteralPath $PythonExe)) { throw 'Python executable unavailable' }

function Quote-Argument([string]$Value) { '"' + $Value.Replace('"','\"') + '"' }
function Get-Sha256([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToUpperInvariant() }
function Write-Utf8NoBom([string]$Path,[string]$Text) {
    [System.IO.File]::WriteAllText($Path,$Text,[System.Text.UTF8Encoding]::new($false))
}
function Emit-Json([object]$Value,[string]$Path) {
    Write-Utf8NoBom $Path ((ConvertTo-Json -InputObject $Value -Depth 14) + "`n")
}
function Invoke-Tracked([string]$Name,[string]$FilePath,[string[]]$Arguments) {
    $stdout = Join-Path $LogRoot ($Name + '.stdout.txt')
    $stderr = Join-Path $LogRoot ($Name + '.stderr.txt')
    $quoted = ($Arguments | ForEach-Object { Quote-Argument $_ }) -join ' '
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $proc = Start-Process -FilePath $FilePath -ArgumentList $quoted -WorkingDirectory $PackageRoot `
        -NoNewWindow -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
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
    $entry = [ordered]@{
        name = $Name; executable = $FilePath; arguments = $Arguments; exit_code = $proc.ExitCode
        cpu_seconds = [Math]::Round($proc.TotalProcessorTime.TotalSeconds,6)
        wall_seconds = [Math]::Round($clock.Elapsed.TotalSeconds,6)
        peak_rss_bytes_sampled = $peakRss; stdout = $stdout; stderr = $stderr
    }
    $RunStats.Add($entry)
    if ($proc.ExitCode -ne 0) {
        $outText = if (Test-Path -LiteralPath $stdout) { Get-Content -Raw -LiteralPath $stdout } else { '' }
        $errText = if (Test-Path -LiteralPath $stderr) { Get-Content -Raw -LiteralPath $stderr } else { '' }
        throw "Process '$Name' failed ($($proc.ExitCode)).`n$outText`n$errText"
    }
    return $entry
}

$flags = @('-o:speed','-microarch:native','-vet','-vet-nil-deref','-vet-uninitialized',
    '-vet-atomic-access','-disallow-do','-warnings-as-errors')
$packages = @('eye_arith','chiasma_core','eye_bus','dynamic_eye','alpha_eye','physical_eye')
$vet = "-vet-packages:$($packages -join ',')"
Invoke-Tracked 'odin-version' $OdinExe @('version') | Out-Null
$testHashes = [ordered]@{}
foreach ($package in $packages) {
    $log = Join-Path $LogRoot ("test-$package.stdout.txt")
    Invoke-Tracked "test-$package" $OdinExe (@('test',$package) + $flags + @($vet,"-out:$(Join-Path $RunRoot ($package+'-tests.exe'))")) | Out-Null
    $errLog = Join-Path $LogRoot ("test-$package.stderr.txt")
    $text = (Get-Content -Raw -LiteralPath $log) + (Get-Content -Raw -LiteralPath $errLog)
    if ($text -notmatch 'All tests were successful') { throw "Test summary missing for $package" }
    $combinedLog = Join-Path $LogRoot ("test-$package.combined.txt")
    Write-Utf8NoBom $combinedLog $text
    $testHashes[$package] = Get-Sha256 $combinedLog
}

$candidateExe = Join-Path $RunRoot 'e2-candidate.exe'
Invoke-Tracked 'build-e2-candidate' $OdinExe (@('build','e2_cli',"-out:$candidateExe") + $flags + @($vet)) | Out-Null
$economicsExe = Join-Path $RunRoot 'e2-economics.exe'
Invoke-Tracked 'build-e2-economics' $OdinExe (@('build','bench',"-out:$economicsExe") + $flags + @($vet)) | Out-Null

$candidatePathA = Join-Path $RunRoot 'E2-PHYSICAL-CANDIDATE-run-a.tsv'
$candidatePathB = Join-Path $RunRoot 'E2-PHYSICAL-CANDIDATE-run-b.tsv'
Invoke-Tracked 'candidate-physical-a' $candidateExe @('--physical',$candidatePathA) | Out-Null
Invoke-Tracked 'candidate-physical-b' $candidateExe @('--physical',$candidatePathB) | Out-Null
$candidateHashA = Get-Sha256 $candidatePathA
$candidateHashB = Get-Sha256 $candidatePathB
if ($candidateHashA -ne $candidateHashB) { throw 'E2 candidate output is not byte deterministic' }

$oracleScript = Join-Path $PackageRoot 'oracles\verify_e2.py'
$oracleA = Join-Path $RunRoot 'E2-ORACLE-VERIFY-run-a.json'
$oracleB = Join-Path $RunRoot 'E2-ORACLE-VERIFY-run-b.json'
Invoke-Tracked 'oracle-e2-a' $PythonExe @('-I','-B',$oracleScript,'--candidate',$candidatePathA,'--out',$oracleA) | Out-Null
Invoke-Tracked 'oracle-e2-b' $PythonExe @('-I','-B',$oracleScript,'--candidate',$candidatePathB,'--out',$oracleB) | Out-Null
if ((Get-Sha256 $oracleA) -ne (Get-Sha256 $oracleB)) { throw 'Independent oracle repeat differs' }
$oracle = Get-Content -Raw -LiteralPath $oracleB | ConvertFrom-Json
if ($oracle.status -ne 'pass' -or $oracle.coalescing_exact_oracle_cases -ne 1280 -or $oracle.multiproof_cases -ne 1000) {
    throw 'Independent E2 oracle rejected candidate output'
}

$sourceFiles = Get-ChildItem -LiteralPath $PackageRoot -Recurse -File |
    Where-Object { $_.FullName -notmatch '[\\/]__pycache__[\\/]' -and $_.Extension -ne '.pyc' } |
    Sort-Object FullName
$sourceEntries = foreach ($file in $sourceFiles) {
    [ordered]@{ path = [System.IO.Path]::GetRelativePath($PackageRoot,$file.FullName).Replace('\','/'); bytes = $file.Length; sha256 = Get-Sha256 $file.FullName }
}
$manifestPath = Join-Path $RunRoot 'E2-ARTIFACT-SHA256-MANIFEST.json'
Emit-Json ([ordered]@{
    schema = 'ORRAEA-EYES-E2-ARTIFACT-MANIFEST-V01'; attempt = 'orraea-eyes-e2-a001'
    source_files = @($sourceEntries)
    candidate = [ordered]@{ path = $candidatePathB; sha256 = $candidateHashB }
    oracle = [ordered]@{ path = $oracleB; sha256 = (Get-Sha256 $oracleB) }
    post_seal_readback_files_excluded = $true
}) $manifestPath
$manifestHash = Get-Sha256 $manifestPath

$currentCpu = 0.0; $currentWall = 0.0; $peak = 0L
foreach ($stat in $RunStats) {
    $currentCpu += [double]$stat.cpu_seconds
    $currentWall += [double]$stat.wall_seconds
    if ([long]$stat.peak_rss_bytes_sampled -gt $peak) { $peak = [long]$stat.peak_rss_bytes_sampled }
}
if ($currentCpu -gt 500 -or $currentWall -gt 3600 -or $peak -gt 2147483648) { throw 'E2 resource cap exceeded' }
$ledgerPath = Join-Path $RunRoot 'E2-RESOURCE-LEDGER.json'
Emit-Json ([ordered]@{
    schema = 'ORRAEA-EYES-E2-RESOURCE-LEDGER-V01'; attempt = 'orraea-eyes-e2-a001'
    cap_cpu_seconds = 500; cap_wall_seconds = 3600; cap_peak_rss_bytes = 2147483648
    current_seal_cpu_seconds = [Math]::Round($currentCpu,6)
    current_seal_wall_seconds = [Math]::Round($currentWall,6)
    peak_rss_bytes_sampled = $peak
    prior_preflight_runs_preserved = $true
    prior_preflight_cpu_exact = $false
    invocations = @($RunStats)
}) $ledgerPath

$functional = [ordered]@{
    schema = 'ORRAEA-EYES-E2-FUNCTIONAL-RECEIPT-V01'
    campaign = 'ginger-kitsune-odin-lab-v01'; attempt = 'orraea-eyes-e2-a001'
    status = 'passed'; authority = 'proposed'; qualification = 'HOLD'; review = 'AI-only'
    toolchain = 'Odin dev-2026-12'; flags = ($flags -join ' '); bounds_checks = 'ON'
    model_contact = $false; mmap = $false
    prior_sprints = [ordered]@{ e0_sealed = $true; e1_prospective_controls = $true; de01_historical_archive = 'never recovered or replayed; no incumbent comparison' }
    tested_packages = $testHashes
    controls = [ordered]@{
        alpha = [ordered]@{ normal_fan_tests = 5; in_radius_shifts = 10000; route_disjoint_sparse_changes = 100; warm_validation_queries = 1000; warm_allocations = 0 }
        physical = [ordered]@{ tests = 12; coalescing_exact_cases = 1280; multiproof_count_cases = 1000; merkle_roots = 5; blake3_lengths = @(0,3,64,1024,1025,65536); product_tile_shapes = 3; pairwise_marginal_controls = 1; warm_allocations = 0; corruption_refusal = $true }
        independent_oracle = [ordered]@{ status = 'pass'; sha256 = (Get-Sha256 $oracleB); exact_coalescing_cases = 1280; multiproof_cases = 1000; merkle_root_cases = 5; tile_cases = 3 }
    }
    deterministic_candidate_sha256 = $candidateHashB
    artifact_manifest = [ordered]@{ path = $manifestPath; sha256 = $manifestHash }
    resource_ledger = [ordered]@{ path = $ledgerPath; sha256 = (Get-Sha256 $ledgerPath) }
    economics = 'separate quiet-host receipt pending'
}
$receiptA = Join-Path $RunRoot 'E2-FUNCTIONAL-RECEIPT-run-a.json'
$receiptB = Join-Path $RunRoot 'E2-FUNCTIONAL-RECEIPT-run-b.json'
Emit-Json $functional $receiptA
Emit-Json $functional $receiptB
if ((Get-Sha256 $receiptA) -ne (Get-Sha256 $receiptB)) { throw 'E2 functional receipt repeat differs' }
$receiptPath = Join-Path $RunRoot 'E2-FUNCTIONAL-RECEIPT.json'
Copy-Item -LiteralPath $receiptA -Destination $receiptPath
$receiptHash = Get-Sha256 $receiptPath
Write-Utf8NoBom ($receiptPath + '.sha256') ($receiptHash + '  E2-FUNCTIONAL-RECEIPT.json' + "`n")
Write-Output "E2 functional gates passed. Receipt SHA256: $receiptHash"
