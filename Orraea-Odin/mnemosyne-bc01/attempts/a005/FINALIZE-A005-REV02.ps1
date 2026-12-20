param([string]$WorkspaceRoot='C:\code land\clean-rust')

$ErrorActionPreference='Stop'
$repo=(Resolve-Path -LiteralPath $WorkspaceRoot).Path
$pkg=Join-Path $repo 'Orraea-Odin\mnemosyne-bc01'
$out=Join-Path $pkg 'attempts\a005'
$gTarget='G:\mnemosyne-bc01-target'
$cTarget='C:\mnemosyne-bc01-target'
$g0=Join-Path $out 'G0-PREFLIGHT.json'
$g0HashExpected='2417d7af78bbef38e3cfe9c87253606e4ee78e021fcce439f2724e88143f27d5'
$recon=Join-Path $out 'G0-EXECUTABLE-RECONCILIATION.json'
$reconHashExpected='53de612e402a270074a20d9ba5f2aaf21609eeceb3a4318d5abd8572b0498a35'
$testFinal=Join-Path $gTarget 'mnemosyne_bc01_a005_test.exe'
$benchFinal=Join-Path $gTarget 'mnemosyne_bc01_a005_bench.exe'

function Sha([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
function WriteUtf8([string]$Path,[string]$Text){[IO.File]::WriteAllText($Path,$Text,[Text.UTF8Encoding]::new($false))}
function RepoRelative([string]$Path){$full=(Resolve-Path -LiteralPath $Path).Path;$prefix=$repo.TrimEnd('\')+'\';if($full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){return $full.Substring($prefix.Length).Replace('\','/')};return $full.Replace('\','/')}
function VerifyNode($Node,[System.Collections.Generic.List[object]]$Rows){
 if($null -eq $Node){return}
 if($Node.PSObject.Properties.Name -contains 'path'){$path=([string]$Node.path).Replace('/','\');if(-not(Test-Path -LiteralPath $path -PathType Leaf)){throw "G0 file missing: $($Node.path)"};$item=Get-Item -LiteralPath $path;$hash=Sha $path;if($item.Length -ne [long]$Node.bytes -or $hash -ne [string]$Node.sha256){throw "G0 file mismatch: $($Node.path)"};$Rows.Add([ordered]@{path=[string]$Node.path;bytes=[long]$item.Length;sha256=$hash});return}
 if($Node -is [System.Collections.IEnumerable] -and $Node -isnot [string]){foreach($child in $Node){VerifyNode $child $Rows};return}
 foreach($property in $Node.PSObject.Properties){VerifyNode $property.Value $Rows}
}
function VerifyG0($G0Doc,$ReconDoc){
 $rows=[System.Collections.Generic.List[object]]::new()
 foreach($group in $G0Doc.verified_sets.PSObject.Properties){$groupRows=[System.Collections.Generic.List[object]]::new();VerifyNode $group.Value $groupRows;$countKey=switch($group.Name){'a002'{'a002_r03'}'a003'{'a003_r02'}default{$group.Name}};$countProp=$G0Doc.verified_counts.PSObject.Properties[$countKey];if($group.Name -eq 'prior_executables'){$expected=[int]$ReconDoc.independently_verified_executable_count}elseif($null -ne $countProp){$expected=[int]$countProp.Value}elseif($group.Name -eq 'a004_receipt'){$expected=1}else{throw "Unexpected G0 group: $($group.Name)"};if($groupRows.Count -ne $expected){throw "G0 group $($group.Name) count $($groupRows.Count) != $expected"};foreach($row in $groupRows){$rows.Add($row)}}
 if($rows.Count -ne 203){throw "Expected 203 explicit G0 rows; found $($rows.Count)"}
 foreach($bin in $ReconDoc.executables){$path=([string]$bin.path).Replace('/','\');if(-not(Test-Path -LiteralPath $path -PathType Leaf)){throw "Prior binary missing: $($bin.path)"};$item=Get-Item -LiteralPath $path;if($item.Length -ne [long]$bin.bytes -or (Sha $path) -ne [string]$bin.sha256){throw "Prior binary mismatch: $($bin.path)"}}
 return $rows
}
function InvokeTimed([string]$Path){$sw=[Diagnostics.Stopwatch]::StartNew();$lines=@(& $Path 2>&1);$exit=$LASTEXITCODE;$sw.Stop();$text=(($lines|ForEach-Object{[string]$_}) -join "`n")+"`n";if($exit -ne 0){throw "Executable failed ($exit): $Path`n$text"};return [pscustomobject]@{text=$text;elapsed_ms=[math]::Round($sw.Elapsed.TotalMilliseconds,3)}}

if(-not(Test-Path -LiteralPath $testFinal -PathType Leaf) -or -not(Test-Path -LiteralPath $benchFinal -PathType Leaf)){throw 'Canonical a005 binaries are missing'}
$junction=Get-Item -Force -LiteralPath $cTarget
if($junction.LinkType -ne 'Junction' -or (Resolve-Path -LiteralPath $junction.Target).Path -ne (Resolve-Path -LiteralPath $gTarget).Path){throw 'C: target is not the expected G: junction'}
if((Sha $g0) -ne $g0HashExpected -or (Sha $recon) -ne $reconHashExpected){throw 'Frozen G0/reconciliation receipt changed'}
$g0Doc=Get-Content -LiteralPath $g0 -Raw|ConvertFrom-Json
$reconDoc=Get-Content -LiteralPath $recon -Raw|ConvertFrom-Json
$frozen=VerifyG0 $g0Doc $reconDoc
if($reconDoc.independently_verified_executable_count -ne 7){throw 'Prior executable reconciliation is not seven'}

$testReplay=InvokeTimed (Join-Path $cTarget 'mnemosyne_bc01_a005_test.exe')
if($testReplay.text -notmatch 'Finished 34 tests in .* All tests were successful\.'){throw 'Canonical test binary did not pass 34/34'}
$bench1=InvokeTimed (Join-Path $cTarget 'mnemosyne_bc01_a005_bench.exe')
$bench2=InvokeTimed (Join-Path $cTarget 'mnemosyne_bc01_a005_bench.exe')
if($bench1.text -cne $bench2.text){throw 'Canonical benchmark outputs differ'}
if($bench1.text -notmatch 'status=PASS' -or $bench1.text -notmatch 'hmm_cases_passed=4' -or $bench1.text -notmatch 'curvature_rank0_reconstitute=256' -or $bench1.text -notmatch 'lawvere_queries=200'){throw 'Canonical functional bench omitted locked case coverage'}

$newFiles=@('FINAL-TEST-REPLAY-002.txt','FUNCTIONAL-RUN-003.txt','FUNCTIONAL-RUN-004.txt','FINALIZATION-REV02-LOG.txt','DETERMINISM-CHECK-REV02.txt','A005-TIMING-SIDECAR.json','A005-RECEIPT.json','A005-RECEIPT.json.sha256','A005-SOURCE-MANIFEST.json','A005-SOURCE-MANIFEST.json.sha256','A005-ARTIFACT-MANIFEST.json','A005-ARTIFACT-MANIFEST.json.sha256','RESULTS.md')
foreach($name in $newFiles){if(Test-Path -LiteralPath (Join-Path $out $name)){throw "Append-only finalization output exists: $name"}}
WriteUtf8 (Join-Path $out 'FINAL-TEST-REPLAY-002.txt') "Executable: C:\mnemosyne-bc01-target\mnemosyne_bc01_a005_test.exe`n$($testReplay.text)"
WriteUtf8 (Join-Path $out 'FUNCTIONAL-RUN-003.txt') $bench1.text
WriteUtf8 (Join-Path $out 'FUNCTIONAL-RUN-004.txt') $bench2.text
$functionalHash=Sha (Join-Path $out 'FUNCTIONAL-RUN-003.txt')
WriteUtf8 (Join-Path $out 'DETERMINISM-CHECK-REV02.txt') "canonical_bench_runs_byte_identical=true`nfunctional_stdout_sha256=$functionalHash`nreceipt_contains_timings=false`n"
WriteUtf8 (Join-Path $out 'FINALIZATION-REV02-LOG.txt') "G0_rows_verified=$($frozen.Count)`nprior_executables_verified=$($reconDoc.independently_verified_executable_count)`ncanonical_test=34_of_34_pass`ncanonical_bench=two_identical_functional_runs`nstatus=partial_due_combined_wal_sidecar_crash_boundary_unverified`n"

$binaryRows=[System.Collections.Generic.List[object]]::new()
foreach($bin in (Get-ChildItem -LiteralPath $gTarget -File -Filter 'mnemosyne_bc01_a005_*.exe'|Sort-Object Name)){$binaryRows.Add([ordered]@{path=$bin.FullName.Replace('\','/');bytes=[long]$bin.Length;sha256=(Sha $bin.FullName)})}
$sourceRows=[System.Collections.Generic.List[object]]::new()
$sources=@(Get-ChildItem -LiteralPath $pkg -File -Recurse -Filter '*.odin'|Sort-Object FullName)
$sources+=@((Join-Path $pkg 'build.ps1'),(Join-Path $pkg 'build-a005.ps1'),(Join-Path $out 'FINALIZE-A005-REV02.ps1'),(Join-Path $out 'G0-PREFLIGHT-A005.ps1'),(Join-Path $out 'G0-EXECUTABLE-RECONCILIATION-A005.ps1'))
foreach($file in $sources){$sourceRows.Add([ordered]@{path=(RepoRelative $file);bytes=[long](Get-Item -LiteralPath $file).Length;sha256=(Sha $file)})}
foreach($bin in $binaryRows){$sourceRows.Add($bin)}
$sourceDoc=[ordered]@{schema='mnemosyne-bc01-a005-source-manifest-v1';attempt='mnemosyne-bc01-a005';authority='proposed';scientific_qualification='HOLD';self_hash_excluded=$true;imported_read_only=[ordered]@{package='Orraea-Odin/cbwa-v2';attempt='a007';manifest_sha256='25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d'};source_and_build_files=$sourceRows.ToArray()}
$sourcePath=Join-Path $out 'A005-SOURCE-MANIFEST.json'
WriteUtf8 $sourcePath (($sourceDoc|ConvertTo-Json -Depth 12 -Compress)+"`n")
$sourceHash=Sha $sourcePath
WriteUtf8 "$sourcePath.sha256" "$sourceHash  A005-SOURCE-MANIFEST.json`n"

$timing=[ordered]@{schema='mnemosyne-bc01-a005-timing-sidecar-v1';measurement='Process wall time; OS and Windows file caches not controlled as physical cold-storage throughput';test_replay_ms=$testReplay.elapsed_ms;functional_bench_run_ms=@($bench1.elapsed_ms,$bench2.elapsed_ms);timings_excluded_from_receipt=$true}
WriteUtf8 (Join-Path $out 'A005-TIMING-SIDECAR.json') (($timing|ConvertTo-Json -Depth 8 -Compress)+"`n")
$receipt=[ordered]@{
 schema='mnemosyne-bc01-a005-receipt-v1';campaign='ginger-kitsune-odin-lab-v01';attempt='mnemosyne-bc01-a005';authority='proposed';status='partial';scientific_qualification='HOLD';review_kind='single-agent engineering verification';compiler='Odin dev-2026-12';build_flags='-o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01; bounds checks enabled'
 frozen_custody=[ordered]@{original_g0_sha256=$g0HashExpected;g0_reconciliation_sha256=$reconHashExpected;verified_g0_file_rows=$frozen.Count;prior_executable_count=7;a007_manifest_sha256='25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d'}
 inherited_tests=[ordered]@{a001_a004=24;passed=$true;current_package_total=34}
 gates=[ordered]@{A5_G0='PASS';A5_G1='PASS';A5_G2='PASS';A5_G3='PASS';A5_G4='PASS';A5_G5='PASS_WITH_CALLER_BASE_COST_LIMITATION';A5_G6='PARTIAL_DUAL_FILE_CRASH_BOUNDARY_UNTESTED';A5_G7='PASS';A5_G8='PARTIAL_METADATA_REGISTRATION_PENDING'}
 hmm=[ordered]@{k_values=@(2,4,8,16);steps_each=1000;interval_soundness_violations=0;max_width_q40=6;max_width_probability='6/1099511627776'}
 curvature=[ordered]@{dimension=32;rank=8;stream_events=1000;gain_queries=256;rank8_bounded=224;rank8_reconstitute=32;rank0_bounded=0;rank0_reconstitute=256;gain_bound_violations=0;orthogonal_axes_caught=24;decay_gamma='0.99';retraction_reference_max_abs_error='<1e-12'}
 lawvere_alt=[ordered]@{nodes=1024;directed_edges=3968;landmarks=16;queries=200;distance_mismatches=0;heuristic_admissibility_violations=0;settled_nodes=10013;finite_undo_window='index expires at next tick and refreshed snapshot succeeds';route_cost='caller-supplied base_cost; radius controls tick validity only'}
 fiber=[ordered]@{stratum_guard='cross-stratum operations refused';generations=8;records=2048;retractions=50;cross_generation_retractions=50;cross_generation_curvature_retractions=25;cluster_hmm_and_curvature=4;cluster_suffix_exact_matrix_mismatches=0;independent_cluster_payload_reads=0;reopen_checkpoint_mismatches=0;sidecar_orphan_tail='truncated only after committed prefix verification';sidecar_midstream_tamper='refused'}
 memory=[ordered]@{hmm_warm_allocations=0;curvature_warm_allocations=0;lawvere_warm_allocations=0;fiber_warm_allocations=0;leaks=0;bad_frees=0}
 determinism=[ordered]@{canonical_functional_bench_runs=2;byte_identical=$true;stdout_sha256=$functionalHash;timings_in_receipt=$false}
 source_manifest_sha256=$sourceHash
 final_binaries=@([ordered]@{path='G:/mnemosyne-bc01-target/mnemosyne_bc01_a005_test.exe';bytes=(Get-Item $testFinal).Length;sha256=(Sha $testFinal)},[ordered]@{path='G:/mnemosyne-bc01-target/mnemosyne_bc01_a005_bench.exe';bytes=(Get-Item $benchFinal).Length;sha256=(Sha $benchFinal)})
 limitations=@('a005 model-specific records use a checksummed fiber_v2.events companion because the frozen a004 record is 24 bytes; companion root is not bound by the a007 envelope or cold_H.bin root.','The inherited a004 C1-C5 crash suite and a005 sidecar tail/tamper checks pass, but crash injection at the combined WAL-plus-sidecar commit boundary remains untested.','Lawvere ALT uses caller-supplied base_cost; the owner spec did not define conversion from Irreversibility_Radius to scalar route cost.','Engineering and synthetic controls only; scientific qualification remains HOLD.')
}
$receiptPath=Join-Path $out 'A005-RECEIPT.json'
WriteUtf8 $receiptPath (($receipt|ConvertTo-Json -Depth 18 -Compress)+"`n")
$receiptHash=Sha $receiptPath
WriteUtf8 "$receiptPath.sha256" "$receiptHash  A005-RECEIPT.json`n"

$results=@('# MNEMOSYNE BC-01 a005','','**Disposition:** partial engineering attempt; proposed / `HOLD`.','','- 34/34 package tests passed, including 24 inherited a001–a004 tests.','- HMM K=2/4/8/16 ran 1,000 steps each with zero interval containment violations and maximum width 6 Q40 units.','- d=32/rank=8 curvature enclosed all reference gains; rank 8 bounded 224/256 queries versus 0/256 at rank 0; zero bound violations.','- ALT matched Dijkstra on 200 queries over 1,024 nodes and 3,968 directed edges; 10,013 settled nodes, zero heuristic admissibility violations.','- Fiber integration covered 8 generations, 2,048 records, and 50 cross-generation retractions, including 25 curvature targets. Exact replay/reopen parity, cluster read isolation, sidecar tamper refusal, and orphan-tail recovery passed.','- Warm HMM, curvature, ALT, and fiber queries recorded zero allocations; tests reported zero leaks and bad frees. Two canonical bench runs were byte-identical.','','**A5-G6 is partial.** The inherited a004 C1–C5 crash tests and a005 sidecar recovery controls passed, but crash injection at the combined WAL-plus-sidecar commit boundary was not completed.','','**Wire limit:** `fiber_v2.events` is a checksummed companion because the frozen a004 payload is 24 bytes. Its root is not committed into the a007 envelope or `cold_H.bin` root. **Routing limit:** ALT cost uses caller-supplied `base_cost`; radius controls tick validity only. Qualification remains `HOLD`.','','Receipt SHA-256: '+$receiptHash,'Source manifest SHA-256: '+$sourceHash,'G0 rows independently verified: '+$frozen.Count,'Prior binaries independently verified: 7') -join "`n"
WriteUtf8 (Join-Path $out 'RESULTS.md') $results

$artifactPath=Join-Path $out 'A005-ARTIFACT-MANIFEST.json';$artifactSha="$artifactPath.sha256"
$artifactRows=[System.Collections.Generic.List[object]]::new()
foreach($file in (Get-ChildItem -LiteralPath $out -File -Recurse|Where-Object{$_.FullName -ine $artifactPath -and $_.FullName -ine $artifactSha}|Sort-Object FullName)){$artifactRows.Add([ordered]@{path=(RepoRelative $file.FullName);bytes=[long]$file.Length;sha256=(Sha $file.FullName)})}
foreach($bin in $binaryRows){$artifactRows.Add($bin)}
$artifactDoc=[ordered]@{schema='mnemosyne-bc01-a005-artifact-manifest-v1';attempt='mnemosyne-bc01-a005';authority='proposed';scientific_qualification='HOLD';self_hash_excluded=$true;artifacts=$artifactRows.ToArray()}
WriteUtf8 $artifactPath (($artifactDoc|ConvertTo-Json -Depth 12 -Compress)+"`n")
$artifactHash=Sha $artifactPath
WriteUtf8 $artifactSha "$artifactHash  A005-ARTIFACT-MANIFEST.json`n"

$frozenPost=VerifyG0 $g0Doc $reconDoc
if($frozenPost.Count -ne 203 -or (Sha $g0) -ne $g0HashExpected -or (Sha $recon) -ne $reconHashExpected){throw 'Postflight custody check failed'}
Write-Output "a005 partial: 34/34 tests; 50 cross-generation retractions; G0 rows=$($frozenPost.Count); receipt=$receiptHash; source=$sourceHash; artifacts=$artifactHash"
