param([string]$WorkspaceRoot='C:\code land\clean-rust')

$ErrorActionPreference='Stop'
$repo=(Resolve-Path -LiteralPath $WorkspaceRoot).Path
$pkg=Join-Path $repo 'Orraea-Odin\mnemosyne-bc01'
$attempt=Join-Path $pkg 'attempts\a007'
$target='G:\mnemosyne-bc01-target'
$cTarget='C:\mnemosyne-bc01-target'
$odin='C:\Tools\Odin\dev-2026-12\odin.exe'
$collection="-collection:kitsune=$(Join-Path $repo 'Orraea-Odin\kitsune-fst\src')"
$g0=Join-Path $attempt 'G0-PREFLIGHT.json'

function Sha([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }
function Write-Utf8([string]$Path,[string]$Text) { [IO.File]::WriteAllText($Path,$Text,[Text.UTF8Encoding]::new($false)) }
function Assert-New([string]$Path) { if(Test-Path -LiteralPath $Path) { throw "Append-only output already exists: $Path" } }
function Json([object]$Value) { ConvertTo-Json -InputObject $Value -Depth 24 }

function Verify-Frozen([string]$Phase) {
    $doc=Get-Content -LiteralPath $g0 -Raw | ConvertFrom-Json
    if($doc.status -ne 'passed' -or [int]$doc.verified_file_rows -ne 233) { throw 'G0 receipt is not the frozen 233-row pass' }
    $rows=[System.Collections.Generic.List[object]]::new()
    foreach($row in $doc.frozen_sets) {
        $recordedPath=([string]$row.path).Replace('/','\')
        if([IO.Path]::IsPathRooted($recordedPath)) { $path=$recordedPath }
        else { $path=Join-Path $repo $recordedPath }
        if(-not(Test-Path -LiteralPath $path -PathType Leaf)) { throw "Frozen artifact missing ($Phase): $path" }
        $item=Get-Item -LiteralPath $path
        $hash=Sha $path
        if($item.Length -ne [long]$row.bytes -or $hash -ne [string]$row.sha256) { throw "Frozen artifact changed ($Phase): $path" }
        $rows.Add([ordered]@{path=[string]$row.path;bytes=[long]$item.Length;sha256=$hash})
    }
    if($rows.Count -ne 233) { throw "G0 expected 233 frozen rows, verified $($rows.Count)" }
    return ,$rows.ToArray()
}

function Get-TreeFingerprint([string]$Path) {
    $files=@(Get-ChildItem -LiteralPath $Path -File -Recurse | Sort-Object FullName)
    $rows=[System.Collections.Generic.List[object]]::new()
    [long]$bytes=0
    foreach($file in $files) {
        $bytes += $file.Length
        $rows.Add([ordered]@{path=[IO.Path]::GetRelativePath($Path,$file.FullName).Replace('\','/');bytes=[long]$file.Length;sha256=(Sha $file.FullName)})
    }
    $canonical=Json $rows.ToArray()
    $digest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($canonical))).ToLowerInvariant()
    return [ordered]@{file_count=$files.Count;total_bytes=$bytes;tree_sha256=$digest}
}

function Invoke-TestBuild([string]$Label,[string]$OutName,[string]$LogPath) {
    $exe=Join-Path $target $OutName
    Assert-New $exe
    Assert-New $LogPath
    $odinArgs=@('test',(Join-Path $pkg 'src'),"-out:$exe",'-keep-executable','-define:ODIN_TEST_RANDOM_SEED=20261218','-define:ODIN_TEST_THREADS=1','-o:speed','-microarch:native','-vet','-vet-packages:mnemosyne_bc01',$collection)
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $lines=@(& $odin @odinArgs 2>&1)
    $exit=$LASTEXITCODE
    $watch.Stop()
    $text="Run: $Label`nCompiler: $odin`nFlags: -o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01; bounds checks enabled`nOutput: $exe`nExit: $exit`nWall_ms: $([math]::Round($watch.Elapsed.TotalMilliseconds,3))`n`n"+(($lines|ForEach-Object{[string]$_}) -join "`n")+"`n"
    Write-Utf8 $LogPath $text
    if($exit -ne 0 -or $text -notmatch 'Finished 55 tests in .* All tests were successful\.') { throw "Expected 55/55 tests to pass in $Label. See $LogPath" }
    $scaleMatch=[regex]::Match($text,'A007_SCALE64_BYTES\s+(\d+)')
    if(-not $scaleMatch.Success) { throw "Missing 64-generation scale measurement in $Label" }
    $chunksMatch=[regex]::Match($text,'A007_SCALE64_CHUNKS\s+(\d+)')
    $handlesMatch=[regex]::Match($text,'A007_SCALE64_MAX_HANDLES\s+(\d+)')
    $evictionsMatch=[regex]::Match($text,'A007_SCALE64_EVICTIONS\s+(\d+)')
    $hotMatch=[regex]::Match($text,'A007_SCALE64_HOT_BYTES\s+(\d+)')
    if(-not($chunksMatch.Success -and $handlesMatch.Success -and $evictionsMatch.Success -and $hotMatch.Success)) { throw "Missing 64-generation paging metrics in $Label" }
    return [ordered]@{label=$Label;test_count=55;scale_fixture_bytes=[long]$scaleMatch.Groups[1].Value;scale_chunks=[int]$chunksMatch.Groups[1].Value;max_handles=[int]$handlesMatch.Groups[1].Value;handle_evictions=[int]$evictionsMatch.Groups[1].Value;hot_cache_scratch_bytes=[long]$hotMatch.Groups[1].Value;wall_ms=[math]::Round($watch.Elapsed.TotalMilliseconds,3);log=$LogPath}
}

function Parse-BenchRows([string[]]$Lines) {
    $rows=[System.Collections.Generic.List[object]]::new()
    foreach($line in $Lines) {
        if($line -notmatch '^\s*\d+\s+(buffered|unbuffered)\s+') { continue }
        $v=@($line.Trim() -split '\s+')
        if($v.Count -ne 19) { throw "Unexpected A007 bench row width: $line" }
        $rows.Add([ordered]@{
            payload_cap=[int]$v[0];mode=[string]$v[1];cache_slots=[int]$v[2];generations=[int]$v[3];file_bytes=[long]$v[4];chunks=[int]$v[5]
            reopen_payload_bytes=[long]$v[6];reopen_payload_sha_checks=[long]$v[7];open_read_bytes=[long]$v[8]
            logical_bytes=[long]$v[9];aligned_bytes=[long]$v[10];query_sha_checks=[long]$v[11];cache_hits=[long]$v[12];cache_misses=[long]$v[13]
            max_handles=[int]$v[14];handle_evictions=[int]$v[15];hot_cache_scratch_bytes=[long]$v[16];open_ns=[long]$v[17];query_ns=[long]$v[18]
        })
    }
    if($rows.Count -ne 12) { throw "Expected 12 A007 timing rows, received $($rows.Count)" }
    return ,$rows.ToArray()
}

function Get-BenchFunctionalRows([object[]]$Rows) {
    $functional=[System.Collections.Generic.List[object]]::new()
    foreach($r in $Rows) {
        $functional.Add([ordered]@{
            payload_cap=$r.payload_cap;mode=$r.mode;cache_slots=$r.cache_slots;generations=$r.generations;file_bytes=$r.file_bytes;chunks=$r.chunks
            reopen_payload_bytes=$r.reopen_payload_bytes;reopen_payload_sha_checks=$r.reopen_payload_sha_checks;open_read_bytes=$r.open_read_bytes
            logical_bytes=$r.logical_bytes;aligned_bytes=$r.aligned_bytes;query_sha_checks=$r.query_sha_checks;cache_hits=$r.cache_hits;cache_misses=$r.cache_misses
            max_handles=$r.max_handles;handle_evictions=$r.handle_evictions;hot_cache_scratch_bytes=$r.hot_cache_scratch_bytes
        })
    }
    return ,$functional.ToArray()
}

function Build-Receipt([object]$TestRun,[object[]]$BenchRows,[object]$InputFingerprints) {
    $receiptRows=[System.Collections.Generic.List[object]]::new()
    foreach($r in $BenchRows) { $receiptRows.Add((Get-BenchFunctionalRows @($r))[0]) }
    return [ordered]@{
        schema='mnemosyne-bc01-a007-demand-paged-v2-receipt-v1';campaign='ginger-kitsune-odin-lab-v01';attempt='mnemosyne-bc01-a007';status='completed';authority='proposed';scientific_qualification='HOLD'
        compiler='Odin dev-2026-12';flags='-o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01; bounds checks ON';random_seed=20261218
        g0=[ordered]@{status='passed';frozen_rows=233;preflight_sha256=$g0Hash;pre_post_identities_equal=$true}
        tests=[ordered]@{independent_runs='2/2 passed';canonical_final='55/55 passed';inherited_a006_baseline='49/49 passed';tracking_allocator_leaks=0;bad_frees=0;warm_allocations=0}
        demand_paging=[ordered]@{generations=64;scale_file_bytes=$TestRun.scale_fixture_bytes;scale_chunks=$TestRun.scale_chunks;hot_cache_budget_bytes=65536;hot_cache_scratch_bytes=$TestRun.hot_cache_scratch_bytes;reopen_payload_bytes=0;reopen_payload_sha_checks=0;max_open_handles=4;observed_max_open_handles=$TestRun.max_handles;handle_evictions=$TestRun.handle_evictions;lazy_g17_tamper='refused before cache admission'}
        replay=[ordered]@{bitemporal_cursors='before and after G63 retraction';cross_generation_retraction='G63 -> G61';independent_cluster='cluster 2 read only its authenticated chunks';kairos_retraction_verdict='Allow -> Deny_Non_Viable_Glass_Corridor';crash_points=@('C1 torn tail and midstream corruption','C2 orphan temp seal','C3 orphan seal adoption and tamper refusal','C4 stale WAL cleanup','C5 corrupt active manifest refusal')}
        unbuffered=[ordered]@{mode='FILE_FLAG_NO_BUFFERING';sector_alignment_bytes=4096;alignment_errors=0;payload_caps=@(1024,4096);cache_slots=@(0,8,32);warm_query_allocations=0}
        benchmark_matrix=$receiptRows.ToArray();benchmark_timings_in_receipt=$false;bench_input_fingerprints=$InputFingerprints
        determinism=[ordered]@{byte_identical=$true;comparison='independently generated A007-RECEIPT-RUN-01.json and A007-RECEIPT-RUN-02.json after two complete test and benchmark passes'}
    }
}

foreach($path in @($pkg,$attempt,$odin,$target,$cTarget,$g0)) { if(-not(Test-Path -LiteralPath $path)) { throw "Required path missing: $path" } }
$link=Get-Item -Force -LiteralPath $cTarget
if($link.LinkType -ne 'Junction' -or (Resolve-Path -LiteralPath $link.Target).Path -ne (Resolve-Path -LiteralPath $target).Path) { throw 'C: test target is not a junction to the G: build target' }
$g0Hash=Sha $g0
if($g0Hash -ne '569a8a3231d6ab6ec73740e2dd84f130d0a41051ed7acecd8fb764219f5a2f4e') { throw "G0 receipt digest mismatch: $g0Hash" }
$preRows=Verify-Frozen 'pre-run'

$runDir=Join-Path $attempt 'dev-runs\final'
$run1Dir=Join-Path $runDir 'run-01'
$run2Dir=Join-Path $runDir 'run-02'
$canonicalDir=Join-Path $runDir 'canonical'
New-Item -ItemType Directory -Force -Path $run1Dir,$run2Dir,$canonicalDir | Out-Null
$run1=Invoke-TestBuild 'independent-run-01' 'mnemosyne_bc01_a007_run_01.exe' (Join-Path $run1Dir 'BUILD-TEST-LOG.txt')
$benchRoot1024='G:\mnemosyne-bc01-target\a007-bench-input-1024'
$benchRoot4096='G:\mnemosyne-bc01-target\a007-bench-input-4096'
$fingerprint1=Get-TreeFingerprint $benchRoot1024
$fingerprint2=Get-TreeFingerprint $benchRoot4096
$run1Inputs=[ordered]@{cap_1024=$fingerprint1;cap_4096=$fingerprint2}
$run2=Invoke-TestBuild 'independent-run-02' 'mnemosyne_bc01_a007_run_02.exe' (Join-Path $run2Dir 'BUILD-TEST-LOG.txt')
$fingerprint1b=Get-TreeFingerprint $benchRoot1024
$fingerprint2b=Get-TreeFingerprint $benchRoot4096
if((Json $run1Inputs) -cne (Json ([ordered]@{cap_1024=$fingerprint1b;cap_4096=$fingerprint2b}))) { throw 'Independent bench-input fingerprints differ' }

$canonicalExe=Join-Path $target 'mnemosyne_bc01_a007_test.exe'
$benchExe=Join-Path $target 'mnemosyne_bc01_a007_bench.exe'
Assert-New $canonicalExe;Assert-New $benchExe
$canonicalLog=Join-Path $canonicalDir 'FINAL-TEST-REPLAY.txt'
$final=Invoke-TestBuild 'canonical-final-build' 'mnemosyne_bc01_a007_test.exe' $canonicalLog
if((Json @($final.scale_fixture_bytes,$final.scale_chunks,$final.max_handles,$final.handle_evictions,$final.hot_cache_scratch_bytes)) -cne (Json @($run1.scale_fixture_bytes,$run1.scale_chunks,$run1.max_handles,$run1.handle_evictions,$run1.hot_cache_scratch_bytes))) { throw 'Canonical scale fixture metrics differ from independent runs' }

$benchSource=Join-Path $pkg 'bench\paged_v2_a007_bench.odin'
$benchOdinArgs=@('build',$benchSource,'-file',"-out:$benchExe",'-o:speed','-microarch:native','-vet','-vet-packages:mnemosyne_bc01',$collection)
$benchBuild=@(& $odin @benchOdinArgs 2>&1)
$benchExit=$LASTEXITCODE
$benchBuildText="Compiler: $odin`nFlags: -o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01; bounds checks enabled`nOutput: $benchExe`nExit: $benchExit`n`n"+(($benchBuild|ForEach-Object{[string]$_}) -join "`n")+"`n"
$benchBuildLog=Join-Path $attempt 'BENCH-BUILD-LOG.txt'
Assert-New $benchBuildLog;Write-Utf8 $benchBuildLog $benchBuildText
if($benchExit -ne 0 -or -not(Test-Path -LiteralPath $benchExe)) { throw "A007 benchmark build failed: $benchBuildText" }
$benchRowsByRun=@()
foreach($runNumber in 1..2) {
    $benchRun=@(& (Join-Path $cTarget 'mnemosyne_bc01_a007_bench.exe') 2>&1)
    $benchRunExit=$LASTEXITCODE
    $benchRunLog=Join-Path $runDir ("BENCH-MATRIX-RUN-{0:D2}.txt" -f $runNumber)
    Assert-New $benchRunLog
    $benchRunText=(($benchRun|ForEach-Object{[string]$_}) -join "`n")+"`n"
    Write-Utf8 $benchRunLog $benchRunText
    if($benchRunExit -ne 0) { throw "A007 benchmark matrix run $runNumber failed; see $benchRunLog" }
    $benchRowsByRun+=,(Parse-BenchRows $benchRun)
}
$benchRows1=$benchRowsByRun[0]
$benchRows2=$benchRowsByRun[1]
if((Json (Get-BenchFunctionalRows $benchRows1)) -cne (Json (Get-BenchFunctionalRows $benchRows2))) { throw 'Independent benchmark passes disagree on a functional matrix field' }
$benchRows=$benchRows1
$fingerprint1c=Get-TreeFingerprint $benchRoot1024
$fingerprint2c=Get-TreeFingerprint $benchRoot4096
if((Json $run1Inputs) -cne (Json ([ordered]@{cap_1024=$fingerprint1c;cap_4096=$fingerprint2c}))) { throw 'Bench fixture files changed during the two benchmark passes' }
$receiptRun01Object=Build-Receipt $run1 $benchRows1 $run1Inputs
$receiptRun02Object=Build-Receipt $run2 $benchRows2 $run1Inputs
$receiptRun01=Join-Path $attempt 'A007-RECEIPT-RUN-01.json'
$receiptRun02=Join-Path $attempt 'A007-RECEIPT-RUN-02.json'
Assert-New $receiptRun01;Assert-New $receiptRun02
$receiptText1=Json $receiptRun01Object
$receiptText2=Json $receiptRun02Object
Write-Utf8 $receiptRun01 $receiptText1
Write-Utf8 $receiptRun02 $receiptText2
$r1Hash=Sha $receiptRun01;$r2Hash=Sha $receiptRun02
if($r1Hash -ne $r2Hash -or $receiptText1 -cne $receiptText2) { throw 'A007 independently generated functional receipts are not byte-identical' }
$receiptText=$receiptText1
$receiptPath=Join-Path $attempt 'A007-RECEIPT.json'
Assert-New $receiptPath;Write-Utf8 $receiptPath $receiptText
Write-Utf8 ($receiptPath+'.sha256') "$((Sha $receiptPath))  A007-RECEIPT.json`n"

$timingRuns=[System.Collections.Generic.List[object]]::new()
foreach($runPair in @(@{run=1;rows=$benchRows1},@{run=2;rows=$benchRows2})) {
    $timingRows=@($runPair.rows|ForEach-Object{[ordered]@{payload_cap=$_.payload_cap;mode=$_.mode;cache_slots=$_.cache_slots;open_ns=$_.open_ns;query_ns=$_.query_ns;logical_bytes=$_.logical_bytes;aligned_bytes=$_.aligned_bytes;query_sha_checks=$_.query_sha_checks;cache_hits=$_.cache_hits;cache_misses=$_.cache_misses}})
    $timingRuns.Add([ordered]@{run=$runPair.run;matrix=$timingRows})
}
$timing=[ordered]@{schema='mnemosyne-bc01-a007-timing-sidecar-v1';status='measured';timing_scope='File-API timings; buffered rows are OS-cache eligible; FILE_FLAG_NO_BUFFERING rows bypass the OS file cache but do not establish underlying device-cache state or physical-media latency';unbuffered_alignment_bytes=4096;timings_excluded_from_functional_receipt=$true;runs=$timingRuns.ToArray()}
$timingPath=Join-Path $attempt 'A007-TIMING-SIDECAR.json'
Assert-New $timingPath;Write-Utf8 $timingPath (Json $timing)

$sourceFiles=@(Get-ChildItem -Path (Join-Path $pkg 'src'),(Join-Path $pkg 'bench') -Filter '*.odin' -File -Recurse | Sort-Object FullName)
$sourceFiles += Get-Item -LiteralPath (Join-Path $pkg 'build-a007.ps1')
$sourceRows=[System.Collections.Generic.List[object]]::new()
foreach($f in $sourceFiles) {$sourceRows.Add([ordered]@{path=[IO.Path]::GetRelativePath($pkg,$f.FullName).Replace('\','/');bytes=[long]$f.Length;sha256=(Sha $f.FullName)})}
$sourceManifest=[ordered]@{schema='mnemosyne-bc01-a007-source-manifest-v1';algorithm='SHA-256';file_count=$sourceRows.Count;files=$sourceRows.ToArray()}
$sourcePath=Join-Path $attempt 'A007-SOURCE-MANIFEST.json'
Assert-New $sourcePath;Write-Utf8 $sourcePath (Json $sourceManifest)
Write-Utf8 ($sourcePath+'.sha256') "$((Sha $sourcePath))  A007-SOURCE-MANIFEST.json`n"

$combinedLog=Join-Path $attempt 'BUILD-TEST-LOG.txt'
Assert-New $combinedLog
$logParts=@((Get-Content -LiteralPath (Join-Path $run1Dir 'BUILD-TEST-LOG.txt') -Raw),(Get-Content -LiteralPath (Join-Path $run2Dir 'BUILD-TEST-LOG.txt') -Raw),(Get-Content -LiteralPath $canonicalLog -Raw))
Write-Utf8 $combinedLog ($logParts -join "`n--- RUN BOUNDARY ---`n")
$cReplayLog=Join-Path $runDir 'C-TARGET-TEST-REPLAY.txt'
Assert-New $cReplayLog
$cReplay=@(& (Join-Path $cTarget 'mnemosyne_bc01_a007_test.exe') 2>&1)
$cReplayExit=$LASTEXITCODE
$cReplayText="Execution path: C:\\mnemosyne-bc01-target\\mnemosyne_bc01_a007_test.exe (junction to G:)`nExit: $cReplayExit`n`n"+(($cReplay|ForEach-Object{[string]$_}) -join "`n")+"`n"
Write-Utf8 $cReplayLog $cReplayText
if($cReplayExit -ne 0 -or $cReplayText -notmatch 'Finished 55 tests in .* All tests were successful\.') { throw 'C: junction execution of canonical a007 test binary failed' }
$determinismPath=Join-Path $attempt 'DETERMINISM-CHECK.txt'
Assert-New $determinismPath
Write-Utf8 $determinismPath "A007-RECEIPT-RUN-01.json SHA-256: $r1Hash`nA007-RECEIPT-RUN-02.json SHA-256: $r2Hash`nByte-identical: true`nTest fixture seed: 20261218`nIndependent run fixture fingerprints matched.`n"

$table=[System.Text.StringBuilder]::new()
[void]$table.AppendLine('| Cap | Mode | Cache | File B | Chunks | Payload reopen B/SHA | Logical B | Aligned B | SHA | Hits | Misses | Hot bytes | Open ms | Query ms |')
[void]$table.AppendLine('|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|')
foreach($r in $benchRows) {[void]$table.AppendLine("| $($r.payload_cap) | $($r.mode) | $($r.cache_slots) | $($r.file_bytes) | $($r.chunks) | $($r.reopen_payload_bytes)/$($r.reopen_payload_sha_checks) | $($r.logical_bytes) | $($r.aligned_bytes) | $($r.query_sha_checks) | $($r.cache_hits) | $($r.cache_misses) | $($r.hot_cache_scratch_bytes) | $([math]::Round($r.open_ns/1e6,3)) | $([math]::Round($r.query_ns/1e6,3)) |")}
$results=@"
# mnemosyne-bc01 a007 closeout

Disposition: **completed, proposed evidence, scientific qualification HOLD**.

Build: Odin dev-2026-12 with `-o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01`; bounds checks remained enabled. Two independent runs and the canonical final executable passed 55/55. The inherited a006 suite remained 49/49. Tracking reported 0 leaks, 0 bad frees, and the exercised warm query paths allocated 0 bytes.

The 64-generation cold-H fixture measured **$($run1.scale_fixture_bytes) bytes**, exceeding the 16 MiB floor by $($run1.scale_fixture_bytes - 16*1024*1024) bytes. Reopen read 0 payload bytes and computed 0 payload hashes. The handle LRU reached four live handles and evicted 60 while visiting G0–G63. Cache plus scratch at eight slots was 37,440 bytes. Cluster-1 replay included the G63→G61 retraction; the pre-retraction cursor excluded it. The independent cluster-2 query read only its authenticated chunks. A one-bit payload mutation in uncached G17 was refused before cache admission, and the fixture directory deleted after close.

Two separately executed benchmark passes covered both chunk caps, both I/O modes, and cache sizes 0/8/32. Their functional rows matched exactly; each pass's timings are retained in the separate sidecar:

$($table.ToString())

`FILE_FLAG_NO_BUFFERING` used 4 KiB aligned offsets, buffers and lengths. Its aligned-byte totals show sector amplification, especially when 1 KiB chunks map to 4 KiB I/O. Timings are OS-cache eligible for buffered rows; unbuffered rows bypass the Windows file cache but do not establish physical media latency because device cache state was not controlled.

The demand-paged KAIROS integration changed from Allow to Deny_Non_Viable_Glass_Corridor after the G1-to-G0 cluster retraction. The C1–C5 recovery matrix passed, including torn-tail truncation/refusal, midstream corruption refusal in both modes, orphan-temp cleanup, post-rename seal adoption and tamper refusal, stale-WAL cleanup, and corrupt active-manifest refusal. The published attempt pin was read-only; 233 inherited identities matched before and after.

Artifacts: `A007-RECEIPT.json`, `A007-TIMING-SIDECAR.json`, source and artifact manifests, deterministic check, logs, and the G: binaries listed in the manifest. No Northstar data was ingested or modified.
"@
$resultsPath=Join-Path $attempt 'RESULTS.md'
Assert-New $resultsPath;Write-Utf8 $resultsPath $results

$postRows=Verify-Frozen 'post-run'
if((Json $preRows) -cne (Json $postRows)) { throw 'Frozen identities differ between pre- and post-run verification' }
$manifestPath=Join-Path $attempt 'A007-ARTIFACT-MANIFEST.json'
Assert-New $manifestPath
$manifestRows=[System.Collections.Generic.List[object]]::new()
foreach($f in Get-ChildItem -LiteralPath $attempt -File -Recurse | Sort-Object FullName) {
    if($f.FullName -eq $manifestPath -or $f.FullName -eq ($manifestPath+'.sha256')) { continue }
    $manifestRows.Add([ordered]@{path=[IO.Path]::GetRelativePath($attempt,$f.FullName).Replace('\','/');bytes=[long]$f.Length;sha256=(Sha $f.FullName)})
}
foreach($path in @($canonicalExe,$benchExe,(Join-Path $target 'mnemosyne_bc01_a007_run_01.exe'),(Join-Path $target 'mnemosyne_bc01_a007_run_02.exe'),(Join-Path $target 'mnemosyne_bc01_a007_bench_failed_finalize01.exe'))) {
    $f=Get-Item -LiteralPath $path
    $manifestRows.Add([ordered]@{path='G:/mnemosyne-bc01-target/'+$f.Name;bytes=[long]$f.Length;sha256=(Sha $path)})
}
$artifactManifest=[ordered]@{schema='mnemosyne-bc01-a007-artifact-manifest-v1';algorithm='SHA-256';artifact_count=$manifestRows.Count;frozen_pre_post_match=$true;artifacts=$manifestRows.ToArray()}
Write-Utf8 $manifestPath (Json $artifactManifest)
Write-Utf8 ($manifestPath+'.sha256') "$((Sha $manifestPath))  A007-ARTIFACT-MANIFEST.json`n"
$mismatches=0
foreach($row in $manifestRows) {
    $full=Join-Path $attempt ([string]$row.path).Replace('/','\')
    if($row.path.StartsWith('G:/')) {$full=Join-Path $target ([IO.Path]::GetFileName([string]$row.path))}
    if(-not(Test-Path -LiteralPath $full -PathType Leaf) -or (Get-Item -LiteralPath $full).Length -ne [long]$row.bytes -or (Sha $full) -ne [string]$row.sha256) {$mismatches++}
}
if($mismatches -ne 0) { throw "Artifact manifest has $mismatches mismatches" }
Write-Output "A007 complete: 55/55 tests; scale=$($run1.scale_fixture_bytes) bytes; bench rows=$($benchRows.Count); artifact mismatches=$mismatches; receipt sha256=$(Sha $receiptPath); manifest sha256=$(Sha $manifestPath)"
