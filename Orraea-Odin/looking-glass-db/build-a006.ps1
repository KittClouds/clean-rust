$ErrorActionPreference = 'Stop'

$packageDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = (Resolve-Path (Join-Path $packageDir '..\..')).Path
$odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$targetDir = 'G:\looking-glass-db-a006-target'
$linkedDir = 'C:\looking-glass-db-a006-test'
$orraeaOdin = Join-Path $repoRoot 'Orraea-Odin'
$sourceBaselinePath = Join-Path $packageDir 'compat\dependency-source-baseline.json'
$sourceBaselineShaExpected = '577541219d2f35fcb0335a2f36e375d40cc6d5572cfe24981ea3bfe3e224e740'
$lockPath = Join-Path $orraeaOdin 'mnemosyne-bc01\custody\STAGE2-FROZEN-LOCK-V01.json'
$lockShaExpected = 'b2750cd360ab3041a5d4f0bbaf64f23a4ec488f782fe23d86e5dcada5e20e470'
$h0Manifest = 'C:\orbital-space-target\real-dev-crucible\REAL-DEV-CRUCIBLE-MANIFEST.json'
$h0ManifestSha = '28d12207709f23c9a7c8fa4c200f1abe5111801dc447e65f492ae3a3ea2f15c5'
$crystal = 'C:\bionic-jina-target\jina-v5-c6b-q8v.bjin01'
$crystalSha = 'f2588a824fcec13236cc66bd883842befc173e898866a9e5dc0ae07861a8ab72'
$a002Receipt = 'G:\looking-glass-db-a002-target\LOOKING-GLASS-DB-A002-RECEIPT.json'
$a003Receipt = 'G:\looking-glass-db-a003-target\LOOKING-GLASS-DB-A003-RECEIPT.json'
$a004Receipt = 'G:\looking-glass-db-a004-target\LOOKING-GLASS-DB-A004-RECEIPT.json'
$a005Receipt = 'G:\looking-glass-db-a005-target\LOOKING-GLASS-DB-A005-RECEIPT.json'
$prior = @{
	a002 = '50aac7fda23592a41b12445bec7a391b40ff722718a1d582a40871096c3d992d'
	a003 = 'f6837f6bfc115f41aa85830da40b8cff310be7cf559f25a1ad9a8ad650810856'
	a004 = 'ca90097c29534bdd13034e1e2797d777e9c38c17254f0d631303227bdaeaea5d'
	a005 = 'ee5f10412fbd50c11d86839bd113343c3abfef705acc563fdf1a44b09d12d97e'
}
$receiptPath = Join-Path $targetDir 'LOOKING-GLASS-DB-A006-RECEIPT.json'
$receiptSidecarPath = "$receiptPath.sha256"
$attempt01FailurePath = Join-Path $targetDir 'A006-ATTEMPT-01-FAILURE.json'
$attempt01FailureSha = 'a97f8535f2e064948cf365df3df2c89b5d5807583be8ec51d0efa86c5965822d'

function Get-Sha256([string]$Path) {
	return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Assert-ExactFile([string]$Path, [long]$Bytes, [string]$Sha256, [string]$Label) {
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "$Label is missing: $Path" }
	$item = Get-Item -LiteralPath $Path
	$hash = Get-Sha256 $Path
	if (($Bytes -ge 0 -and $item.Length -ne $Bytes) -or $hash -ne $Sha256) { throw "$Label differs from its pinned size or SHA-256: $Path" }
	return [ordered]@{ exists = $true; path = $Path; bytes = $item.Length; sha256 = $hash }
}

