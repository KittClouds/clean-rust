$ErrorActionPreference = 'Stop'

$packageDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = (Resolve-Path (Join-Path $packageDir '..\..')).Path
$odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$targetDir = 'G:\looking-glass-db-a007-target'
$linkedDir = 'C:\looking-glass-db-a007-test'
$h0OutputDir = $null
$orraeaOdin = Join-Path $repoRoot 'Orraea-Odin'
$sourceBaselinePath = Join-Path $packageDir 'compat\dependency-source-baseline.json'
$sourceBaselineShaExpected = '577541219d2f35fcb0335a2f36e375d40cc6d5572cfe24981ea3bfe3e224e740'
$lockPath = Join-Path $orraeaOdin 'mnemosyne-bc01\custody\STAGE2-FROZEN-LOCK-V01.json'
$lockShaExpected = 'b2750cd360ab3041a5d4f0bbaf64f23a4ec488f782fe23d86e5dcada5e20e470'
$h0Manifest = 'C:\orbital-space-target\real-dev-crucible\REAL-DEV-CRUCIBLE-MANIFEST.json'
$h0ManifestSha = '28d12207709f23c9a7c8fa4c200f1abe5111801dc447e65f492ae3a3ea2f15c5'
$crystal = 'C:\bionic-jina-target\jina-v5-c6b-q8v.bjin01'
$crystalSha = 'f2588a824fcec13236cc66bd883842befc173e898866a9e5dc0ae07861a8ab72'
$priorReceipts = [ordered]@{
	a002 = @{ path = 'G:\looking-glass-db-a002-target\LOOKING-GLASS-DB-A002-RECEIPT.json'; sha = '50aac7fda23592a41b12445bec7a391b40ff722718a1d582a40871096c3d992d' }
	a003 = @{ path = 'G:\looking-glass-db-a003-target\LOOKING-GLASS-DB-A003-RECEIPT.json'; sha = 'f6837f6bfc115f41aa85830da40b8cff310be7cf559f25a1ad9a8ad650810856' }
	a004 = @{ path = 'G:\looking-glass-db-a004-target\LOOKING-GLASS-DB-A004-RECEIPT.json'; sha = 'ca90097c29534bdd13034e1e2797d777e9c38c17254f0d631303227bdaeaea5d' }
	a005 = @{ path = 'G:\looking-glass-db-a005-target\LOOKING-GLASS-DB-A005-RECEIPT.json'; sha = 'ee5f10412fbd50c11d86839bd113343c3abfef705acc563fdf1a44b09d12d97e' }
	a006 = @{ path = 'G:\looking-glass-db-a006-target\LOOKING-GLASS-DB-A006-RECEIPT.json'; sha = '9de2df5223515564c3ea5de2c5720d27537332287169d6f608e634b22e588478' }
}
$attempt01FailurePath = 'G:\looking-glass-db-a006-target\A006-ATTEMPT-01-FAILURE.json'
$attempt01FailureSha = 'a97f8535f2e064948cf365df3df2c89b5d5807583be8ec51d0efa86c5965822d'
$a007Attempt01FailurePath = Join-Path $targetDir 'A007-ATTEMPT-01-FAILURE.json'
$baseReceiptPath = Join-Path $targetDir 'LOOKING-GLASS-DB-A007-RECEIPT.json'
$baseReceiptSidecarPath = "$baseReceiptPath.sha256"
$receiptVersion = 1
do {
	$receiptLeaf = if ($receiptVersion -eq 1) { 'LOOKING-GLASS-DB-A007-RECEIPT.json' } else { 'LOOKING-GLASS-DB-A007-RECEIPT-V{0:d2}.json' -f $receiptVersion }
	$receiptPath = Join-Path $targetDir $receiptLeaf
	$receiptSidecarPath = "$receiptPath.sha256"
	if (-not (Test-Path -LiteralPath $receiptPath) -and -not (Test-Path -LiteralPath $receiptSidecarPath)) { break }
	$receiptVersion++
} while ($true)
$clock = [System.Diagnostics.Stopwatch]::StartNew()

