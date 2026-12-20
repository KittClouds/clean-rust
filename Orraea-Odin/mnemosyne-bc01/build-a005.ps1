param([string]$WorkspaceRoot='C:\code land\clean-rust')

$ErrorActionPreference='Stop'
$repo=(Resolve-Path -LiteralPath $WorkspaceRoot).Path
$pkg=Join-Path $repo 'Orraea-Odin\mnemosyne-bc01'
$out=Join-Path $pkg 'attempts\a005'
$dev=Join-Path $out 'dev-runs'
$gTarget='G:\mnemosyne-bc01-target'
$cTarget='C:\mnemosyne-bc01-target'
$odin='C:\Tools\Odin\dev-2026-12\odin.exe'
$g0=Join-Path $out 'G0-PREFLIGHT.json'
$g0Sha='2417d7af78bbef38e3cfe9c87253606e4ee78e021fcce439f2724e88143f27d5'
$recon=Join-Path $out 'G0-EXECUTABLE-RECONCILIATION.json'
$reconSha='53de612e402a270074a20d9ba5f2aaf21609eeceb3a4318d5abd8572b0498a35'
$testFinal=Join-Path $gTarget 'mnemosyne_bc01_a005_test.exe'
$benchFinal=Join-Path $gTarget 'mnemosyne_bc01_a005_bench.exe'
$attemptArtifacts=@(
 'BUILD-TEST-LOG.txt','BENCH-BUILD-LOG.txt','FINAL-TEST-REPLAY.txt',
 'FUNCTIONAL-RUN-001.txt','FUNCTIONAL-RUN-002.txt','DETERMINISM-CHECK.txt',
 'A005-TIMING-SIDECAR.json','A005-RECEIPT.json','A005-RECEIPT.json.sha256',
 'A005-SOURCE-MANIFEST.json','A005-SOURCE-MANIFEST.json.sha256',
 'A005-ARTIFACT-MANIFEST.json','A005-ARTIFACT-MANIFEST.json.sha256','RESULTS.md'
)