function Get-BionicJinaSourceSnapshot {
	$root = Join-Path $orraeaOdin 'bionic-jina\src'
	return @(Get-ChildItem -LiteralPath $root -Recurse -File -Filter '*.odin' | Sort-Object FullName | ForEach-Object {
		[ordered]@{ path = $_.FullName.Substring($repoRoot.Length + 1).Replace('\','/'); bytes = $_.Length; sha256 = Get-Sha256 $_.FullName }
	})
}

function Assert-ConsumerPins($Baseline) {
	$actualLock = Get-Sha256 $lockPath
	$lockSidecar = (Get-Content -LiteralPath "$lockPath.sha256" -Raw).Trim()
	if ($actualLock -ne $lockShaExpected -or $lockSidecar -ne "$lockShaExpected  STAGE2-FROZEN-LOCK-V01.json") {
		throw 'Stage 2 frozen consumer lock or sidecar differs from its seal.'
	}
	$lock = Get-Content -LiteralPath $lockPath -Raw | ConvertFrom-Json
	$pinned = [System.Collections.Generic.List[object]]::new()
	foreach ($groupName in @('cbwa_v2_a007','mnemosyne_stage2a_a002_revision02','mnemosyne_stage2b_a003_revision02')) {
		$group = $lock.frozen_inputs.$groupName
		if ($null -eq $group -or $group.files.Count -ne $group.count) { throw "Pinned lock group is incomplete: $groupName" }
		foreach ($file in $group.files) { $pinned.Add($file) }
	}
	if ($pinned.Count -ne 68 -or $lock.frozen_inputs.verified_input_count -ne 68) { throw "Expected exactly 68 frozen input pins, got $($pinned.Count)." }
	foreach ($entry in $pinned) {
		if ($entry.path -match '(?i)H1|eval_final_reserved') { throw 'Pinned input metadata references a forbidden path; stopping before opening it.' }
		$normalized = $entry.path.Replace('/','\')
		if ([System.IO.Path]::IsPathRooted($normalized)) {
			$source = [System.IO.Path]::GetFullPath($normalized)
			$allowed = $source.StartsWith('G:\cbwa-v2-target\',[System.StringComparison]::OrdinalIgnoreCase) -or
				$source.StartsWith('G:\mnemosyne-bc01-target\',[System.StringComparison]::OrdinalIgnoreCase)
			if (-not $allowed) { throw "Frozen input escaped pinned roots: $($entry.path)" }
		} else {
			$source = [System.IO.Path]::GetFullPath((Join-Path $repoRoot $normalized))
			if (-not $source.StartsWith($repoRoot.TrimEnd('\')+'\',[System.StringComparison]::OrdinalIgnoreCase)) { throw 'Frozen input escaped repository.' }
		}
		if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Pinned frozen input is missing: $($entry.path)" }
		$item = Get-Item -LiteralPath $source
		if ($item.Length -ne $entry.bytes -or (Get-Sha256 $source) -ne $entry.sha256) { throw "Pinned frozen input changed: $($entry.path)" }
	}
	if ((Get-Sha256 $sourceBaselinePath) -ne $sourceBaselineShaExpected) { throw 'Dependency source baseline is not the pinned A004 copy.' }
	$mismatches = [System.Collections.Generic.List[string]]::new()
	foreach ($entry in $Baseline) {
		$source = [System.IO.Path]::GetFullPath((Join-Path $repoRoot $entry.path))
		if (-not $source.StartsWith($repoRoot.TrimEnd('\')+'\',[System.StringComparison]::OrdinalIgnoreCase)) { $mismatches.Add("outside:$($entry.path)"); continue }
		if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { $mismatches.Add("missing:$($entry.path)"); continue }
		$item = Get-Item -LiteralPath $source
		if ($item.Length -ne $entry.bytes -or (Get-Sha256 $source) -ne $entry.sha256) { $mismatches.Add("changed:$($entry.path)") }
	}
	if ($Baseline.Count -ne 70 -or $mismatches.Count -ne 0) { throw "Dependency pin check failed: $($mismatches -join ',')." }
}

function Get-Marker([string]$Path) {
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return [ordered]@{ exists = $false; bytes = 0; sha256 = $null } }
	$item = Get-Item -LiteralPath $Path
	return [ordered]@{ exists = $true; bytes = $item.Length; sha256 = Get-Sha256 $Path }
}

function Assert-Unchanged($Before, [string]$Path, [string]$Label) {
	$after = Get-Marker $Path
	if ($Before.exists -ne $after.exists -or ($Before.exists -and ($Before.bytes -ne $after.bytes -or $Before.sha256 -ne $after.sha256))) { throw "$Label changed during A006." }
}

function Invoke-Captured([string]$Exe, [string[]]$Arguments) {
	$psi = [System.Diagnostics.ProcessStartInfo]::new()
	$psi.FileName = $Exe
	foreach ($arg in $Arguments) { [void]$psi.ArgumentList.Add($arg) }
	$psi.UseShellExecute = $false
	$psi.CreateNoWindow = $true
	$psi.RedirectStandardOutput = $true
	$psi.RedirectStandardError = $true
	$process = [System.Diagnostics.Process]::new()
	$process.StartInfo = $psi
	if (-not $process.Start()) { throw "Could not start $Exe" }
	$stdout = $process.StandardOutput.ReadToEnd()
	$stderr = $process.StandardError.ReadToEnd()
	$process.WaitForExit()
	return [pscustomobject]@{ exit_code = $process.ExitCode; stdout = $stdout; stderr = $stderr }
}

$required = @($odin,$sourceBaselinePath,$lockPath,"$lockPath.sha256",$h0Manifest,$crystal,$a002Receipt,$a003Receipt,$a004Receipt,$a005Receipt)
foreach ($path in $required) { if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Required pinned input is missing: $path" } }
if (-not (Test-Path -LiteralPath $targetDir -PathType Container)) { New-Item -ItemType Directory -Path $targetDir | Out-Null }
if (-not (Test-Path -LiteralPath $linkedDir -PathType Container)) { New-Item -ItemType Directory -Path $linkedDir | Out-Null }
if ((Test-Path -LiteralPath $receiptPath) -or (Test-Path -LiteralPath $receiptSidecarPath)) { throw 'Refusing to overwrite an existing A006 receipt.' }

$baseline = Get-Content -LiteralPath $sourceBaselinePath -Raw | ConvertFrom-Json
Assert-ConsumerPins $baseline
$attempt01Failure = Assert-ExactFile $attempt01FailurePath -1 $attempt01FailureSha 'preserved A006 attempt 01 failure'
$jinaSourceBefore = Get-BionicJinaSourceSnapshot
$preserved = @{}
foreach ($name in @('a002','a003','a004','a005')) {
	$path = Get-Variable "$name`Receipt" -ValueOnly
	$fileMarker = Assert-ExactFile $path -1 $prior[$name] $name
	$sidecarMarker = Get-Marker "$path.sha256"
	if (-not $sidecarMarker.exists) { throw "$name receipt sidecar is missing." }
	$preserved[$name] = [ordered]@{ file = $fileMarker; sidecar = $sidecarMarker }
}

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

$hygienePattern = '(?i)\bmmap\b|MapViewOfFile|BM25|\b(?:os\.exec|exec_command|createprocessw?|process\.start)\s*\('
$hygiene = @(Get-ChildItem -LiteralPath $packageDir -Recurse -File -Filter '*.odin' | Select-String -Pattern $hygienePattern)
if ($hygiene.Count -gt 0) { throw "Static hygiene matches found: $($hygiene.Path -join ',')." }
if (@(Get-ChildItem -LiteralPath $packageDir -Recurse -File -Filter '*.py').Count -ne 0) { throw 'Temporary Python files remain in the package.' }

$replace = [ordered]@{}
$mnemSrc = Join-Path $orraeaOdin 'mnemosyne-bc01\src'
foreach ($name in @('a009_replay.odin','cold_h_reader_test.odin','cold_h_wire_test.odin','quotients.odin','a003_test.odin','a005_fiber_test.odin','fiber_space.odin')) { $replace[(Join-Path $mnemSrc $name)] = '' }
$replace[(Join-Path $mnemSrc 'continuation.odin')] = Join-Path $packageDir 'compat\mnemosyne-continuation.odin'
$replace[(Join-Path $mnemSrc 'hmm_interval.odin')] = Join-Path $packageDir 'compat\hmm_interval.consumer-compat.odin'
$cbwa = Join-Path $orraeaOdin 'cbwa-v2\src'
foreach ($name in @('induction_bridge_test.odin','cbwa_v25_test.odin','cbwa_v24_test.odin','cbwa_v23_test.odin','cbwa_v22_test.odin','cbwa_test.odin')) { $replace[(Join-Path $cbwa $name)] = '' }
$replace[(Join-Path $orraeaOdin 'bionic-quant\src\bionic_quant_test.odin')] = ''
$replace[(Join-Path $orraeaOdin 'pharos-substrate\src\substrate_test.odin')] = ''
$overlayPath = Join-Path $targetDir 'odin-overlay-a006.json'
[System.IO.File]::WriteAllText($overlayPath,(ConvertTo-Json -InputObject ([ordered]@{ Replace = $replace }) -Depth 6),[System.Text.UTF8Encoding]::new($false))
$common = @("-collection:kitsune=$(Join-Path $orraeaOdin 'kitsune-fst\src')","-overlay:$overlayPath",'-o:speed','-microarch:native','-vet','-vet-packages:looking_glass_db','-extra-linker-flags:/STACK:8388608')

$testExe = Join-Path $targetDir 'looking-glass-db-a006-tests.exe'
$testLog = Join-Path $targetDir 'looking-glass-db-a006-tests.log'
$testOutput = @(& $odin test (Join-Path $packageDir 'src') "-out:$testExe" @common 2>&1)
$testExit = $LASTEXITCODE
$testText = [string]::Join([Environment]::NewLine,[string[]]@($testOutput | ForEach-Object { [string]$_ }))
[System.IO.File]::WriteAllText($testLog,$testText+[Environment]::NewLine,[System.Text.UTF8Encoding]::new($false))
$testText
if ($testExit -ne 0 -or $testText -notmatch '(?s)Finished 27 tests.*All tests were successful') { throw "A006 suite did not pass 27/27 (exit $testExit)." }
if ($testText -match '(?i)(memory leak|leaks? detected|leaks?: [1-9]|bad frees?: [1-9])') { throw 'Odin test runner reported a leak or bad free.' }

$cliExe = Join-Path $targetDir 'looking-glass-db-a006-cli.exe'
& $odin build (Join-Path $packageDir 'cli') "-out:$cliExe" @common
if ($LASTEXITCODE -ne 0) { throw "A006 CLI build failed (exit $LASTEXITCODE)." }
$run = Invoke-Captured $cliExe @()
if ($run.exit_code -ne 0 -or $run.stderr.Length -ne 0) { throw "A006 G: run failed: $($run.stderr)" }
$core = $run.stdout | ConvertFrom-Json
if ($core.schema -ne 'looking-glass-db-a006-receipt-v1' -or $core.attempt -ne 'looking-glass-db-a006' -or
	$core.status -ne 'completed' -or $core.authority -ne 'proposed' -or $core.scientific_qualification -ne 'HOLD' -or
	$core.h0.spans -ne 5040 -or $core.h0.queries -ne 28 -or $core.h0.judged_queries -ne 24 -or
	$core.h0.abstention_probes -ne 4 -or $core.h0.graph_nodes -lt 5040 -or $core.h0.graph_entity_nodes -le 0 -or $core.h0.crosswalk_entries -ne 15120 -or
	$core.h0.embedded_rows_including_duplicate_probe -ne 5069 -or $core.h0.a005_queries_ok -ne 28 -or
	$core.h0.device -notin @('cuda_sm86','cpu_avx2')) { throw 'A006 result failed a predeclared structural assertion.' }
if ($core.h0.judged_relevant_total -le 0) { throw 'A006 did not score any judged query evidence.' }

$linkedExe = Join-Path $linkedDir 'looking-glass-db-a006-cli.exe'
Copy-Item -LiteralPath $cliExe -Destination $linkedExe -Force
if ((Get-Sha256 $cliExe) -ne (Get-Sha256 $linkedExe)) { throw 'G: and C: linked binaries differ.' }
$smoke = Invoke-Captured $linkedExe @('--smoke-a006')
if ($smoke.exit_code -ne 0 -or $smoke.stderr.Length -ne 0 -or $smoke.stdout -cne "{`"schema`":`"looking-glass-db-a006-smoke-v1`",`"status`":`"ok`"}`n") {
	throw "C: linked smoke failed: $($smoke.stderr)$($smoke.stdout)"
}

Assert-ConsumerPins $baseline
$jinaSourceAfter = Get-BionicJinaSourceSnapshot
if ((ConvertTo-Json -InputObject $jinaSourceBefore -Depth 5 -Compress) -cne (ConvertTo-Json -InputObject $jinaSourceAfter -Depth 5 -Compress)) { throw 'bionic-jina source changed during A006.' }
foreach ($pin in $inputPins) { [void](Assert-ExactFile $pin.path $pin.bytes $pin.sha256 $pin.label) }
foreach ($name in @('a002','a003','a004','a005')) {
	$path = Get-Variable "$name`Receipt" -ValueOnly
	Assert-Unchanged $preserved[$name].file $path "$name receipt"
	Assert-Unchanged $preserved[$name].sidecar "$path.sha256" "$name receipt sidecar"
}

$sourceArtifacts = @(Get-ChildItem -LiteralPath $packageDir -Recurse -File | Sort-Object FullName | ForEach-Object {
	[ordered]@{ path = $_.FullName.Substring($repoRoot.Length+1).Replace('\','/'); bytes = $_.Length; sha256 = Get-Sha256 $_.FullName }
})
$receipt = [ordered]@{
	schema = 'looking-glass-db-a006-build-receipt-v1'
	attempt = 'looking-glass-db-a006'
	status = 'completed'
	authority = 'proposed'
	scientific_qualification = 'HOLD'
	compiler = [ordered]@{ path = $odin; flags = @('-o:speed','-microarch:native','-vet','-vet-packages:looking_glass_db','-extra-linker-flags:/STACK:8388608'); windows_stack_reserve_bytes = 8388608; bounds_checks = 'enabled' }
	consumer_locks = [ordered]@{ stage2_lock_sha256 = $lockShaExpected; stage2_files_checked = 68; dependency_source_baseline_sha256 = $sourceBaselineShaExpected; dependency_entries_checked = $baseline.Count; pre_post_match = $true }
	bionic_jina_source = [ordered]@{ files = $jinaSourceBefore.Count; pre_post_hashes_identical = $true; crystal_bytes = 162574080; crystal_sha256 = $crystalSha }
	preserved_prior_receipts = [ordered]@{ a002 = $prior.a002; a003 = $prior.a003; a004 = $prior.a004; a005 = $prior.a005; all_unchanged = $true }
	prior_a006_attempts = [ordered]@{ attempt01_failure = $attempt01Failure; failure_preserved = $true }
	approved_h0_inputs = $inputMarkers
	test_suite = [ordered]@{ passed = 27; total = 27; failed = 0; bounds_checks = 'enabled' }
	cli = [ordered]@{ full_g_runs = 1; c_linked_smoke_runs = 1; c_linked_binary_sha_matches = $true; smoke_status = 'ok' }
	h0_result = $core
	source_artifacts = $sourceArtifacts
	scope_limits = @('No H1 or eval_final_reserved data was opened.','Only the six pinned H0-SCALE metadata/vector files were loaded by the A006 H0 runner; manifest hash was checked without parsing its entries.','The Bionic-Jina output is a separate live vector space from frozen Gemma Q4 and frozen Jina Q4F16 rows.','Graph entity nodes represent exact-surface candidates and do not assert semantic identity; source text is the only evidence.','The measured H0 retrieval values are developmental diagnostics, not a relevance-superiority or qualification claim.','Scientific qualification remains HOLD; no production integration or protected evaluation occurred.')
}
$receiptJson = ConvertTo-Json -InputObject $receipt -Depth 20
[System.IO.File]::WriteAllText($receiptPath,$receiptJson+[Environment]::NewLine,[System.Text.UTF8Encoding]::new($false))
$receiptHash = Get-Sha256 $receiptPath
[System.IO.File]::WriteAllText($receiptSidecarPath,"$receiptHash  LOOKING-GLASS-DB-A006-RECEIPT.json`n",[System.Text.UTF8Encoding]::new($false))
Assert-ConsumerPins $baseline
foreach ($name in @('a002','a003','a004','a005')) {
	$path = Get-Variable "$name`Receipt" -ValueOnly
	Assert-Unchanged $preserved[$name].file $path "$name receipt"
	Assert-Unchanged $preserved[$name].sidecar "$path.sha256" "$name receipt sidecar"
}
[pscustomobject]@{ receipt = $receiptPath; bytes = (Get-Item -LiteralPath $receiptPath).Length; sha256 = $receiptHash; tests = '27/27'; h0_spans = $core.h0.spans; h0_queries = $core.h0.queries; device = $core.h0.device; crosswalk_entries = $core.h0.crosswalk_entries; a005_queries_ok = $core.h0.a005_queries_ok; prior_artifacts_unchanged = $true } | ConvertTo-Json -Compress
