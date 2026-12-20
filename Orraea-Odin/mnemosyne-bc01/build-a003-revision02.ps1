param([string]$WorkspaceRoot = 'C:\code land\clean-rust')

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path $WorkspaceRoot).Path
$pkg = Join-Path $repo 'Orraea-Odin\mnemosyne-bc01'
$out = Join-Path $pkg 'attempts\a003\revision02'
$gTarget = 'G:\mnemosyne-bc01-target'
$cTarget = 'C:\mnemosyne-bc01-target'
$odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$a001ManifestPath = Join-Path $pkg 'attempts\a001\A001-ARTIFACT-MANIFEST.json'
$a002ManifestPath = Join-Path $pkg 'attempts\a002\A002-ARTIFACT-MANIFEST-REVISION-03.json'
$a002ReceiptPath = Join-Path $pkg 'attempts\a002\MNEM-BC01-A002-RECEIPT.json'
$a007ManifestPath = Join-Path $repo 'Orraea-Odin\cbwa-v2\CBWA-V2.5-A007-SOURCE-MANIFEST.json'
$a001Exe = Join-Path $gTarget 'mnemosyne_bc01_a001_test.exe'
$a002Exe = Join-Path $gTarget 'mnemosyne_bc01_a002_test.exe'
$r02TestExe = Join-Path $cTarget 'mnemosyne_bc01_a003_revision02_test.exe'
$r02BenchExe = Join-Path $gTarget 'mnemosyne_bc01_a003_revision02_bench.exe'
$r01Continuation = Join-Path $pkg 'attempts\a003\revision01-source\continuation.odin'
$r01SourceHash = 'fca3544a132e68de8b7d7e5d1318cccc182843d988e9b6c011d7328080ce1183'
$r01Receipt = Join-Path $pkg 'attempts\a003\MNEM-BC01-A003-RECEIPT.json'
$r01Manifest = Join-Path $pkg 'attempts\a003\A003-ARTIFACT-MANIFEST.json'

