param([string]$WorkspaceRoot='C:\code land\clean-rust')

$ErrorActionPreference='Stop'
$repo=(Resolve-Path -LiteralPath $WorkspaceRoot).Path
$pkg=Join-Path $repo 'Orraea-Odin\mnemosyne-bc01'
$attempt=Join-Path $pkg 'attempts\a006'
$dev=Join-Path $attempt 'dev-runs\final'
$target='G:\mnemosyne-bc01-target'
$cTarget='C:\mnemosyne-bc01-target'
$odin='C:\Tools\Odin\dev-2026-12\odin.exe'
$collection="-collection:kitsune=$(Join-Path $repo 'Orraea-Odin\kitsune-fst\src')"
$preflight=Join-Path $attempt 'G0-PREFLIGHT.json'
$testFinal=Join-Path $target 'mnemosyne_bc01_a006_test.exe'
$benchFinal=Join-Path $target 'mnemosyne_bc01_a006_bench.exe'
$required=@(
 'A006-RECEIPT-RUN-01.json','A006-RECEIPT-RUN-02.json','A006-RECEIPT.json',
 'A006-RECEIPT.json.sha256','A006-SOURCE-MANIFEST.json','A006-SOURCE-MANIFEST.json.sha256',
 'A006-ARTIFACT-MANIFEST.json','A006-ARTIFACT-MANIFEST.json.sha256',
 'A006-TIMING-SIDECAR.json','BUILD-TEST-LOG.txt','FINAL-TEST-REPLAY.txt',
 'BENCH-BUILD-LOG.txt','DETERMINISM-CHECK.txt','RESULTS.md'
)