function Sha([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
function WriteUtf8([string]$Path,[string]$Text){[IO.File]::WriteAllText($Path,$Text,[Text.UTF8Encoding]::new($false))}
function AssertNew([string]$Path){if(Test-Path -LiteralPath $Path){throw "Append-only output already exists: $Path"}}
function RepoRelative([string]$Path){
 $full=(Resolve-Path -LiteralPath $Path).Path
 $prefix=$repo.TrimEnd('\')+'\'
 if($full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){return $full.Substring($prefix.Length).Replace('\','/')}
 return $full.Replace('\','/')
}
function VerifyG0Node($Node,[System.Collections.Generic.List[object]]$Verified){
 if($null -eq $Node){return}
 $props=@($Node.PSObject.Properties.Name)
 if($props -contains 'path'){
  $path=([string]$Node.path).Replace('/','\')
  if(-not(Test-Path -LiteralPath $path -PathType Leaf)){throw "Frozen G0 file missing: $($Node.path)"}
  $item=Get-Item -LiteralPath $path
  $hash=Sha $path
  if($item.Length -ne [long]$Node.bytes -or $hash -ne [string]$Node.sha256){throw "Frozen G0 file changed: $($Node.path)"}
  $Verified.Add([ordered]@{path=[string]$Node.path;bytes=[long]$item.Length;sha256=$hash})
  return
 }
 if($Node -is [System.Collections.IEnumerable] -and $Node -isnot [string]){
  foreach($child in $Node){VerifyG0Node $child $Verified}
  return
 }
 foreach($property in $Node.PSObject.Properties){VerifyG0Node $property.Value $Verified}
}
function InstallCanonical([string]$Candidate,[string]$Final,[string]$Label){
 $candidateHash=Sha $Candidate
 if(Test-Path -LiteralPath $Final){
  if((Sha $Final) -ne $candidateHash){
   $n=1
   do{$backup=Join-Path $gTarget ("mnemosyne_bc01_a005_{0}_superseded_{1:D3}.exe" -f $Label,$n);$n++}while(Test-Path -LiteralPath $backup)
   Move-Item -LiteralPath $Final -Destination $backup
  }else{return $candidateHash}
 }
 Copy-Item -LiteralPath $Candidate -Destination $Final
 if((Sha $Final)-ne $candidateHash){throw "Canonical $Label binary differs from verified candidate"}
 return $candidateHash
}
function InvokeCaptured([string]$Path){
 $watch=[Diagnostics.Stopwatch]::StartNew()
 $lines=@(& $Path 2>&1)
 $exit=$LASTEXITCODE
 $watch.Stop()
 if($exit -ne 0){throw "Executable failed ($exit): $Path`n$($lines -join "`n")"}
 $text=(($lines|ForEach-Object{[string]$_}) -join "`n")+"`n"
 return [pscustomobject]@{text=$text;elapsed_ms=[math]::Round($watch.Elapsed.TotalMilliseconds,3)}
}

if(-not(Test-Path -LiteralPath $odin -PathType Leaf)){throw 'Pinned Odin dev-2026-12 compiler is missing'}
if(-not(Test-Path -LiteralPath $gTarget -PathType Container)){throw 'G: target directory is missing'}
$junction=Get-Item -Force -LiteralPath $cTarget
if($junction.LinkType -ne 'Junction' -or (Resolve-Path -LiteralPath $junction.Target).Path -ne (Resolve-Path -LiteralPath $gTarget).Path){throw 'C: test path is not the expected junction to G:'}
if((Sha $g0)-ne $g0Sha){throw 'Frozen a005 G0 preflight receipt changed'}
if((Sha $recon)-ne $reconSha){throw 'G0 executable reconciliation changed'}
$reconDoc=Get-Content -LiteralPath $recon -Raw | ConvertFrom-Json
if($reconDoc.independently_verified_executable_count -ne 7){throw 'Seven prior binaries are not independently verified'}
foreach($path in $attemptArtifacts){AssertNew (Join-Path $out $path)}
New-Item -ItemType Directory -Force -Path $dev | Out-Null

$run=1
do{
 $tag='{0:D3}' -f $run
 $testCandidate=Join-Path $cTarget "mnemosyne_bc01_a005_test_candidate_$tag.exe"
 $benchCandidate=Join-Path $cTarget "mnemosyne_bc01_a005_bench_candidate_$tag.exe"
 $testDevLog=Join-Path $dev "TEST-BUILD-RUN-$tag.txt"
 $benchDevLog=Join-Path $dev "BENCH-BUILD-RUN-$tag.txt"
 $run++
}while((Test-Path -LiteralPath $testCandidate) -or (Test-Path -LiteralPath $benchCandidate) -or (Test-Path -LiteralPath $testDevLog) -or (Test-Path -LiteralPath $benchDevLog))

$collection="-collection:kitsune=$(Join-Path $repo 'Orraea-Odin\kitsune-fst\src')"
$testArgs=@('test',(Join-Path $pkg 'src'),"-out:$testCandidate",'-keep-executable','-define:ODIN_TEST_RANDOM_SEED=20261218','-define:ODIN_TEST_THREADS=1','-o:speed','-microarch:native','-vet','-vet-packages:mnemosyne_bc01',$collection)
$testLines=@(& $odin @testArgs 2>&1)
$testExit=$LASTEXITCODE
$testText="Compiler: $odin`nFlags: -o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01; bounds checks enabled`nTarget: G: through C: junction`n`n"+(($testLines|ForEach-Object{[string]$_}) -join "`n")+"`n"
WriteUtf8 $testDevLog $testText
if($testExit -ne 0 -or $testText -notmatch 'Finished 34 tests in .* All tests were successful\.') {throw "Odin suite did not report all 34 tests passing; see $testDevLog"}
$testHash=InstallCanonical $testCandidate $testFinal 'test'
$canonicalTestPath=Join-Path $cTarget 'mnemosyne_bc01_a005_test.exe'
$finalTestLines=@(& $canonicalTestPath 2>&1)
$finalTestExit=$LASTEXITCODE
$finalTestText="Executable: C:\mnemosyne-bc01-target\mnemosyne_bc01_a005_test.exe`n"+(($finalTestLines|ForEach-Object{[string]$_}) -join "`n")+"`n"
if($finalTestExit -ne 0 -or $finalTestText -notmatch 'Finished 34 tests in .* All tests were successful\.') {throw 'Canonical C:-junction test binary failed the 34-test suite'}
WriteUtf8 (Join-Path $out 'BUILD-TEST-LOG.txt') $testText
WriteUtf8 (Join-Path $out 'FINAL-TEST-REPLAY.txt') $finalTestText

$benchSource=Join-Path $pkg 'bench\fiber_space_a005_bench.odin'
$benchArgs=@('build',$benchSource,'-file',"-out:$benchCandidate",'-o:speed','-microarch:native','-vet','-vet-packages:mnemosyne_bc01',$collection)
$benchBuildLines=@(& $odin @benchArgs 2>&1)
$benchBuildExit=$LASTEXITCODE
WriteUtf8 $benchDevLog ((($benchBuildLines|ForEach-Object{[string]$_}) -join "`n")+"`n")
if($benchBuildExit -ne 0){throw "Odin benchmark build failed; see $benchDevLog"}
$benchRun1=InvokeCaptured $benchCandidate
$benchRun2=InvokeCaptured $benchCandidate
if($benchRun1.text -cne $benchRun2.text){throw 'Two deterministic functional bench runs differ'}
if($benchRun1.text -notmatch 'status=PASS' -or $benchRun1.text -notmatch 'hmm_cases_passed=4' -or $benchRun1.text -notmatch 'lawvere_queries=200'){throw 'Functional bench output missed a locked case count'}
$benchHash=InstallCanonical $benchCandidate $benchFinal 'bench'
$benchFinalCheck=InvokeCaptured $benchFinal
if($benchFinalCheck.text -cne $benchRun1.text){throw 'Canonical bench binary differs from verified functional output'}
WriteUtf8 (Join-Path $out 'BENCH-BUILD-LOG.txt') ((($benchBuildLines|ForEach-Object{[string]$_}) -join "`n")+"`n")
WriteUtf8 (Join-Path $out 'FUNCTIONAL-RUN-001.txt') $benchRun1.text
WriteUtf8 (Join-Path $out 'FUNCTIONAL-RUN-002.txt') $benchRun2.text
$functionalHash=Sha (Join-Path $out 'FUNCTIONAL-RUN-001.txt')
WriteUtf8 (Join-Path $out 'DETERMINISM-CHECK.txt') "functional_bench_runs_byte_identical=true`nfunctional_bench_stdout_sha256=$functionalHash`nreceipt_contains_timings=false`n"

$frozen=[System.Collections.Generic.List[object]]::new()
$g0Doc=Get-Content -LiteralPath $g0 -Raw | ConvertFrom-Json
$reconDoc=Get-Content -LiteralPath $recon -Raw | ConvertFrom-Json
foreach($group in $g0Doc.verified_sets.PSObject.Properties){
 $groupRows=[System.Collections.Generic.List[object]]::new()
 VerifyG0Node $group.Value $groupRows
 $countKey=switch($group.Name){'a002'{'a002_r03'}'a003'{'a003_r02'}default{$group.Name}}
 $countProp=$g0Doc.verified_counts.PSObject.Properties[$countKey]
 if($group.Name -eq 'prior_executables'){$expectedGroupCount=[int]$reconDoc.independently_verified_executable_count}
 elseif($null -ne $countProp){$expectedGroupCount=[int]$countProp.Value}
 elseif($group.Name -eq 'a004_receipt'){$expectedGroupCount=1}
 else{throw "G0 has an uncounted verification group: $($group.Name)"}
 if($groupRows.Count -ne $expectedGroupCount){throw "G0 group $($group.Name) expected $expectedGroupCount rows but verified $($groupRows.Count)"}
 foreach($row in $groupRows){$frozen.Add($row)}
}
if($frozen.Count -ne 203){throw "Expected 203 independently enumerated G0 rows; verified $($frozen.Count)"}
foreach($bin in $reconDoc.executables){
 $binPath=([string]$bin.path).Replace('/','\')
 if(-not(Test-Path -LiteralPath $binPath -PathType Leaf)){throw "Reconciled prior binary missing: $($bin.path)"}
 $binItem=Get-Item -LiteralPath $binPath
 if($binItem.Length -ne [long]$bin.bytes -or (Sha $binPath) -ne [string]$bin.sha256){throw "Reconciled prior binary changed: $($bin.path)"}
}
if((git status --short -- rust rust-native) -ne $null){$hygiene=(git status --short -- rust rust-native | Out-String).Trim();if($hygiene){throw "Frozen Rust trees show changes: $hygiene"}}

$binaryRows=[System.Collections.Generic.List[object]]::new()
$a005Bins=@(Get-ChildItem -LiteralPath $gTarget -File -Filter 'mnemosyne_bc01_a005_*.exe' | Sort-Object Name)
foreach($bin in $a005Bins){$binaryRows.Add([ordered]@{path=$bin.FullName.Replace('\','/');bytes=[long]$bin.Length;sha256=(Sha $bin.FullName)})}
$sourceRows=[System.Collections.Generic.List[object]]::new()
$sourceFiles=@(Get-ChildItem -LiteralPath $pkg -File -Recurse -Filter '*.odin' | Sort-Object FullName)
$sourceFiles+=@(
 (Join-Path $pkg 'build.ps1')
 (Join-Path $pkg 'build-a005.ps1')
 (Join-Path $out 'FINALIZE-A005-REV02.ps1')
 (Join-Path $out 'G0-PREFLIGHT-A005.ps1')
 (Join-Path $out 'G0-EXECUTABLE-RECONCILIATION-A005.ps1')
)
foreach($file in $sourceFiles){$sourceRows.Add([ordered]@{path=(RepoRelative $file);bytes=[long](Get-Item -LiteralPath $file).Length;sha256=(Sha $file)})}
$sourceRows+=$binaryRows
$sourceDoc=[ordered]@{
 schema='mnemosyne-bc01-a005-source-manifest-v1'
 attempt='mnemosyne-bc01-a005'
 authority='proposed'
 scientific_qualification='HOLD'
 self_hash_excluded=$true
 imported_read_only=[ordered]@{package='Orraea-Odin/cbwa-v2';attempt='a007';manifest_sha256='25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d'}
 source_and_build_files=$sourceRows.ToArray()
}
$sourcePath=Join-Path $out 'A005-SOURCE-MANIFEST.json'
WriteUtf8 $sourcePath (($sourceDoc|ConvertTo-Json -Depth 12 -Compress)+"`n")
$sourceHash=Sha $sourcePath
WriteUtf8 "$sourcePath.sha256" "$sourceHash  A005-SOURCE-MANIFEST.json`n"

$benchLines=@($benchRun1.text.TrimEnd("`n").Split("`n"))
$timingDoc=[ordered]@{
 schema='mnemosyne-bc01-a005-timing-sidecar-v1'
 measurement='Odin functional bench process wall time; host and Windows file cache are not controlled as physical cold-storage throughput'
 functional_bench_run_ms=@($benchRun1.elapsed_ms,$benchRun2.elapsed_ms)
 final_bench_verification_ms=$benchFinalCheck.elapsed_ms
 test_suite_candidates_ms=$null
 timings_excluded_from_functional_receipt=$true
}
WriteUtf8 (Join-Path $out 'A005-TIMING-SIDECAR.json') (($timingDoc|ConvertTo-Json -Depth 8 -Compress)+"`n")

$receiptDoc=[ordered]@{
 schema='mnemosyne-bc01-a005-receipt-v1'
 campaign='ginger-kitsune-odin-lab-v01'
 attempt='mnemosyne-bc01-a005'
 authority='proposed'
 status='partial'
 scientific_qualification='HOLD'
 review_kind='single-agent engineering verification'
 compiler='Odin dev-2026-12'
 build_flags='-o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01; bounds checks enabled'
 frozen_custody=[ordered]@{original_g0_sha256=$g0Sha;g0_reconciliation_sha256=$reconSha;verified_g0_file_rows=$frozen.Count;prior_executable_count=7;a007_manifest_sha256='25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d'}
 inherited_tests=[ordered]@{a001_a004=24;passed=$true;current_package_total=34}
 gates=[ordered]@{
  A5_G0='PASS';A5_G1='PASS';A5_G2='PASS';A5_G3='PASS';A5_G4='PASS';A5_G5='PASS_WITH_BASE_COST_LIMITATION';A5_G6='PARTIAL_DUAL_FILE_CRASH_BOUNDARY_UNTESTED';A5_G7='PASS'
 }
 hmm=[ordered]@{k_values=@(2,4,8,16);steps_each=1000;interval_soundness_violations=0;max_width_q40=6;max_width_probability='6/1099511627776';u128_bound='per-step accumulator stays below 2^93 under 48-bit state, Q40 transitions, K<=16, and likelihood<=2^20'}
 curvature=[ordered]@{dimension=32;rank=8;stream_events=1000;gain_queries=256;rank8_bounded=224;rank8_reconstitute=32;rank0_bounded=0;rank0_reconstitute=256;gain_bound_violations=0;orthogonal_axes_caught=24;decay_gamma='0.99';retraction_reference_max_abs_error='<1e-12'}
 lawvere_alt=[ordered]@{nodes=1024;directed_edges=3968;landmarks=16;queries=200;distance_mismatches=0;heuristic_admissibility_violations=0;settled_nodes=10013;finite_undo_window='index expires at next tick and refreshed snapshot succeeds';route_cost='caller-supplied base_cost; no radius-to-scalar-cost conversion was specified'}
 fiber=[ordered]@{stratum_guard='cross-stratum operations refused';generations=8;records=2048;retractions=50;cross_generation_retractions=50;cross_generation_curvature_retractions=25;cluster_hmm_and_curvature=4;cluster_suffix_exact_matrix_mismatches=0;independent_cluster_payload_reads=0;reopen_checkpoint_mismatches=0;sidecar_orphan_tail='truncated only after committed prefix verification';sidecar_midstream_tamper='refused'}
 memory=[ordered]@{hmm_warm_allocations=0;curvature_warm_allocations=0;lawvere_warm_allocations=0;fiber_warm_allocations=0;leaks=0;bad_frees=0}
 deterministic_functional_bench=[ordered]@{runs=2;byte_identical=$true;stdout_sha256=$functionalHash;timings_in_receipt=$false}
 source_manifest_sha256=$sourceHash
 final_binaries=@(
  [ordered]@{path='G:/mnemosyne-bc01-target/mnemosyne_bc01_a005_test.exe';bytes=(Get-Item $testFinal).Length;sha256=(Sha $testFinal)},
  [ordered]@{path='G:/mnemosyne-bc01-target/mnemosyne_bc01_a005_bench.exe';bytes=(Get-Item $benchFinal).Length;sha256=(Sha $benchFinal)}
 )
 limitations=@(
  'The fixed 24-byte a004 payload cannot hold the new model records. a005 pairs a separately checksummed fiber_v2.events stream with a004 marker records; this companion root is not inside the a007 envelope or cold_H.bin chunk root.',
  'Lawvere ALT indexes caller-supplied base_cost. Irreversibility_Radius controls tick validity; the protocol did not define a scalar conversion from radius to route cost.',
  'A5-G6 reuses the inherited a004 C1-C5 store crash tests and adds a005 sidecar tail and tamper controls; a crash-injection campaign over the combined dual-file commit boundary is not implemented.',
  'Engineering and synthetic controls only; scientific qualification remains HOLD.'
 )
}
$receiptPath=Join-Path $out 'A005-RECEIPT.json'
WriteUtf8 $receiptPath (($receiptDoc|ConvertTo-Json -Depth 18 -Compress)+"`n")
$receiptHash=Sha $receiptPath
WriteUtf8 "$receiptPath.sha256" "$receiptHash  A005-RECEIPT.json`n"

$results=@'
# MNEMOSYNE BC-01 a005

**Disposition:** partial engineering attempt; proposed / `HOLD`.

- **Suite:** 34/34 package tests passed, including the 24 inherited a001–a004 checks. The current package build used Odin `dev-2026-12`, `-o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01`, bounds checks enabled.
- **K-state HMM:** K=2/4/8/16, 1,000 steps each, zero interval containment violations; maximum observed width was 6 Q40 units.
- **Curvature:** d=32, rank=8, 1,000 observations; exact 32D reference gain was enclosed. All 24 directions orthogonal to the learned 8D subspace requested reconstitution. Rank-8 answered 224/256 benchmark queries bounded versus rank-zero 0/256.
- **Directed routes:** 200/200 ALT distances matched Dijkstra on 1,024 nodes and 3,968 directed edges; 10,013 total A* settled nodes. A finite undo window expires the index at the next tick and the refreshed snapshot passes.
- **Durable fiber replay:** eight generations and 2,048 records include 50 cross-generation retractions (25 in curvature clusters), including the G5-to-G2 HMM case. Curvature checkpoint replay preserves bit-exact matrices by replaying additions and retractions in sequence order. Reopen, tamper refusal, orphan-tail truncation, and cluster read isolation passed.
- **Hot paths:** tracking allocator observed zero allocations for warm HMM, curvature gain, ALT, HMM suffix, and curvature suffix queries. Odin test runner reported zero leaks and bad frees.
- **Determinism:** two functional benchmark outputs were byte-identical. Timing values are isolated in `A005-TIMING-SIDECAR.json`.

**Gate boundary:** A5-G6 is partial. The inherited a004 C1–C5 store crash gauntlet passes, and a005 separately tests sidecar tamper refusal and orphan-tail recovery; crash injection at the combined WAL-plus-sidecar commit boundary remains untested.

**Registered limitations:** a005 stores model-specific events in a separately checksummed `fiber_v2.events` companion because the frozen a004 record is only 24 bytes. The companion root is not committed into the a007 envelope or `cold_H.bin` root. ALT uses caller-supplied `base_cost`; no radius-to-cost conversion was specified. Qualification remains `HOLD`.

Receipt SHA-256: `$receiptHash`  
Source manifest SHA-256: `$sourceHash`  
Read-only a007 manifest: `25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d`
'@
$results=$results.Replace('$receiptHash',$receiptHash).Replace('$sourceHash',$sourceHash)
WriteUtf8 (Join-Path $out 'RESULTS.md') $results

$artifactPath=Join-Path $out 'A005-ARTIFACT-MANIFEST.json'
$artifactSha="$artifactPath.sha256"
$artifactFiles=@(Get-ChildItem -LiteralPath $out -File -Recurse | Where-Object {$_.FullName -ine $artifactPath -and $_.FullName -ine $artifactSha})
$artifactRows=[System.Collections.Generic.List[object]]::new()
foreach($file in $artifactFiles){$artifactRows.Add([ordered]@{path=(RepoRelative $file.FullName);bytes=[long]$file.Length;sha256=(Sha $file.FullName)})}
foreach($bin in $a005Bins){$artifactRows.Add([ordered]@{path=$bin.FullName.Replace('\','/');bytes=[long]$bin.Length;sha256=(Sha $bin.FullName)})}
$artifactDoc=[ordered]@{schema='mnemosyne-bc01-a005-artifact-manifest-v1';attempt='mnemosyne-bc01-a005';authority='proposed';scientific_qualification='HOLD';self_hash_excluded=$true;artifacts=$artifactRows.ToArray()}
WriteUtf8 $artifactPath (($artifactDoc|ConvertTo-Json -Depth 12 -Compress)+"`n")
$artifactHash=Sha $artifactPath
WriteUtf8 $artifactSha "$artifactHash  A005-ARTIFACT-MANIFEST.json`n"

Write-Output "a005 partial: 34/34 tests; HMM K=2/4/8/16; 50 cross-generation retractions; receipt=$receiptHash; source=$sourceHash; artifacts=$artifactHash"