function Get-Sha([string]$Path) { return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }
function Resolve-PathRow([string]$Path) {
    if ($Path.StartsWith('G:/')) { return $Path -replace '^G:/', 'G:\' }
    if ($Path.StartsWith('C:/')) { return $Path -replace '/', '\' }
    return Join-Path $repo ($Path -replace '/', '\')
}
function Assert-Rows([object[]]$Rows, [string]$Label) {
    $result = [System.Collections.Generic.List[object]]::new()
    foreach ($row in $Rows) {
        $path = Resolve-PathRow ([string]$row.path)
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "$Label missing: $($row.path)" }
        $item = Get-Item -LiteralPath $path
        $sha = Get-Sha $path
        if ($item.Length -ne [long]$row.bytes -or $sha -ne [string]$row.sha256) { throw "$Label mismatch: $($row.path)" }
        $result.Add([ordered]@{ path = [string]$row.path; bytes = [long]$item.Length; sha256 = $sha })
    }
    return ,$result.ToArray()
}
function Assert-Frozen {
    $a007Hash = Get-Sha $a007ManifestPath
    if ($a007Hash -ne '25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d') { throw 'a007 source manifest changed' }
    $a007 = Get-Content -LiteralPath $a007ManifestPath -Raw | ConvertFrom-Json
    $a007Rows = @($a007.source_files) + @($a007.execution_log)
    $verifiedA007 = Assert-Rows $a007Rows 'a007 custody'

    $a001Hash = Get-Sha $a001ManifestPath
    if ($a001Hash -ne '66dc811c5a2d4a3a9507f30771d5053c5aeeb1741fb69d5fe131b7678bc5dc91') { throw 'a001 manifest changed' }
    $a001 = Get-Content -LiteralPath $a001ManifestPath -Raw | ConvertFrom-Json
    $verifiedA001 = Assert-Rows @($a001.artifacts) 'a001 custody'
    if ((Get-Sha $a001Exe) -ne 'ecc40858deaa93a8506d8a2f36d55f3b34e0e2646742de05cca7202ba9a3b31b') { throw 'a001 binary changed' }

    $a002Hash = Get-Sha $a002ManifestPath
    if ($a002Hash -ne '9a252b605227658ef8b4cc1b68c7c9031ac5fc17fae3fcd80b5285e1e5d0f1c8') { throw 'a002 revision 03 manifest changed' }
    $a002 = Get-Content -LiteralPath $a002ManifestPath -Raw | ConvertFrom-Json
    $verifiedA002 = Assert-Rows @($a002.artifacts) 'a002 custody'
    if ((Get-Sha $a002ReceiptPath) -ne 'aec04f6c474f252d75ccc4761390e711cf6bbfda057a8ab0e1a81c2755001335') { throw 'a002 receipt changed' }
    if ((Get-Sha $a002Exe) -ne '261df096611b41103cd1a1fd3d11099686e11a4f98032e250c3a39a4f2e8c659') { throw 'a002 binary changed' }
    $a002R = Get-Content -LiteralPath $a002ReceiptPath -Raw | ConvertFrom-Json
    $verifiedA009 = Assert-Rows @($a002R.custody.a009_inputs) 'a009 frozen inputs'

    if ((Get-Sha $r01Continuation) -ne $r01SourceHash) { throw 'revision-01 source snapshot hash mismatch' }
    if ((Get-Sha $r01Receipt) -ne '2ded0777b620211f2741865600987f0ecdfcdffa4d1627d95d3528e01fc4ad90') { throw 'revision-01 receipt changed' }
    $r01ManifestHash = Get-Sha $r01Manifest
    return [ordered]@{
        a007_manifest_sha256 = $a007Hash
        a007_verified_count = $verifiedA007.Count
        a001_manifest_sha256 = $a001Hash
        a001_verified_artifact_count = $verifiedA001.Count
        a001_binary_sha256 = Get-Sha $a001Exe
        a002_manifest_sha256 = $a002Hash
        a002_verified_artifact_count = $verifiedA002.Count
        a002_receipt_sha256 = Get-Sha $a002ReceiptPath
        a002_binary_sha256 = Get-Sha $a002Exe
        a009_verified_inputs = @($verifiedA009)
        a003_revision01_receipt_sha256 = Get-Sha $r01Receipt
        a003_revision01_artifact_manifest_sha256 = $r01ManifestHash
        a003_revision01_continuation_source_sha256 = Get-Sha $r01Continuation
    }
}
function New-Path([string]$Name) {
    $path = Join-Path $out $Name
    if (Test-Path -LiteralPath $path) { throw "Append-only output exists: $path" }
    return $path
}
function Write-Utf8([string]$Path, [string]$Text) {
    [IO.File]::WriteAllText($Path, $Text, [Text.UTF8Encoding]::new($false))
}

if (-not (Test-Path -LiteralPath $odin -PathType Leaf)) { throw 'Pinned Odin compiler missing' }
if (-not (Test-Path -LiteralPath $gTarget -PathType Container)) { throw 'G target missing' }
$junction = Get-Item -Force -LiteralPath $cTarget
if ($junction.LinkType -ne 'Junction' -or (Resolve-Path $junction.Target).Path -ne (Resolve-Path $gTarget).Path) {
    throw 'C test target is not the required junction to G'
}
New-Item -ItemType Directory -Force -Path $out | Out-Null
$paths = @{
    sourceManifest = New-Path 'A003-R02-SOURCE-MANIFEST.json'
    sourceSha = New-Path 'A003-R02-SOURCE-MANIFEST.json.sha256'
    receipt = New-Path 'A003-R02-RECEIPT.json'
    receiptSha = New-Path 'A003-R02-RECEIPT.json.sha256'
    artifactManifest = New-Path 'A003-R02-ARTIFACT-MANIFEST.json'
    artifactSha = New-Path 'A003-R02-ARTIFACT-MANIFEST.json.sha256'
    oldTestLog = New-Path 'A002-PINNED-TEST-LOG.txt'
    testLog = New-Path 'TEST-LOG.txt'
    buildLog = New-Path 'BENCH-BUILD-LOG.txt'
    run1 = New-Path 'FUNCTIONAL-RUN-001.txt'
    run2 = New-Path 'FUNCTIONAL-RUN-002.txt'
    deterministic = New-Path 'DETERMINISM-CHECK.txt'
    results = New-Path 'RESULTS.md'
}

$custodyBefore = Assert-Frozen
$odinCommon = @('-define:ODIN_TEST_RANDOM_SEED=20261218','-define:ODIN_TEST_THREADS=1','-o:speed','-microarch:native','-vet','-vet-packages:mnemosyne_bc01',"-collection:kitsune=$(Join-Path $repo 'Orraea-Odin\kitsune-fst\src')")
Push-Location $repo
try {
    $old = & $a002Exe 2>&1
    $oldExit = $LASTEXITCODE
    $oldText = (($old | ForEach-Object { [string]$_ }) -join "`n") + "`n"
    Write-Utf8 $paths.oldTestLog $oldText
    if ($oldExit -ne 0 -or $oldText -notmatch 'Finished 13 tests.*All tests were successful') { throw 'Pinned a002 13-test regression failed' }

    $testArgs = @('test',(Join-Path $pkg 'src'),"-out:$r02TestExe",'-keep-executable') + $odinCommon
    $testOut = & $odin @testArgs 2>&1
    $testExit = $LASTEXITCODE
    $testText = (($testOut | ForEach-Object { [string]$_ }) -join "`n") + "`n"
    Write-Utf8 $paths.testLog $testText
    if ($testExit -ne 0 -or $testText -notmatch 'Finished 18 tests.*All tests were successful') { throw 'Current 18-test source suite failed' }

    $benchArgs = @('build',(Join-Path $pkg 'bench\a003_revision02_main.odin'),'-file',"-out:$r02BenchExe",'-keep-executable','-o:speed','-microarch:native','-vet','-vet-packages:mnemosyne_bc01',"-collection:kitsune=$(Join-Path $repo 'Orraea-Odin\kitsune-fst\src')")
    $buildOut = & $odin @benchArgs 2>&1
    $buildExit = $LASTEXITCODE
    $buildText = (($buildOut | ForEach-Object { [string]$_ }) -join "`n") + "`n"
    Write-Utf8 $paths.buildLog $buildText
    if ($buildExit -ne 0) { throw 'Revision-02 functional runner build failed' }

    $run1 = & $r02BenchExe 2>&1
    $run1Exit = $LASTEXITCODE
    $run1Text = (($run1 | ForEach-Object { [string]$_ }) -join "`n") + "`n"
    Write-Utf8 $paths.run1 $run1Text
    $run2 = & $r02BenchExe 2>&1
    $run2Exit = $LASTEXITCODE
    $run2Text = (($run2 | ForEach-Object { [string]$_ }) -join "`n") + "`n"
    Write-Utf8 $paths.run2 $run2Text
    if ($run1Exit -ne 0 -or $run2Exit -ne 0 -or $run1Text -cne $run2Text) { throw 'Revision-02 runner failed or was nondeterministic' }
    if ($run1Text -notmatch 'selective_suffix_prediction=15/32' -or $run1Text -notmatch 'cold_replay_parity=true' -or $run1Text -notmatch 'viability_flipped=true') {
        throw 'Revision-02 runner did not reproduce the locked selective-suffix control'
    }
    Write-Utf8 $paths.deterministic "two revision-02 outputs are byte-identical`n"
} finally {
    Pop-Location
}

$custodyAfter = Assert-Frozen
if ((ConvertTo-Json -InputObject $custodyBefore -Depth 12 -Compress) -cne (ConvertTo-Json -InputObject $custodyAfter -Depth 12 -Compress)) {
    throw 'Frozen inputs changed during revision-02 verification'
}

$sourceRows = [System.Collections.Generic.List[object]]::new()
Get-ChildItem -LiteralPath $pkg -Recurse -File -Filter '*.odin' | Sort-Object FullName | ForEach-Object {
    $relative = $_.FullName.Substring($repo.Length+1).Replace('\','/')
    $sourceRows.Add([ordered]@{ path = $relative; bytes = [long]$_.Length; sha256 = Get-Sha $_.FullName })
}
foreach ($source in @((Join-Path $pkg 'build-a003.ps1'),(Join-Path $pkg 'build-a003-revision02.ps1'))) {
    $item=Get-Item -LiteralPath $source
    $relative=$item.FullName.Substring($repo.Length+1).Replace('\','/')
    $sourceRows.Add([ordered]@{path=$relative;bytes=[long]$item.Length;sha256=Get-Sha $source})
}
$sourceManifest=[ordered]@{schema='mnemosyne-bc01-a003-r02-source-manifest-v1';attempt='mnemosyne-bc01-a003';revision=2;source_files=@($sourceRows)}
$sourceJson=(ConvertTo-Json -InputObject $sourceManifest -Depth 14 -Compress)+"`n"
Write-Utf8 $paths.sourceManifest $sourceJson
$sourceHash=Get-Sha $paths.sourceManifest
Write-Utf8 $paths.sourceSha "$sourceHash  A003-R02-SOURCE-MANIFEST.json`n"

$r01Hash=Get-Sha $r01Receipt
$r01ManifestHash=Get-Sha $r01Manifest
$receipt=[ordered]@{
    schema='mnemosyne-bc01-a003-revision02-receipt-v1'
    campaign='ginger-kitsune-odin-lab-v01'
    attempt='mnemosyne-bc01-a003'
    revision=2
    authority='proposed'
    status='completed'
    scientific_qualification='HOLD'
    review_kind='single-agent engineering verification'
    supersedes='a003 revision-01 interpretation only for explicit Rat128 selective-suffix implementation and parity'
    revision01_receipt_sha256=$r01Hash
    revision01_artifact_manifest_sha256=$r01ManifestHash
    revision01_source_snapshot_sha256=$r01SourceHash
    inherited_tests=[ordered]@{a002_pinned=13;current_source=18;all_passed=$true}
    selective_suffix=[ordered]@{history=@(0,1);retracted_index=1;selective_prediction='15/32';cold_replay_parity=$true;viability_before='15/28';viability_after='15/32';threshold='1/2'}
    functional_output_byte_identical=$true
    source_manifest_sha256=$sourceHash
    binaries=[ordered]@{
        tests=[ordered]@{path='G:/mnemosyne-bc01-target/mnemosyne_bc01_a003_revision02_test.exe';bytes=(Get-Item -LiteralPath $r02TestExe).Length;sha256=(Get-Sha $r02TestExe)}
        runner=[ordered]@{path='G:/mnemosyne-bc01-target/mnemosyne_bc01_a003_revision02_bench.exe';bytes=(Get-Item -LiteralPath $r02BenchExe).Length;sha256=(Get-Sha $r02BenchExe)}
    }
    custody=$custodyAfter
    interpretation='Finite exact-rational selective replay control and integration evidence; not a general safety proof or scientific qualification.'
}
$receiptJson=(ConvertTo-Json -InputObject $receipt -Depth 16 -Compress)+"`n"
Write-Utf8 $paths.receipt $receiptJson
$receiptHash=Get-Sha $paths.receipt
Write-Utf8 $paths.receiptSha "$receiptHash  A003-R02-RECEIPT.json`n"

$results=@(
    '# MNEMOSYNE BC-01 a003 revision 02',
    '',
    '**Disposition:** completed addendum to the sealed a003 gate; proposed / `HOLD`.',
    '',
    'This append-only revision makes the Rat128 retraction operation literal: it retains the prefix before the retracted event, replays from that suffix boundary with the target observation omitted, and compares the result against a cold full-history replay.',
    '',
    '- History: `[0, 1]`; retract index `1`.',
    '- Selective suffix forecast: `15/32`; cold replay parity: `true`.',
    '- Viability crosses `1/2` from `15/28` before retraction to `15/32` after it.',
    '- Pinned a002 executable: 13/13 tests. Current source suite: 18/18 tests. The revision-02 functional output matched byte-for-byte across two runs.',
    '- Frozen a001/a002/a007/a009 custody was verified before and after.',
    '',
    "Revision-01 receipt SHA-256: $r01Hash",
    "Revision-02 receipt SHA-256: $receiptHash",
    "Revision-02 source manifest SHA-256: $sourceHash",
    '',
    'This only closes the finite two-event control and does not establish general selective retraction complexity or a general continuation-space safety claim.'
) -join "`n"
Write-Utf8 $paths.results ($results+"`n")

$inventory=[System.Collections.Generic.List[object]]::new()
$fileList=[System.Collections.Generic.List[string]]::new()
foreach ($file in Get-ChildItem -LiteralPath $pkg -Recurse -File) {
    if ($file.FullName -eq $paths.artifactManifest -or $file.FullName -eq $paths.artifactSha) { continue }
    $fileList.Add($file.FullName)
}
$fileList.Add($r02TestExe); $fileList.Add($r02BenchExe)
foreach ($full in ($fileList | Sort-Object -Unique)) {
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
    $item=Get-Item -LiteralPath $full
    if ($full.StartsWith($repo,[StringComparison]::OrdinalIgnoreCase)) { $path=$full.Substring($repo.Length+1).Replace('\','/') }
    else { $path='G:/'+$full.Substring(3).Replace('\','/') }
    $inventory.Add([ordered]@{path=$path;bytes=[long]$item.Length;sha256=Get-Sha $full})
}
$manifest=[ordered]@{schema='mnemosyne-bc01-a003-r02-artifact-manifest-v1';attempt='mnemosyne-bc01-a003';revision=2;authority='proposed';scientific_qualification='HOLD';self_hash_excluded=$true;artifacts=@($inventory)}
$manifestJson=(ConvertTo-Json -InputObject $manifest -Depth 18 -Compress)+"`n"
Write-Utf8 $paths.artifactManifest $manifestJson
$manifestHash=Get-Sha $paths.artifactManifest
Write-Utf8 $paths.artifactSha "$manifestHash  A003-R02-ARTIFACT-MANIFEST.json`n"

Write-Output 'revision-02 inherited test baseline: 13/13'
Write-Output 'revision-02 current source suite: 18/18'
Write-Output 'selective Rat128 suffix replay: 15/32, cold parity true'
Write-Output "revision-02 receipt SHA-256: $receiptHash"
Write-Output "revision-02 artifact manifest SHA-256: $manifestHash"