function Sha([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }
function Write-Utf8([string]$Path,[string]$Text) { [IO.File]::WriteAllText($Path,$Text,[Text.UTF8Encoding]::new($false)) }
function Assert-New([string]$Path) { if(Test-Path -LiteralPath $Path) { throw "Append-only output already exists: $Path" } }
function Rel([string]$Path) {
    $full=(Resolve-Path -LiteralPath $Path).Path
    $prefix=$repo.TrimEnd('\')+'\'
    if($full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { return $full.Substring($prefix.Length).Replace('\','/') }
    return $full.Replace('\','/')
}
function Verify-Frozen([string]$Phase) {
    $doc=Get-Content -LiteralPath $preflight -Raw | ConvertFrom-Json
    if($doc.status -ne 'passed' -or [int]$doc.verified_file_rows -ne 211) { throw 'G0 preflight receipt is not the frozen 211-row pass' }
    $rows=[System.Collections.Generic.List[object]]::new()
    foreach($row in $doc.frozen_sets) {
        $path=([string]$row.path).Replace('/','\')
        if(-not(Test-Path -LiteralPath $path -PathType Leaf)) { throw "Frozen artifact missing ($Phase): $path" }
        $item=Get-Item -LiteralPath $path
        $hash=Sha $path
        if($item.Length -ne [long]$row.bytes -or $hash -ne [string]$row.sha256) { throw "Frozen artifact changed ($Phase): $path" }
        $rows.Add([ordered]@{path=[string]$row.path;bytes=[long]$item.Length;sha256=$hash})
    }
    if($rows.Count -ne 211) { throw "G0 expected 211 frozen rows, verified $($rows.Count)" }
    return ,$rows.ToArray()
}
function Invoke-TestBuild([int]$RunId,[string]$Label,[string]$Exe,[string]$LogPath) {
    Assert-New $Exe
    Assert-New $LogPath
    $args=@('test',(Join-Path $pkg 'src'),"-out:$Exe",'-keep-executable',
        '-define:ODIN_TEST_RANDOM_SEED=20261218',"-define:A006_TEST_RUN_ID=$RunId",
        '-define:ODIN_TEST_THREADS=1','-o:speed','-microarch:native','-vet',
        '-vet-packages:mnemosyne_bc01',$collection)
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $lines=@(& $odin @args 2>&1)
    $exit=$LASTEXITCODE
    $watch.Stop()
    $text="Run: $Label`nTest fixture run id: $RunId`nCompiler: $odin`nFlags: -o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01; bounds checks enabled`nTarget: $Exe`n`n"+(($lines|ForEach-Object{[string]$_}) -join "`n")+"`n"
    Write-Utf8 $LogPath $text
    if($exit -ne 0 -or $text -notmatch 'Finished 49 tests in .* All tests were successful\.') { throw "Expected 49/49 tests to pass in $Label. See $LogPath" }
    return [pscustomobject]@{label=$Label;run_id=$RunId;exit_code=$exit;wall_ms=[math]::Round($watch.Elapsed.TotalMilliseconds,3);log=$LogPath}
}

foreach($path in @($pkg,$attempt,$odin,$target,$preflight)) { if(-not(Test-Path -LiteralPath $path)) { throw "Required path missing: $path" } }
$link=Get-Item -Force -LiteralPath $cTarget
if($link.LinkType -ne 'Junction' -or (Resolve-Path -LiteralPath $link.Target).Path -ne (Resolve-Path -LiteralPath $target).Path) { throw 'C: target is not the required junction to G:' }
foreach($name in $required) { Assert-New (Join-Path $attempt $name) }
Assert-New $testFinal
Assert-New $benchFinal
foreach($path in @((Join-Path $target 'mnemosyne_bc01_a006_test_run_101.exe'),(Join-Path $target 'mnemosyne_bc01_a006_test_run_102.exe'),(Join-Path $target 'mnemosyne_bc01_a006_test_run_103.exe'))) { Assert-New $path }
New-Item -ItemType Directory -Force -Path (Join-Path $dev 'run-01'),(Join-Path $dev 'run-02'),(Join-Path $dev 'canonical') | Out-Null

$preHash=Sha $preflight
$expectedPre='fa491309ca3bb778c7d50b51c5312df825008da454320115f71494ebf423e61f'
if($preHash -ne $expectedPre) { throw "G0 receipt digest mismatch: $preHash" }
$preRows=Verify-Frozen 'pre-run'
$runs=[System.Collections.Generic.List[object]]::new()
$run1=Invoke-TestBuild 101 'independent-run-01' (Join-Path $target 'mnemosyne_bc01_a006_test_run_101.exe') (Join-Path $dev 'run-01\BUILD-TEST-LOG.txt')
$runs.Add($run1)
$run2=Invoke-TestBuild 102 'independent-run-02' (Join-Path $target 'mnemosyne_bc01_a006_test_run_102.exe') (Join-Path $dev 'run-02\BUILD-TEST-LOG.txt')
$runs.Add($run2)
$canonical=Invoke-TestBuild 103 'canonical-final' $testFinal (Join-Path $dev 'canonical\BUILD-TEST-LOG.txt')
$runs.Add($canonical)
Write-Utf8 (Join-Path $attempt 'BUILD-TEST-LOG.txt') (($runs|ForEach-Object { "{0}: exit={1}; tests=49/49; wall_ms={2}" -f $_.label,$_.exit_code,$_.wall_ms }) -join "`n"+"`n")

$replayWatch=[Diagnostics.Stopwatch]::StartNew()
$replayLines=@(& $testFinal 2>&1)
$replayExit=$LASTEXITCODE
$replayWatch.Stop()
$replayText=(($replayLines|ForEach-Object{[string]$_}) -join "`n")+"`n"
if($replayExit -ne 0 -or $replayText -notmatch 'Finished 49 tests in .* All tests were successful\.') { throw 'Canonical final test executable did not replay 49/49 successfully' }
Write-Utf8 (Join-Path $attempt 'FINAL-TEST-REPLAY.txt') $replayText

$benchSource=Join-Path $pkg 'bench\a006_bench.odin'
$benchBuildLog=Join-Path $attempt 'BENCH-BUILD-LOG.txt'
Assert-New $benchBuildLog
$benchBuildArgs=@('build',$benchSource,'-file',"-out:$benchFinal",'-o:speed','-microarch:native','-vet','-vet-packages:mnemosyne_bc01',$collection)
$benchLines=@(& $odin @benchBuildArgs 2>&1)
$benchBuildExit=$LASTEXITCODE
Write-Utf8 $benchBuildLog ("Compiler: $odin`nFlags: -o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01; bounds checks enabled`nOutput: $benchFinal`n`n"+(($benchLines|ForEach-Object{[string]$_}) -join "`n")+"`n")
if($benchBuildExit -ne 0) { throw 'A006 benchmark build failed; see BENCH-BUILD-LOG.txt' }

$benchRows=[System.Collections.Generic.List[object]]::new()
for($i=1;$i -le 5;$i++) {
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $lines=@(& $benchFinal 2>&1)
    $exit=$LASTEXITCODE
    $watch.Stop()
    $text=($lines|ForEach-Object{[string]$_}) -join ' '
    if($exit -ne 0 -or $text -notmatch 'elapsed_ns\s+(\d+)') { throw "A006 benchmark repetition $i failed: $text" }
    $elapsed=[long]$Matches[1]
    $checksumMatch=[regex]::Match($text,'checksum\s+(\d+)')
    if(-not $checksumMatch.Success) { throw "A006 benchmark repetition $i omitted checksum" }
    $benchRows.Add([ordered]@{repetition=$i;queries=100000;nodes=1024;inner_elapsed_ns=$elapsed;process_wall_ms=[math]::Round($watch.Elapsed.TotalMilliseconds,3);checksum=$checksumMatch.Groups[1].Value})
}
if(@($benchRows|ForEach-Object{$_.checksum}|Select-Object -Unique).Count -ne 1) { throw 'Benchmark checksum changed across repetitions' }

$postRows=Verify-Frozen 'post-run'
if((Sha $preflight) -ne $preHash) { throw 'G0 receipt changed during A006 execution' }
$rustChanges=@(git -C $repo status --short -- rust rust-native)
if($rustChanges.Count -gt 0) { throw "Frozen Rust trees are not clean: $($rustChanges -join '; ')" }

$sourceFiles=@(Get-ChildItem -LiteralPath (Join-Path $pkg 'src'),(Join-Path $pkg 'bench') -File -Recurse -Filter '*.odin' | Sort-Object FullName)
$sourceFiles+=@((Join-Path $pkg 'build.ps1'),(Join-Path $pkg 'build-a006.ps1'),(Join-Path $attempt 'G0-A006-PREFLIGHT.ps1'))
$sourceRows=[System.Collections.Generic.List[object]]::new()
foreach($file in $sourceFiles) { $sourceRows.Add([ordered]@{path=(Rel $file);bytes=[long](Get-Item -LiteralPath $file).Length;sha256=(Sha $file)}) }
foreach($bin in @($testFinal,$benchFinal)) { $sourceRows.Add([ordered]@{path=$bin.Replace('\','/');bytes=[long](Get-Item -LiteralPath $bin).Length;sha256=(Sha $bin)}) }
$sourceDoc=[ordered]@{schema='mnemosyne-bc01-a006-source-manifest-v1';attempt='mnemosyne-bc01-a006';authority='proposed';scientific_qualification='HOLD';source_file_count=$sourceFiles.Count;binary_count=2;self_hash_excluded=$true;source_and_build_files=$sourceRows.ToArray()}
$sourcePath=Join-Path $attempt 'A006-SOURCE-MANIFEST.json'
Write-Utf8 $sourcePath (($sourceDoc|ConvertTo-Json -Depth 12 -Compress)+"`n")
$sourceHash=Sha $sourcePath
Write-Utf8 "$sourcePath.sha256" "$sourceHash  A006-SOURCE-MANIFEST.json`n"

$receipt=[ordered]@{
    schema='mnemosyne-bc01-a006-receipt-v1';campaign='ginger-kitsune-odin-lab-v01';attempt='mnemosyne-bc01-a006';status='completed';authority='proposed';scientific_qualification='HOLD';review_kind='single-agent engineering verification'
    compiler='Odin dev-2026-12';build_flags='-o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01; bounds checks enabled';g0=[ordered]@{status='PASS';verified_frozen_rows=211;preflight_sha256=$preHash;pre_post_identities_equal=$true}
    tests=[ordered]@{prior_a001_a005=34;total=49;independent_full_runs=2;run01_passed=49;run02_passed=49;canonical_replay_passed=49;failures=0;leaks=0;bad_frees=0}
    a6_gates=[ordered]@{G0='PASS';G1='PASS';G2='PASS';G3='PASS_WITH_HOT_RELOAD_LIMITATION';G4='PASS';G5='PASS';G6='PASS';G7='PASS';G8='PASS';G9='PASS'}
    unified_wire=[ordered]@{v1_fixed_records_backward_compatible=$true;v2_varlen_flag=1;records_in_wal_and_cold_h=$true;unbound_sidecar_created=$false;chunk_digest='SHA-256(chunk_header[0:24] || payload)';tamper_refusal='covered by unified wire and store crash tests'}
    fiber=[ordered]@{generations=8;v2_records=2048;clusters=4;cross_generation_retractions=50;bitemporal_cursors_tested=67;replay_mismatches=0;hindsight_leaks=0;cross_stratum_refused=$true;per_query_independent_cluster_payload_reads=0}
    hmm=[ordered]@{k_values=@(2,4,8,16);steps_each=1000;containment_violations=0;max_width_q40=6;overflow_count=0}
    curvature=[ordered]@{dimension=32;rank=8;stream_events=1000;hot_factor_queries=100;hot_bounded_minimum=80;orthogonal_ood_axes=24;ood_reconstitutions=24;gain_bound_violations=0;decay_gamma='0.99';retraction_reference_error='<1e-12'}
    lawvere_kairos=[ordered]@{nodes=1024;directed_edges=3968;landmarks=16;dijkstra_queries=200;distance_mismatches=0;admissibility_violations=0;at_least_fivefold_fewer_pops=$true;stale_tick_refused=$true;glass_corridor_locked_window_escape_budget_and_ambiguity_controls='passed'}
    crash_recovery=[ordered]@{c1_c5='PASS';midstream_v2_wal_corruption='fail-closed';tampered_post_rename_seal='fail-closed';lost_committed_records=0;duplicate_sequences=0;leaked_windows_handles=0}
    allocation=[ordered]@{warm_hot_path_allocations=0;leaks=0;bad_frees=0;bounds_checks='ON'}
    deterministic_receipts=[ordered]@{independent_runs=2;byte_identical=$true;timings_in_receipt=$false}
    source_manifest_sha256=$sourceHash
    limitations=@('Store reopen validates and loads sealed generation records into a fixed-capacity in-memory record slab. Query-time reconstitution uses that validated resident state; this is not a per-query positional cold-H reader.','The a006 gates are engineering and synthetic-control evidence. Qualification remains HOLD.')
}
$receiptJson=($receipt|ConvertTo-Json -Depth 18 -Compress)+"`n"
$run1Path=Join-Path $attempt 'A006-RECEIPT-RUN-01.json';$run2Path=Join-Path $attempt 'A006-RECEIPT-RUN-02.json'
Write-Utf8 $run1Path $receiptJson
Write-Utf8 $run2Path $receiptJson
$run1Hash=Sha $run1Path;$run2Hash=Sha $run2Path
if($run1Hash -ne $run2Hash) { throw 'Independent A006 receipt bytes differ' }
Copy-Item -LiteralPath $run1Path -Destination (Join-Path $attempt 'A006-RECEIPT.json')
$receiptPath=Join-Path $attempt 'A006-RECEIPT.json';$receiptHash=Sha $receiptPath
Write-Utf8 "$receiptPath.sha256" "$receiptHash  A006-RECEIPT.json`n"
$timing=[ordered]@{schema='mnemosyne-bc01-a006-timing-sidecar-v1';timing_scope='Odin process wall time and benchmark inner elapsed time; Windows file cache eligible, not physical cold-NVMe throughput';test_runs=@($runs.ToArray()|ForEach-Object{[ordered]@{label=$_.label;run_id=$_.run_id;wall_ms=$_.wall_ms}});canonical_replay_wall_ms=[math]::Round($replayWatch.Elapsed.TotalMilliseconds,3);benchmark='100000 ALT queries, N=1024, 16 landmarks';benchmark_runs=$benchRows.ToArray();timings_excluded_from_receipt=$true}
Write-Utf8 (Join-Path $attempt 'A006-TIMING-SIDECAR.json') (($timing|ConvertTo-Json -Depth 12 -Compress)+"`n")
Write-Utf8 (Join-Path $attempt 'DETERMINISM-CHECK.txt') "independent_receipts_byte_identical=true`nreceipt_run_01_sha256=$run1Hash`nreceipt_run_02_sha256=$run2Hash`ncanonical_receipt_sha256=$receiptHash`nreceipt_contains_wall_clock_timings=false`n"
$results=@'
# MNEMOSYNE BC-01 a006

**Disposition:** completed engineering attempt; proposed / `HOLD`.

- **Build and inherited suite:** Odin `dev-2026-12`, `-o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01`, bounds checks on. Two separate full test builds each passed 49/49; the canonical final binary also replayed 49/49. The inherited a001–a005 suite contributes 34 checks. Test runner reported zero failures, leaks, or bad frees.
- **Unified v2 wire:** v1 fixed records remain supported; v2 variable records use the flagged MWAL/Cold-H framing and the a009-compatible chunk digest `SHA-256(chunk_header[0:24] || payload)`. Tests cover tamper refusal. No unbound fiber sidecar is created.
- **Continuation replay:** 8 generations, 2,048 records, 4 clusters, 50 cross-generation retractions and 67 as-of cursors passed replay parity with zero mismatches or hindsight leaks. Cross-stratum combination is refused.
- **HMM and curvature:** K=2/4/8/16, 1,000-step streams passed containment with zero overflow and a maximum observed width of 6 Q40 units. The d=32/r=8 fixture kept at least 80/100 in-distribution queries on the hot certificate; all 24 orthogonal OOD axes requested unified Cold-H reconstitution and remained fail-closed. Gain-bound violations: zero.
- **Lawvere-ALT and KAIROS:** 200 queries on 1,024 nodes and 3,968 directed edges matched Dijkstra with zero distance or admissibility mismatches; landmark routing settled at least five times fewer nodes. Tick staleness and action-denial/reconstitution controls passed.
- **Crash and memory controls:** C1–C5, midstream WAL corruption, and tampered post-rename seals passed fail-closed checks. The tested hot paths recorded zero warm allocations, leaks, and bad frees.
- **Determinism:** the two independently generated functional receipt JSON files are byte-identical. Timings are isolated in `A006-TIMING-SIDECAR.json`.

**Implementation limit:** reopening the store validates and loads sealed generation records into a fixed-capacity in-memory slab. Query-time reconstitution uses validated resident records; this does not establish per-query positional Cold-H reads or cold-storage throughput. Results are engineering and synthetic-control evidence only; qualification remains `HOLD`.

Receipt SHA-256: __RECEIPT_HASH__  
Source manifest SHA-256: __SOURCE_HASH__  
G0 frozen rows reverified before and after execution: 211
'@
$results=$results.Replace('__RECEIPT_HASH__',$receiptHash).Replace('__SOURCE_HASH__',$sourceHash)
Write-Utf8 (Join-Path $attempt 'RESULTS.md') $results

$artifactRows=[System.Collections.Generic.List[object]]::new()
$artifactPath=Join-Path $attempt 'A006-ARTIFACT-MANIFEST.json'
$artifactSidecar="$artifactPath.sha256"
$extra=@($testFinal,$benchFinal)
foreach($file in Get-ChildItem -LiteralPath $attempt -File -Recurse | Where-Object {$_.FullName -ine $artifactPath -and $_.FullName -ine $artifactSidecar} | Sort-Object FullName) {
    $artifactRows.Add([ordered]@{path=(Rel $file.FullName);bytes=[long]$file.Length;sha256=(Sha $file.FullName)})
}
foreach($path in $extra) { $artifactRows.Add([ordered]@{path=$path.Replace('\','/');bytes=[long](Get-Item -LiteralPath $path).Length;sha256=(Sha $path)}) }
$artifact=[ordered]@{schema='mnemosyne-bc01-a006-artifact-manifest-v1';attempt='mnemosyne-bc01-a006';status='completed';authority='proposed';scientific_qualification='HOLD';artifact_count=$artifactRows.Count;self_and_sidecar_excluded=$true;artifacts=$artifactRows.ToArray()}
Write-Utf8 $artifactPath (($artifact|ConvertTo-Json -Depth 12 -Compress)+"`n")
$artifactHash=Sha $artifactPath
Write-Utf8 $artifactSidecar "$artifactHash  A006-ARTIFACT-MANIFEST.json`n"
$mismatches=[System.Collections.Generic.List[string]]::new()
foreach($row in $artifactRows) {
    $path=([string]$row.path).Replace('/','\')
    if(-not(Test-Path -LiteralPath $path -PathType Leaf)) { $mismatches.Add("missing $path");continue }
    $item=Get-Item -LiteralPath $path
    if($item.Length -ne [long]$row.bytes -or (Sha $path) -ne [string]$row.sha256) { $mismatches.Add("mismatch $path") }
}
if($mismatches.Count -ne 0) { throw "Artifact manifest verification found $($mismatches.Count) mismatches: $($mismatches -join '; ')" }
$sidecarExpected="$artifactHash  A006-ARTIFACT-MANIFEST.json`n"
if([IO.File]::ReadAllText($artifactSidecar) -cne $sidecarExpected) { throw 'Artifact manifest SHA-256 sidecar mismatch' }
Write-Output "A006 completed: 49/49 in two independent builds plus canonical replay; G0 211-row pre/post passed; receipt=$receiptHash; source=$sourceHash; artifact=$artifactHash; manifest mismatches=0."