function Get-Sha256([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }
function Assert-ExactFile([string]$Path, [long]$Bytes, [string]$Sha256, [string]$Label) {
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "$Label is missing: $Path" }
	$item = Get-Item -LiteralPath $Path
	$hash = Get-Sha256 $Path
	if (($Bytes -ge 0 -and $item.Length -ne $Bytes) -or $hash -ne $Sha256) { throw "$Label differs from its pinned size or SHA-256: $Path" }
	[ordered]@{ exists = $true; path = $Path; bytes = $item.Length; sha256 = $hash }
}
function Get-Marker([string]$Path) {
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return [ordered]@{ exists = $false; bytes = 0; sha256 = $null } }
	$item = Get-Item -LiteralPath $Path
	[ordered]@{ exists = $true; bytes = $item.Length; sha256 = Get-Sha256 $Path }
}
function Assert-Unchanged($Before, [string]$Path, [string]$Label) {
	$after = Get-Marker $Path
	if ($Before.exists -ne $after.exists -or ($Before.exists -and ($Before.bytes -ne $after.bytes -or $Before.sha256 -ne $after.sha256))) { throw "$Label changed during A007: $Path" }
}
function Get-BionicJinaSourceSnapshot {
	$root = Join-Path $orraeaOdin 'bionic-jina\src'
	@(Get-ChildItem -LiteralPath $root -Recurse -File -Filter '*.odin' | Sort-Object FullName | ForEach-Object {
		[ordered]@{ path = $_.FullName.Substring($repoRoot.Length + 1).Replace('\','/'); bytes = $_.Length; sha256 = Get-Sha256 $_.FullName }
	})
}
function Get-PeStackReserve([string]$Path) {
	$bytes = [System.IO.File]::ReadAllBytes($Path)
	$peOffset = [BitConverter]::ToInt32($bytes, 0x3c)
	if ([BitConverter]::ToUInt32($bytes, $peOffset) -ne 0x00004550) { throw "Invalid PE signature: $Path" }
	$optionalOffset = $peOffset + 24
	$magic = [BitConverter]::ToUInt16($bytes, $optionalOffset)
	if ($magic -eq 0x20b) { return [BitConverter]::ToUInt64($bytes, $optionalOffset + 72) }
	if ($magic -eq 0x10b) { return [BitConverter]::ToUInt32($bytes, $optionalOffset + 72) }
	throw "Unsupported PE optional header: $Path"
}
function Invoke-Captured([string]$Exe, [string[]]$Arguments) {
	$psi = [System.Diagnostics.ProcessStartInfo]::new()
	$psi.FileName = $Exe
	foreach ($arg in $Arguments) { [void]$psi.ArgumentList.Add($arg) }
	$psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
	$psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
	$process = [System.Diagnostics.Process]::new(); $process.StartInfo = $psi
	if (-not $process.Start()) { throw "Could not start $Exe" }
	$stdout = $process.StandardOutput.ReadToEnd(); $stderr = $process.StandardError.ReadToEnd(); $process.WaitForExit()
	[pscustomobject]@{ exit_code = $process.ExitCode; stdout = $stdout; stderr = $stderr }
}
function Assert-ConsumerPins($Baseline) {
	if ((Get-Sha256 $lockPath) -ne $lockShaExpected) { throw 'Stage 2 frozen consumer lock differs from its pin.' }
	$lockSidecar = (Get-Content -LiteralPath "$lockPath.sha256" -Raw).Trim()
	if ($lockSidecar -ne "$lockShaExpected  STAGE2-FROZEN-LOCK-V01.json") { throw 'Stage 2 frozen consumer lock sidecar differs from its pin.' }
	$lock = Get-Content -LiteralPath $lockPath -Raw | ConvertFrom-Json
	$pinned = [System.Collections.Generic.List[object]]::new()
	foreach ($groupName in @('cbwa_v2_a007','mnemosyne_stage2a_a002_revision02','mnemosyne_stage2b_a003_revision02')) {
		$group = $lock.frozen_inputs.$groupName
		if ($null -eq $group -or $group.files.Count -ne $group.count) { throw "Pinned lock group is incomplete: $groupName" }
		foreach ($file in $group.files) { $pinned.Add($file) }
	}
	if ($pinned.Count -ne 68 -or $lock.frozen_inputs.verified_input_count -ne 68) { throw "Expected 68 frozen input pins, got $($pinned.Count)." }
	foreach ($entry in $pinned) {
		if ($entry.path -match '(?i)H1|eval_final_reserved') { throw 'Pinned input metadata contains a forbidden path; stopped before opening it.' }
		$normalized = $entry.path.Replace('/','\')
		if ([System.IO.Path]::IsPathRooted($normalized)) {
			$source = [System.IO.Path]::GetFullPath($normalized)
			$allowed = $source.StartsWith('G:\cbwa-v2-target\',[System.StringComparison]::OrdinalIgnoreCase) -or $source.StartsWith('G:\mnemosyne-bc01-target\',[System.StringComparison]::OrdinalIgnoreCase)
			if (-not $allowed) { throw "Frozen input escaped pinned roots: $($entry.path)" }
		} else {
			$source = [System.IO.Path]::GetFullPath((Join-Path $repoRoot $normalized))
			if (-not $source.StartsWith($repoRoot.TrimEnd('\')+'\',[System.StringComparison]::OrdinalIgnoreCase)) { throw 'Frozen input escaped repository.' }
		}
		if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Pinned frozen input is missing: $($entry.path)" }
		$item = Get-Item -LiteralPath $source
		if ($item.Length -ne $entry.bytes -or (Get-Sha256 $source) -ne $entry.sha256) { throw "Pinned frozen input changed: $($entry.path)" }
	}
	if ((Get-Sha256 $sourceBaselinePath) -ne $sourceBaselineShaExpected -or $Baseline.Count -ne 70) { throw 'Dependency source baseline is not the pinned 70-entry set.' }
	$mismatches = [System.Collections.Generic.List[string]]::new()
	foreach ($entry in $Baseline) {
		$source = [System.IO.Path]::GetFullPath((Join-Path $repoRoot $entry.path))
		if (-not $source.StartsWith($repoRoot.TrimEnd('\')+'\',[System.StringComparison]::OrdinalIgnoreCase)) { $mismatches.Add("outside:$($entry.path)"); continue }
		if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { $mismatches.Add("missing:$($entry.path)"); continue }
		$item = Get-Item -LiteralPath $source
		if ($item.Length -ne $entry.bytes -or (Get-Sha256 $source) -ne $entry.sha256) { $mismatches.Add("changed:$($entry.path)") }
	}
	if ($mismatches.Count -ne 0) { throw "Dependency pin check failed: $($mismatches -join ',')." }
}

$required = @($odin,$sourceBaselinePath,$lockPath,"$lockPath.sha256",$h0Manifest,$crystal,$attempt01FailurePath)
foreach ($name in $priorReceipts.Keys) { $required += $priorReceipts[$name].path }
foreach ($path in $required) { if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Required pinned input is missing: $path" } }
if ((Test-Path -LiteralPath $receiptPath) -or (Test-Path -LiteralPath $receiptSidecarPath)) { throw "Refusing to overwrite an existing A007 receipt: $receiptPath" }
New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
New-Item -ItemType Directory -Path $linkedDir -Force | Out-Null

$baseline = Get-Content -LiteralPath $sourceBaselinePath -Raw | ConvertFrom-Json
Assert-ConsumerPins $baseline
$priorA007Receipt = Get-Marker $baseReceiptPath
$priorA007ReceiptSidecar = Get-Marker $baseReceiptSidecarPath
$attempt01Failure = Assert-ExactFile $attempt01FailurePath -1 $attempt01FailureSha 'preserved A006 stack-overflow attempt'
$a007Attempt01Failure = Get-Marker $a007Attempt01FailurePath
$prior = [ordered]@{}
foreach ($name in $priorReceipts.Keys) { $prior[$name] = Assert-ExactFile $priorReceipts[$name].path -1 $priorReceipts[$name].sha $name }
$priorSidecars = [ordered]@{}
foreach ($name in $priorReceipts.Keys) {
	$sidecarPath = "$($priorReceipts[$name].path).sha256"
	if (-not (Test-Path -LiteralPath $sidecarPath -PathType Leaf)) { throw "$name sidecar missing." }
	$priorSidecars[$name] = Get-Marker $sidecarPath
}
$jinaSourceBefore = Get-BionicJinaSourceSnapshot
$inputPins = @(
	[ordered]@{ path = $h0Manifest; bytes = 14895; sha256 = $h0ManifestSha; label = 'H0 manifest' }
	[ordered]@{ path = 'C:\code land\clean-rust\experiments\orbital-greenfield-01\data\h0_scale_gemma300_q4.meta.json'; bytes = 5282863; sha256 = 'c044e407d8ddbbdb9f1291bf424c44955993a07b11aee816c2ab398e0cb3cb96'; label = 'Gemma H0 metadata' }
	[ordered]@{ path = 'C:\code land\clean-rust\experiments\orbital-greenfield-01\data\h0_scale_gemma300_q4.spans.f32.bin'; bytes = 15482880; sha256 = '0509428a5fc6d4330c888422c78c3bbf7532d5cdc5cd59e887c0b3b36f987a79'; label = 'Gemma H0 span vectors' }
	[ordered]@{ path = 'C:\code land\clean-rust\experiments\orbital-greenfield-01\data\h0_scale_gemma300_q4.queries.f32.bin'; bytes = 86016; sha256 = '6dd674c6cf10db37546397aa14402332c4bd46b0de71b74524140e64cd69bd3a'; label = 'Gemma H0 query vectors' }
	[ordered]@{ path = 'C:\code land\clean-rust\experiments\orbital-greenfield-01\data\h0_scale_jina_v5_nano_q4f16.meta.json'; bytes = 5282870; sha256 = '58a92f66e2f9cc218988aad4a7abd404e3245b0f00d0c47b2137a0a628d1a898'; label = 'Frozen Jina H0 metadata' }
	[ordered]@{ path = 'C:\code land\clean-rust\experiments\orbital-greenfield-01\data\h0_scale_jina_v5_nano_q4f16.spans.f32.bin'; bytes = 15482880; sha256 = 'b963d73a8a2ef23708ae06aa27f36b880a438a09f48fea6ff47ee220c675c6f6'; label = 'Frozen Jina H0 span vectors' }
	[ordered]@{ path = 'C:\code land\clean-rust\experiments\orbital-greenfield-01\data\h0_scale_jina_v5_nano_q4f16.queries.f32.bin'; bytes = 86016; sha256 = '01a628dbcf9475b698ed47c5b46a471f490cea65da17ea78038cc2cfefb63e50'; label = 'Frozen Jina H0 query vectors' }
	[ordered]@{ path = $crystal; bytes = 162574080; sha256 = $crystalSha; label = 'Bionic-Jina Q8V crystal' }
)
$inputMarkers = foreach ($pin in $inputPins) { Assert-ExactFile $pin.path $pin.bytes $pin.sha256 $pin.label }

$replace = [ordered]@{}
$mnemSrc = Join-Path $orraeaOdin 'mnemosyne-bc01\src'
foreach ($name in @('a009_replay.odin','cold_h_reader_test.odin','cold_h_wire_test.odin','quotients.odin','a003_test.odin','a005_fiber_test.odin','fiber_space.odin')) { $replace[(Join-Path $mnemSrc $name)] = '' }
$replace[(Join-Path $mnemSrc 'continuation.odin')] = Join-Path $packageDir 'compat\mnemosyne-continuation.odin'
$replace[(Join-Path $mnemSrc 'hmm_interval.odin')] = Join-Path $packageDir 'compat\hmm_interval.consumer-compat.odin'
$cbwa = Join-Path $orraeaOdin 'cbwa-v2\src'
foreach ($name in @('induction_bridge_test.odin','cbwa_v25_test.odin','cbwa_v24_test.odin','cbwa_v23_test.odin','cbwa_v22_test.odin','cbwa_test.odin')) { $replace[(Join-Path $cbwa $name)] = '' }
$replace[(Join-Path $orraeaOdin 'bionic-quant\src\bionic_quant_test.odin')] = ''
$replace[(Join-Path $orraeaOdin 'pharos-substrate\src\substrate_test.odin')] = ''
$overlayPath = Join-Path $targetDir 'odin-overlay-a007.json'
[System.IO.File]::WriteAllText($overlayPath,(ConvertTo-Json -InputObject ([ordered]@{ Replace = $replace }) -Depth 6),[System.Text.UTF8Encoding]::new($false))
$common = @("-collection:kitsune=$(Join-Path $orraeaOdin 'kitsune-fst\src')","-overlay:$overlayPath",'-o:speed','-microarch:native','-vet','-vet-packages:looking_glass_db')
$hygienePattern = '(?i)\bmmap\b|MapViewOfFile|BM25|\b(?:os\.exec|exec_command|createprocessw?|process\.start)\s*\('
$hygiene = @(Get-ChildItem -LiteralPath $packageDir -Recurse -File -Filter '*.odin' | Select-String -Pattern $hygienePattern)
if ($hygiene.Count -gt 0) { throw "A007 static hygiene matches found: $($hygiene.Path -join ',')." }
if (@(Get-ChildItem -LiteralPath $packageDir -Recurse -File -Filter '*.py').Count -ne 0) { throw 'Temporary Python files remain in the package.' }

$testExe = Join-Path $targetDir 'looking-glass-db-a007-tests.exe'
$testLog = Join-Path $targetDir 'looking-glass-db-a007-tests.log'
$testOutput = @(& $odin test (Join-Path $packageDir 'src') "-out:$testExe" @common '-keep-executable' 2>&1)
$testExit = $LASTEXITCODE
$testText = [string]::Join([Environment]::NewLine,[string[]]@($testOutput | ForEach-Object { [string]$_ }))
[System.IO.File]::WriteAllText($testLog,$testText+[Environment]::NewLine,[System.Text.UTF8Encoding]::new($false))
$testText
$sizeLine = [regex]::Match($testText,'A007 current sizes bytes:\s*(?<sizes>[^\r\n]+)')
if (-not $sizeLine.Success) { throw 'A007 stack-size diagnostics were not emitted by the test suite.' }
$stackSizes = [ordered]@{}
foreach ($sizeMatch in [regex]::Matches($sizeLine.Groups['sizes'].Value,'(?<name>[A-Za-z0-9_]+)=(?<bytes>[0-9]+)')) { $stackSizes[$sizeMatch.Groups['name'].Value] = [int]$sizeMatch.Groups['bytes'].Value }
if ($stackSizes.Count -ne 11) { throw "Expected 11 stack structure measurements, got $($stackSizes.Count)." }
$memoryLine = [regex]::Match($testText,'A007 memory gate bytes:\s*(?<metrics>[^\r\n]+)')
if (-not $memoryLine.Success) { throw 'A007 allocator gate measurements were not emitted by the test suite.' }
$memoryGate = [ordered]@{}
foreach ($metric in [regex]::Matches($memoryLine.Groups['metrics'].Value,'(?<name>[A-Za-z0-9_]+)=(?<value>[0-9]+)')) { $memoryGate[$metric.Groups['name'].Value] = [uint64]$metric.Groups['value'].Value }
if ($memoryGate.Count -ne 13) { throw "Expected 13 allocator gate metrics, got $($memoryGate.Count)." }
$memoryRatio = [double]$memoryGate.peak / [math]::Max(1.0,[double]$memoryGate.steady)
if ($memoryGate.edits -ne 100 -or $memoryGate.queries -ne 1000 -or $memoryGate.warm_allocations -ne 0 -or $memoryGate.edit_errors -ne 0 -or $memoryGate.query_errors -ne 0 -or $memoryGate.denied -ne 0 -or $memoryGate.bad_frees -ne 0 -or $memoryGate.live_after_cleanup -ne 0 -or $memoryGate.peak -gt $memoryGate.allocator_cap -or $memoryGate.lru_peak -gt $memoryGate.lru_cap -or $memoryRatio -gt 1.05) { throw 'A007 allocator gate measurements violate the 100-edit/1,000-warm-read acceptance conditions.' }
$newTestCount = @(Select-String -LiteralPath (Join-Path $packageDir 'src\a007_stack_audit_test.odin') -Pattern '^\s*@\(test\)').Count
if ($testExit -ne 0 -or $testText -notmatch '(?s)Finished 35 tests.*All tests were successful' -or $newTestCount -lt 8) { throw "A007 test gate failed (exit $testExit; A007 tests $newTestCount)." }
if ($testText -match '(?i)(memory leak|leaks? detected|leaks?: [1-9]|bad frees?: [1-9])') { throw 'Odin test runner reported a leak or bad free.' }
$testStackReserve = Get-PeStackReserve $testExe
if ($testStackReserve -ne 1048576) { throw "Test executable does not use the default 1 MiB stack reserve: $testStackReserve" }

$cliExe = Join-Path $targetDir 'looking-glass-db-a007-cli.exe'
& $odin build (Join-Path $packageDir 'cli-a007') "-out:$cliExe" @common
if ($LASTEXITCODE -ne 0) { throw "A007 CLI build failed (exit $LASTEXITCODE)." }
$cliStackReserve = Get-PeStackReserve $cliExe
if ($cliStackReserve -ne 1048576) { throw "CLI executable does not use the default 1 MiB stack reserve: $cliStackReserve" }
$attemptNumber = 1
do {
	$leaf = if ($attemptNumber -eq 1) { 'a007-h0' } else { 'a007-h0-attempt{0:d2}' -f $attemptNumber }
	$h0OutputDir = Join-Path $targetDir $leaf
	$attemptNumber++
} while (Test-Path -LiteralPath $h0OutputDir)
New-Item -ItemType Directory -Path $h0OutputDir | Out-Null
$run = Invoke-Captured $cliExe @('--output-dir',$h0OutputDir)
[System.IO.File]::WriteAllText((Join-Path $targetDir 'looking-glass-db-a007-run.log'),$run.stdout+$run.stderr,[System.Text.UTF8Encoding]::new($false))
if ($run.exit_code -ne 0 -or $run.stderr.Length -ne 0) { throw "A007 full H0 run failed: $($run.stderr)" }
$core = $run.stdout | ConvertFrom-Json
if ($core.schema -ne 'looking-glass-db-a007-receipt-v1' -or $core.attempt -ne 'looking-glass-db-a007' -or $core.status -ne 'completed' -or
	$core.authority -ne 'proposed' -or $core.scientific_qualification -ne 'HOLD' -or $core.custom_stack_reserve_used -ne $false -or
	$core.h0.spans -ne 5040 -or $core.h0.queries -ne 28 -or $core.h0.judged_queries -ne 24 -or $core.h0.abstention_probes -ne 4 -or
	$core.h0.graph_nodes -lt 5040 -or $core.h0.crosswalk_entries -ne 15120 -or $core.h0.a005_queries_ok -ne 28 -or
	$core.h0.device -notin @('cuda_sm86','cpu_avx2') -or $core.persistence.bindings -ne 5040 -or $core.persistence.unique_contents -le 0 -or
	$core.persistence.unique_vector_rows -ne $core.persistence.unique_contents -or $core.persistence.crosswalk_rows -ne 15120 -or
	$core.persistence.cold_bytes -le 0 -or $core.persistence.cold_chunks -le 0 -or $core.persistence.wal_frames_compacted -ne 1 -or
	$core.persistence.wal_next_sequence -ne 1 -or $core.persistence.warm_reopen_bitwise_parity -ne $true -or $core.persistence.warm_reopen_sections -ne 7 -or
	$core.persistence.warm_reopen_bytes -ne $core.persistence.snapshot_payload_bytes -or $core.persistence.all_duplicate_vectors_identical -ne $true -or $core.persistence.no_hot_text_after_return -ne $true) {
	throw 'A007 H0 full-run or persistent-store assertions failed.'
}

$linkedExe = Join-Path $linkedDir 'looking-glass-db-a007-cli.exe'
Copy-Item -LiteralPath $cliExe -Destination $linkedExe -Force
if ((Get-Sha256 $cliExe) -ne (Get-Sha256 $linkedExe)) { throw 'G: and C: linked binaries differ.' }
$smoke = Invoke-Captured $linkedExe @('--smoke-a007','--output-dir',$h0OutputDir)
if ($smoke.exit_code -ne 0 -or $smoke.stderr.Length -ne 0 -or $smoke.stdout -notmatch '"status":"ok"') { throw "C: linked persisted-store smoke failed: $($smoke.stderr)$($smoke.stdout)" }

Assert-ConsumerPins $baseline
$jinaSourceAfter = Get-BionicJinaSourceSnapshot
if ((ConvertTo-Json -InputObject $jinaSourceBefore -Depth 5 -Compress) -cne (ConvertTo-Json -InputObject $jinaSourceAfter -Depth 5 -Compress)) { throw 'bionic-jina source changed during A007.' }
foreach ($pin in $inputPins) { [void](Assert-ExactFile $pin.path $pin.bytes $pin.sha256 $pin.label) }
foreach ($name in $priorReceipts.Keys) {
	Assert-Unchanged $prior[$name] $priorReceipts[$name].path "$name receipt"
	Assert-Unchanged $priorSidecars[$name] "$($priorReceipts[$name].path).sha256" "$name receipt sidecar"
}
Assert-Unchanged $attempt01Failure $attempt01FailurePath 'A006 failed attempt'
Assert-Unchanged $a007Attempt01Failure $a007Attempt01FailurePath 'A007 failed attempt 01'
Assert-Unchanged $priorA007Receipt $baseReceiptPath 'A007 successful attempt 01 receipt'
Assert-Unchanged $priorA007ReceiptSidecar $baseReceiptSidecarPath 'A007 successful attempt 01 receipt sidecar'
$persistentFiles = @('index.lgdb01','spans.lgcs01','delta.lgwl01') | ForEach-Object {
	$path = Join-Path $h0OutputDir $_
	if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "A007 persistent output missing: $path" }
	$item = Get-Item -LiteralPath $path
	[ordered]@{ path = $path; bytes = $item.Length; sha256 = Get-Sha256 $path }
}
$sourceArtifacts = @(Get-ChildItem -LiteralPath $packageDir -Recurse -File | Sort-Object FullName | ForEach-Object {
	[ordered]@{ path = $_.FullName.Substring($repoRoot.Length+1).Replace('\','/'); bytes = $_.Length; sha256 = Get-Sha256 $_.FullName }
})
$clock.Stop()
$receipt = [ordered]@{
	schema = 'looking-glass-db-a007-build-receipt-v2'; attempt = ('a007-r{0:d2}' -f $receiptVersion); status = 'completed'; authority = 'proposed'; scientific_qualification = 'HOLD'
	compiler = [ordered]@{ path = $odin; flags = @('-o:speed','-microarch:native','-vet','-vet-packages:looking_glass_db'); custom_stack_reserve_used = $false; pe_stack_reserve_bytes = 1048576; bounds_checks = 'enabled' }
	stack_audit = [ordered]@{
		faulting_frame_identified_from_a006_capture = $false
		a006_last_observed_stage = 'embedding:complete'
		audit_threshold_bytes = 8192
		measured_type_sizes_bytes = $stackSizes
		reworked_oversized_stack_residents = @(
			[ordered]@{ file = 'src/semantic_cow_bridge.odin'; proc = 'semantic_cow_bridge_build'; struct = 'Semantic_Cow_Bridge'; prior_bytes = 210944; current_bytes = $stackSizes.Semantic_Cow_Bridge; fix = 'large CoW arrays and Cow_Directory are heap-owned; builder uses pointer/status API' },
			[ordered]@{ file = 'src/a005_runtime.odin'; proc = 'a005_workspace_init'; struct = 'A005_Workspace'; current_bytes = $stackSizes.A005_Workspace; fix = 'callers allocate the workspace on heap; initializer avoids a large by-value struct assignment' },
			[ordered]@{ file = 'src/a005_runtime.odin'; proc = 'a005_run_conformal_gate and polarity panel'; struct = 'Gear1_Workspace'; current_bytes = $stackSizes.Gear1; fix = 'large workspaces are heap-allocated' },
			[ordered]@{ file = 'src/algebraic_rdr_readout.odin'; proc = 'RDR readout'; struct = 'RDR_Workspace'; current_bytes = $stackSizes.RDR; fix = 'state and normalization scratch are owned by the heap workspace' },
			[ordered]@{ file = 'src/a005_runtime.odin'; proc = 'a005_run_rent_gate'; struct = 'Shortcut_Registry'; current_bytes = $stackSizes.Shortcut_Registry; fix = 'registry is allocated and freed on the heap' },
			[ordered]@{ file = 'src/core_test.odin'; proc = 'group search test'; struct = 'th.Group_Search_Workspace'; current_bytes = $stackSizes.Thist_Group; fix = 'test allocates the workspace on heap' },
			[ordered]@{ file = 'cli-a007/main.odin'; proc = 'persisted-store smoke'; struct = '16 KiB output buffer'; prior_bytes = 16384; fix = 'smoke buffer uses the temporary allocator' }
		)
		bionic_jina_call_locals = [ordered]@{ Bpe_Scratch = $stackSizes.Bpe_Scratch; Gpu_Engine = $stackSizes.Gpu_Engine; Crystal = $stackSizes.Crystal; all_at_or_below_threshold = ($stackSizes.Bpe_Scratch -le 8192 -and $stackSizes.Gpu_Engine -le 8192 -and $stackSizes.Crystal -le 8192) }
		conclusion = 'Current build passes default-stack checks; the A006 captured failure site remains unresolved, so these are audited oversized residents and mitigations, not a proven attribution of that historical crash.'
	}
	consumer_locks = [ordered]@{ stage2_lock_sha256 = $lockShaExpected; stage2_files_checked = 68; dependency_source_baseline_sha256 = $sourceBaselineShaExpected; dependency_entries_checked = $baseline.Count; pre_post_match = $true }
	bionic_jina_source = [ordered]@{ files = $jinaSourceBefore.Count; pre_post_hashes_identical = $true; crystal_bytes = 162574080; crystal_sha256 = $crystalSha }
	preserved_prior_receipts = [ordered]@{ a002=$priorReceipts.a002.sha; a003=$priorReceipts.a003.sha; a004=$priorReceipts.a004.sha; a005=$priorReceipts.a005.sha; a006=$priorReceipts.a006.sha; all_unchanged=$true; a006_attempt01_failure_preserved=$true }
	prior_a007_attempts = [ordered]@{ attempt01_failure = $a007Attempt01Failure; previous_success_receipt = $priorA007Receipt; previous_success_receipt_sidecar = $priorA007ReceiptSidecar; all_prior_a007_records_preserved = $true }
	approved_h0_inputs = $inputMarkers
	test_suite = [ordered]@{ passed = 35; total = 35; new_a007_tests = $newTestCount; failed = 0; bounds_checks = 'enabled'; default_stack_reserve_bytes = $testStackReserve }
	memory_gate = [ordered]@{ allocator_cap_bytes = $memoryGate.allocator_cap; steady_live_bytes = $memoryGate.steady; peak_live_bytes = $memoryGate.peak; peak_to_steady_ratio = [math]::Round($memoryRatio,6); edits = $memoryGate.edits; edit_errors = $memoryGate.edit_errors; warm_queries = $memoryGate.queries; warm_query_errors = $memoryGate.query_errors; warm_query_allocations = $memoryGate.warm_allocations; lru_peak_bytes = $memoryGate.lru_peak; lru_cap_bytes = $memoryGate.lru_cap; denied_allocations = $memoryGate.denied; bad_frees = $memoryGate.bad_frees; live_bytes_after_cleanup = $memoryGate.live_after_cleanup; acceptance_passed = $true }
	cli = [ordered]@{ full_g_runs = 1; c_linked_smoke_runs = 1; c_linked_binary_sha_matches = $true; smoke_status = 'ok'; default_stack_reserve_bytes = $cliStackReserve; elapsed_seconds = [math]::Round($clock.Elapsed.TotalSeconds,3) }
	h0_result = $core
	persistent_outputs = $persistentFiles
	source_artifacts = $sourceArtifacts
	scope_limits = @('H0-SCALE only; no H1 or eval_final_reserved data was opened.','A006 H0 semantic and relevance outcomes are carried forward; A007 claims storage/durability engineering only.','LGDB01 stores bindings, content table, shared content canopy/CSR edge ranges, unique Bionic-Jina vector rows, source graph edges and crosswalk; frozen external vectors remain in their pinned source files.','LGCS01 cold text is stored once per BLAKE3 content digest; the H0 runner destroys metadata and span storage before return, and its result type carries no text fields.','The reopened LGDB01 snapshot was compared byte-for-byte across all seven sections against the serialized source slices; the verifier performed zero graph/index rebuilds.','WAL compaction is a checkpoint operation over the already reconstructed state; checkpoint sequence is stored in LGDB01 section 0 for crash-safe replay filtering.','No production integration or scientific promotion occurred; qualification remains HOLD.')
}
$receiptJson = ConvertTo-Json -InputObject $receipt -Depth 24
[System.IO.File]::WriteAllText($receiptPath,$receiptJson+[Environment]::NewLine,[System.Text.UTF8Encoding]::new($false))
$receiptHash = Get-Sha256 $receiptPath
[System.IO.File]::WriteAllText($receiptSidecarPath,"$receiptHash  $([System.IO.Path]::GetFileName($receiptPath))`n",[System.Text.UTF8Encoding]::new($false))
[pscustomobject]@{ receipt=$receiptPath; bytes=(Get-Item -LiteralPath $receiptPath).Length; sha256=$receiptHash; tests='35/35'; new_a007_tests=$newTestCount; h0_spans=$core.h0.spans; unique_contents=$core.persistence.unique_contents; cold_bytes=$core.persistence.cold_bytes; stack_reserve_bytes=$cliStackReserve; elapsed_seconds=[math]::Round($clock.Elapsed.TotalSeconds,3); prior_artifacts_unchanged=$true } | ConvertTo-Json -Compress
