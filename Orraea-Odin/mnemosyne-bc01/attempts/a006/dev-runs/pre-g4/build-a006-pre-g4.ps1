param([string]$WorkspaceRoot='C:\code land\clean-rust')

$ErrorActionPreference='Stop'
$repo=(Resolve-Path -LiteralPath $WorkspaceRoot).Path
$pkg=Join-Path $repo 'Orraea-Odin\mnemosyne-bc01'
$attempt=Join-Path $pkg 'attempts\a006'
$target='G:\mnemosyne-bc01-target'
$cTarget='C:\mnemosyne-bc01-target'
$odin='C:\Tools\Odin\dev-2026-12\odin.exe'
$testFinal=Join-Path $target 'mnemosyne_bc01_a006_test.exe'
$benchFinal=Join-Path $target 'mnemosyne_bc01_a006_bench.exe'
$buildLog=Join-Path $attempt 'BUILD-TEST-LOG.txt'
$replayLog=Join-Path $attempt 'FINAL-TEST-REPLAY.txt'
$benchBuildLog=Join-Path $attempt 'BENCH-BUILD-LOG.txt'
$timingPath=Join-Path $attempt 'A006-TIMING-SIDECAR.json'

function Write-Utf8([string]$Path,[string]$Text){[IO.File]::WriteAllText($Path,$Text,[Text.UTF8Encoding]::new($false))}
function Assert-New([string]$Path){if(Test-Path -LiteralPath $Path){throw "Append-only output already exists: $Path"}}
function Sha([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}

foreach($path in @($odin,$target,$attempt)){if(-not(Test-Path -LiteralPath $path)){throw "Required A006 path missing: $path"}}
$junction=Get-Item -Force -LiteralPath $cTarget
if($junction.LinkType -ne 'Junction' -or (Resolve-Path -LiteralPath $junction.Target).Path -ne (Resolve-Path -LiteralPath $target).Path){throw 'C: test target is not the expected junction to G:'}
foreach($path in @($buildLog,$replayLog,$benchBuildLog,$timingPath)){Assert-New $path}
foreach($path in @($testFinal,$benchFinal)){Assert-New $path}

$preflightPath=Join-Path $attempt 'G0-PREFLIGHT.json'
$preflight=Get-Content -LiteralPath $preflightPath -Raw|ConvertFrom-Json
foreach($row in $preflight.frozen_sets){
    $path=([string]$row.path).Replace('/','\')
    if(-not(Test-Path -LiteralPath $path -PathType Leaf)){throw "Frozen artifact missing: $path"}
    $item=Get-Item -LiteralPath $path
    if($item.Length -ne [long]$row.bytes -or (Sha $path) -ne [string]$row.sha256){throw "Frozen artifact changed: $path"}
}

$collection="-collection:kitsune=$(Join-Path $repo 'Orraea-Odin\kitsune-fst\src')"
$testArgs=@('test',(Join-Path $pkg 'src'),"-out:$testFinal",'-keep-executable','-define:ODIN_TEST_RANDOM_SEED=20261218','-define:A006_TEST_RUN_ID=3','-define:ODIN_TEST_THREADS=1','-o:speed','-microarch:native','-vet','-vet-packages:mnemosyne_bc01',$collection)
$testLines=@(& $odin @testArgs 2>&1)
$testExit=$LASTEXITCODE
$testText="Compiler: $odin`nFlags: -o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01; bounds checks enabled`nOutput: $testFinal`n`n"+(($testLines|ForEach-Object{[string]$_}) -join "`n")+"`n"
Write-Utf8 $buildLog $testText
if($testExit -ne 0){throw "Final A006 test build/run failed ($testExit); see $buildLog"}

$benchArgs=@('build',(Join-Path $pkg 'bench\a006_bench.odin'),'-file',"-out:$benchFinal",'-o:speed','-microarch:native','-vet','-vet-packages:mnemosyne_bc01',$collection)
$benchLines=@(& $odin @benchArgs 2>&1)
$benchExit=$LASTEXITCODE
$benchText="Compiler: $odin`nFlags: -o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01; bounds checks enabled`nOutput: $benchFinal`n`n"+(($benchLines|ForEach-Object{[string]$_}) -join "`n")+"`n"
Write-Utf8 $benchBuildLog $benchText
if($benchExit -ne 0){throw "Final A006 bench build failed ($benchExit); see $benchBuildLog"}

$replayLines=@(& $testFinal 2>&1)
$replayExit=$LASTEXITCODE
Write-Utf8 $replayLog ((($replayLines|ForEach-Object{[string]$_}) -join "`n")+"`n")
if($replayExit -ne 0){throw "Final A006 replay failed ($replayExit); see $replayLog"}

$benchRows=[System.Collections.Generic.List[object]]::new()
for($i=0;$i -lt 5;$i++){
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $lines=@(& $benchFinal 2>&1)
    $exit=$LASTEXITCODE
    $watch.Stop()
    if($exit -ne 0){throw "A006 benchmark failed ($exit): $($lines -join ' ')"}
    $text=($lines|ForEach-Object{[string]$_}) -join ' '
    if($text -notmatch 'elapsed_ns\s+(\d+)'){throw "Benchmark output missing elapsed_ns: $text"}
    $benchRows.Add([ordered]@{inner_elapsed_ns=[long]$Matches[1];process_wall_ms=[math]::Round($watch.Elapsed.TotalMilliseconds,3);checksum=([regex]::Match($text,'checksum\s+(\d+)').Groups[1].Value)})
}
$timing=[ordered]@{
    schema='mnemosyne-bc01-a006-timing-v1'
    test_runs=@('run-01','run-02','run-03-final')
    test_run_01_wall_seconds=5.7448153
    test_run_02_wall_seconds=5.3401893
    final_test_exit_code=0
    benchmark='100000 directed ALT queries on N=1024 cycle, 16 landmarks'
    benchmark_runs=$benchRows.ToArray()
    timing_scope='local Odin process timings; OS-cache eligible; not NVMe cold-throughput claims'
}
Write-Utf8 $timingPath (($timing|ConvertTo-Json -Depth 6)+"`n")
Write-Output "A006 final test and bench built; all frozen G0 rows reverified; test replay passed; benchmark sidecar written."
