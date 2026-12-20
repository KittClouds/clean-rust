$ErrorActionPreference = 'Stop'

$packageDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = (Resolve-Path (Join-Path $packageDir '..\..')).Path
$odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$targetDir = 'G:\looking-glass-db-a005-target'
$testDir = 'C:\looking-glass-db-a005-test'
$fixture = 'C:\code land\clean-rust\experiments\mnemosyne-bc01\attempts\a009\formal-run-02\cold-H\layout-4096B\cold_H.bin'
$orraeaOdin = Join-Path $repoRoot 'Orraea-Odin'
$mnemSrc = Join-Path $orraeaOdin 'mnemosyne-bc01\src'
$kitSrc = Join-Path $orraeaOdin 'kitsune-fst\src'
$compatSource = Join-Path $packageDir 'compat\mnemosyne-continuation.odin'
$hmmCompatSource = Join-Path $packageDir 'compat\hmm_interval.consumer-compat.odin'
$sourceBaselinePath = Join-Path $packageDir 'compat\dependency-source-baseline.json'
$sourceBaselineShaExpected = '577541219d2f35fcb0335a2f36e375d40cc6d5572cfe24981ea3bfe3e224e740'
$lockPath = Join-Path $orraeaOdin 'mnemosyne-bc01\custody\STAGE2-FROZEN-LOCK-V01.json'
$lockShaExpected = 'b2750cd360ab3041a5d4f0bbaf64f23a4ec488f782fe23d86e5dcada5e20e470'
$h0Manifest = 'C:\orbital-space-target\real-dev-crucible\REAL-DEV-CRUCIBLE-MANIFEST.json'
$h0ManifestSha = '28d12207709f23c9a7c8fa4c200f1abe5111801dc447e65f492ae3a3ea2f15c5'
$a002Receipt = 'G:\looking-glass-db-a002-target\LOOKING-GLASS-DB-A002-RECEIPT.json'
$a002Sha = '50aac7fda23592a41b12445bec7a391b40ff722718a1d582a40871096c3d992d'
$a003Receipt = 'G:\looking-glass-db-a003-target\LOOKING-GLASS-DB-A003-RECEIPT.json'
$a003Sha = 'f6837f6bfc115f41aa85830da40b8cff310be7cf559f25a1ad9a8ad650810856'
$a004Receipt = 'G:\looking-glass-db-a004-target\LOOKING-GLASS-DB-A004-RECEIPT.json'
$a004Sha = 'ca90097c29534bdd13034e1e2797d777e9c38c17254f0d631303227bdaeaea5d'
$receiptPath = Join-Path $targetDir 'LOOKING-GLASS-DB-A005-RECEIPT.json'
$receiptSidecarPath = "$receiptPath.sha256"

function Get-Sha256([string]$Path) {
	return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Assert-ExactFile([string]$Path, [long]$Bytes, [string]$Sha256, [string]$Label) {
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "$Label is missing: $Path" }
	$item = Get-Item -LiteralPath $Path
	$hash = Get-Sha256 $Path
	if ($item.Length -ne $Bytes -or $hash -ne $Sha256) { throw "$Label differs from its pinned size or SHA-256: $Path" }
	return [ordered]@{ path = $Path; bytes = $item.Length; sha256 = $hash }
}

function Assert-ConsumerPins($Baseline) {
	$rootPrefix = $repoRoot.TrimEnd('\') + '\'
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
		if ($entry.path -match '(?i)H1|eval_final_reserved') { throw 'Pinned lock references a forbidden path; stopping without touching it.' }
		$normalizedEntryPath = $entry.path.Replace('/','\')
		if ([System.IO.Path]::IsPathRooted($normalizedEntryPath)) {
			$sourcePath = [System.IO.Path]::GetFullPath($normalizedEntryPath)
			$allowedExternal = $sourcePath.StartsWith('G:\cbwa-v2-target\', [System.StringComparison]::OrdinalIgnoreCase) -or
				$sourcePath.StartsWith('G:\mnemosyne-bc01-target\', [System.StringComparison]::OrdinalIgnoreCase)
			if (-not $allowedExternal) { throw "Frozen input escaped the two pinned artifact roots: $($entry.path)" }
		} else {
			$sourcePath = [System.IO.Path]::GetFullPath((Join-Path $repoRoot $normalizedEntryPath))
			if (-not $sourcePath.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) { throw "Frozen input escaped the research repository: $($entry.path)" }
		}
		if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) { throw "Pinned frozen input is missing: $($entry.path)" }
		$item = Get-Item -LiteralPath $sourcePath
		if ($item.Length -ne $entry.bytes -or (Get-Sha256 $sourcePath) -ne $entry.sha256) { throw "Pinned frozen input changed: $($entry.path)" }
	}
	if ((Get-Sha256 $sourceBaselinePath) -ne $sourceBaselineShaExpected) {
		throw 'Dependency-source baseline is not the pinned a004 copy.'
	}
	$mismatches = [System.Collections.Generic.List[string]]::new()
	foreach ($entry in $Baseline) {
		$sourcePath = [System.IO.Path]::GetFullPath((Join-Path $repoRoot $entry.path))
		if (-not $sourcePath.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
			$mismatches.Add("outside-repo:$($entry.path)")
			continue
		}
		if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
			$mismatches.Add("missing:$($entry.path)")
			continue
		}
		$item = Get-Item -LiteralPath $sourcePath
		if ($item.Length -ne $entry.bytes -or (Get-Sha256 $sourcePath) -ne $entry.sha256) {
			$mismatches.Add("changed:$($entry.path)")
		}
	}
	$bionicEntries = @($Baseline | Where-Object { $_.path -like 'Orraea-Odin\bionic-quant\*' })
	if ($Baseline.Count -ne 70 -or $bionicEntries.Count -lt 1 -or $mismatches.Count -ne 0) {
		throw "Pinned dependency-source baseline check failed; entries=$($Baseline.Count), bionic=$($bionicEntries.Count), mismatches=$($mismatches -join ',')."
	}
}

function Get-Marker([string]$Path) {
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return [ordered]@{ exists = $false; bytes = 0; sha256 = $null } }
	$item = Get-Item -LiteralPath $Path
	return [ordered]@{ exists = $true; bytes = $item.Length; sha256 = (Get-Sha256 $Path) }
}

function Assert-Marker([string]$Path, [string]$Expected) {
	$marker = Get-Marker $Path
	if (-not $marker.exists -or $marker.sha256 -ne $Expected) { throw "Preserved prior receipt changed or is missing: $Path" }
	return $marker
}

function Assert-Unchanged($Before, $Path, [string]$Label) {
	$after = Get-Marker $Path
	if ($Before.exists -ne $after.exists -or ($Before.exists -and ($Before.bytes -ne $after.bytes -or $Before.sha256 -ne $after.sha256))) {
		throw "$Label changed during A005 build."
	}
}

function Invoke-Captured([string]$Exe, [string]$Argument) {
	$psi = [System.Diagnostics.ProcessStartInfo]::new()
	$psi.FileName = $Exe
	$psi.Arguments = '"' + $Argument.Replace('"', '\"') + '"'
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

$required = @($odin, $fixture, $compatSource, $hmmCompatSource, $sourceBaselinePath, $kitSrc, $lockPath, "$lockPath.sha256", $h0Manifest)
foreach ($path in $required) {
	if (-not (Test-Path -LiteralPath $path)) { throw "Required pinned input is missing: $path" }
}
if (-not (Test-Path -LiteralPath $targetDir -PathType Container)) { New-Item -ItemType Directory -Path $targetDir | Out-Null }
if (-not (Test-Path -LiteralPath $testDir -PathType Container)) { New-Item -ItemType Directory -Path $testDir | Out-Null }
if ((Test-Path -LiteralPath $receiptPath -PathType Leaf) -or (Test-Path -LiteralPath $receiptSidecarPath -PathType Leaf)) {
	throw "Refusing to overwrite an existing A005 receipt: $receiptPath"
}

$baseline = Get-Content -LiteralPath $sourceBaselinePath -Raw | ConvertFrom-Json
Assert-ConsumerPins $baseline
$sourceBaselineSha = Get-Sha256 $sourceBaselinePath
$preserved = @{
	a002 = Assert-Marker $a002Receipt $a002Sha
	a002_sidecar = Get-Marker "$a002Receipt.sha256"
	a003 = Assert-Marker $a003Receipt $a003Sha
	a003_sidecar = Get-Marker "$a003Receipt.sha256"
	a004 = Assert-Marker $a004Receipt $a004Sha
	a004_sidecar = Get-Marker "$a004Receipt.sha256"
}
if (-not $preserved.a002_sidecar.exists -or -not $preserved.a003_sidecar.exists -or -not $preserved.a004_sidecar.exists) { throw 'A002/A003/A004 receipt sidecar is missing.' }

$inputPins = @(
	[ordered]@{ path = $h0Manifest; bytes = 14895; sha256 = $h0ManifestSha; label = 'H0 manifest' }
	[ordered]@{ path = 'C:\code land\clean-rust\experiments\orbital-greenfield-01\data\h0_scale_gemma300_q4.meta.json'; bytes = 5282863; sha256 = 'c044e407d8ddbbdb9f1291bf424c44955993a07b11aee816c2ab398e0cb3cb96'; label = 'Gemma H0 metadata' }
	[ordered]@{ path = 'C:\code land\clean-rust\experiments\orbital-greenfield-01\data\h0_scale_gemma300_q4.spans.f32.bin'; bytes = 15482880; sha256 = '0509428a5fc6d4330c888422c78c3bbf7532d5cdc5cd59e887c0b3b36f987a79'; label = 'Gemma H0 vectors' }
	[ordered]@{ path = 'C:\code land\clean-rust\experiments\orbital-greenfield-01\data\h0_scale_gemma300_q4.queries.f32.bin'; bytes = 86016; sha256 = '6dd674c6cf10db37546397aa14402332c4bd46b0de71b74524140e64cd69bd3a'; label = 'Gemma H0 queries' }
	[ordered]@{ path = 'C:\code land\clean-rust\experiments\orbital-greenfield-01\data\h0_scale_jina_v5_nano_q4f16.meta.json'; bytes = 5282870; sha256 = '58a92f66e2f9cc218988aad4a7abd404e3245b0f00d0c47b2137a0a628d1a898'; label = 'Jina H0 metadata' }
	[ordered]@{ path = 'C:\code land\clean-rust\experiments\orbital-greenfield-01\data\h0_scale_jina_v5_nano_q4f16.spans.f32.bin'; bytes = 15482880; sha256 = 'b963d73a8a2ef23708ae06aa27f36b880a438a09f48fea6ff47ee220c675c6f6'; label = 'Jina H0 vectors' }
	[ordered]@{ path = 'C:\code land\clean-rust\experiments\orbital-greenfield-01\data\h0_scale_jina_v5_nano_q4f16.queries.f32.bin'; bytes = 86016; sha256 = '01a628dbcf9475b698ed47c5b46a471f490cea65da17ea78038cc2cfefb63e50'; label = 'Jina H0 queries' }
	[ordered]@{ path = 'C:\orbital-space-target\real-dev-crucible\thist-gemma300_q4.bin'; bytes = 668880; sha256 = '9f32d8de6af30dddc8ae39228b62b6ea8fffd82d5ef414ec94d7ee061699f507'; label = 'H0 Thist grouping fixture' }
	[ordered]@{ path = $fixture; bytes = 26240; sha256 = 'fae8fafc6e97cf51281c8ab9fad47507190ec5a5533e14ec0967ddd95985cec6'; label = 'a009 4 KiB Cold-H fixture' }
)
$inputMarkers = foreach ($pin in $inputPins) { Assert-ExactFile $pin.path $pin.bytes $pin.sha256 $pin.label }

$hygienePattern = '(?i)\bmmap\b|MapViewOfFile|BM25|\b(?:os\.exec|exec_command|createprocessw?|process\.start)\s*\('
$hygiene = @(
	Get-ChildItem -LiteralPath $packageDir -Recurse -File -Filter '*.odin' |
	Select-String -Pattern $hygienePattern
)
if ($hygiene.Count -gt 0) { throw "Static hygiene matches found: $($hygiene.Path -join ', ')" }
$temporaryPython = @(Get-ChildItem -LiteralPath $packageDir -Recurse -File -Filter '*.py')
if ($temporaryPython.Count -gt 0) { throw "Temporary Python files remain: $($temporaryPython.FullName -join ', ')" }

# The isolated overlay adapts syntax and excludes unrelated imported test-only organs.
# All dependency source files remain read-only and are verified by the pinned baseline.
$overlay = [ordered]@{ Replace = [ordered]@{} }
$overlay.Replace[(Join-Path $mnemSrc 'a009_replay.odin')] = ''
$overlay.Replace[(Join-Path $mnemSrc 'cold_h_reader_test.odin')] = ''
$overlay.Replace[(Join-Path $mnemSrc 'cold_h_wire_test.odin')] = ''
$overlay.Replace[(Join-Path $mnemSrc 'continuation.odin')] = $compatSource
$overlay.Replace[(Join-Path $mnemSrc 'quotients.odin')] = ''
$overlay.Replace[(Join-Path $mnemSrc 'a003_test.odin')] = ''
$overlay.Replace[(Join-Path $mnemSrc 'a005_fiber_test.odin')] = ''
$overlay.Replace[(Join-Path $mnemSrc 'hmm_interval.odin')] = $hmmCompatSource
$overlay.Replace[(Join-Path $mnemSrc 'fiber_space.odin')] = ''
$cbwaSrc = Join-Path $orraeaOdin 'cbwa-v2\src'
foreach ($name in @('induction_bridge_test.odin','cbwa_v25_test.odin','cbwa_v24_test.odin','cbwa_v23_test.odin','cbwa_v22_test.odin','cbwa_test.odin')) {
	$overlay.Replace[(Join-Path $cbwaSrc $name)] = ''
}
$overlay.Replace[(Join-Path (Join-Path $orraeaOdin 'bionic-quant\src') 'bionic_quant_test.odin')] = ''
$overlay.Replace[(Join-Path (Join-Path $orraeaOdin 'pharos-substrate\src') 'substrate_test.odin')] = ''
$overlayPath = Join-Path $targetDir 'odin-overlay.json'
[System.IO.File]::WriteAllText($overlayPath,(ConvertTo-Json -InputObject $overlay -Depth 6),[System.Text.UTF8Encoding]::new($false))
$common = @(
	"-collection:kitsune=$kitSrc",
	"-overlay:$overlayPath",
	'-o:speed',
	'-microarch:native',
	'-vet',
	'-vet-packages:looking_glass_db'
)

$testExe = Join-Path $targetDir 'looking-glass-db-a005-tests.exe'
$testLines = @(& $odin test (Join-Path $packageDir 'src') "-out:$testExe" @common 2>&1)
$testExit = $LASTEXITCODE
$testText = [string]::Join([Environment]::NewLine,[string[]]@($testLines | ForEach-Object { [string]$_ }))
$testLog = Join-Path $targetDir 'looking-glass-db-a005-tests.log'
[System.IO.File]::WriteAllText($testLog,$testText + [Environment]::NewLine,[System.Text.UTF8Encoding]::new($false))
$testText
if ($testExit -ne 0 -or $testText -notmatch '(?s)Finished 20 tests.*All tests were successful') { throw "A005 Odin test suite did not pass 20/20 (exit $testExit)." }
if ($testText -match '(?i)(memory leak|leaks? detected|leaks?: [1-9]|bad frees?: [1-9])') { throw 'The test runner reported a leak or bad free.' }

$cliExe = Join-Path $targetDir 'looking-glass-db-a005-cli.exe'
& $odin build (Join-Path $packageDir 'cli') "-out:$cliExe" @common
if ($LASTEXITCODE -ne 0) { throw "A005 CLI build failed (exit $LASTEXITCODE)." }
$cCliExe = Join-Path $testDir 'looking-glass-db-a005-cli.exe'
Copy-Item -LiteralPath $cliExe -Destination $cCliExe -Force
$cSmoke = Invoke-Captured $cCliExe $fixture
if ($cSmoke.exit_code -ne 0 -or $cSmoke.stderr.Length -ne 0) { throw "C: linked CLI smoke failed: $($cSmoke.stderr)" }
$run1 = Invoke-Captured $cliExe $fixture
$run2 = Invoke-Captured $cliExe $fixture
if ($run1.exit_code -ne 0 -or $run2.exit_code -ne 0 -or $run1.stderr.Length -ne 0 -or $run2.stderr.Length -ne 0) {
	throw "G: CLI replay failed; exits=$($run1.exit_code),$($run2.exit_code); stderr=$($run1.stderr)$($run2.stderr)"
}
if ($run1.stdout -cne $run2.stdout -or $run1.stdout -cne $cSmoke.stdout) { throw 'G: two runs and C: linked smoke are not byte-identical.' }
$core = $run1.stdout | ConvertFrom-Json
if ($core.schema -ne 'looking-glass-db-a005-receipt-v1' -or $core.status -ne 'completed' -or $core.authority -ne 'proposed' -or
	$core.scientific_qualification -ne 'HOLD' -or -not $core.all_gates_pass -or
	$core.a004.gemma_top10_mismatches -ne 0 -or $core.a004.jina_top10_mismatches -ne 0 -or
	$core.a004.cold_h_observations -ne 1000 -or $core.a004.cold_h_retractions -ne 50 -or
	$core.g2.calibration_queries -ne 100 -or $core.g2.evaluation_queries -ne 100 -or
	$core.g2.eval_joint_recall -lt 0.90 -or $core.g2.gear1_bypass_count -le 0 -or
	$core.g2.gear2_scans_on_bypass -ne 0 -or $core.g2.rdr_expansions_on_bypass -ne 0 -or $core.g2.cold_h_reads_on_bypass -ne 0 -or
	$core.g3.fixture_spans -ne 256 -or $core.g3.queries -ne 64 -or $core.g3.rdr_recall_at5 -le $core.g3.root_recall_at5 -or
	$core.g3.recovered_poisoned -ne $core.g3.poisoned_queries -or $core.g3.opposes_false_supported -ne 0 -or
	$core.g3.contested_correct -ne $core.g3.contested_total -or $core.g4.queries -ne 64 -or
	$core.g4.exact_count_matches -ne 64 -or $core.g4.interval_matches -ne 64 -or
	-not $core.g4.quarantine_isolated -or -not $core.g4.secret_blocked -or -not $core.g4.mixed_generation_rejected -or
	$core.g5.queries -ne 500 -or $core.g5.phase1_net -le 0 -or $core.g5.phase2_net -le 0 -or
	$core.g5.total_cash_flow -ne $core.g5.lifetime_sum -or $core.g5.ledger_diff -ne 0 -or $core.g5.truth_mismatches -ne 0 -or
	$core.g5.stale_active_laws -ne 0 -or $core.g5.rejected_cycles -ne 4 -or $core.g5.evictions -le 0 -or $core.g5.readmissions -le 0 -or
	$core.g6.queries -ne 1000 -or $core.g6.completed -ne 1000 -or $core.g6.gear1_queries -ne 1000 -or
	$core.g6.gear2_queries -ne 1000 -or $core.g6.cold_h_reads -ne 1000 -or $core.g6.rent_queries -ne 1000 -or
	$core.g6.rdr_state_expansions -le 0 -or $core.g6.warm_allocations -ne 0 -or
	$core.g6.leaks -ne 0 -or $core.g6.bad_frees -ne 0) {
	throw 'A005 CLI output failed canonical receipt schema or a declared gate assertion.'
}

# Verify every protected input again after tests and all CLI executions.
Assert-ConsumerPins $baseline
foreach ($pin in $inputPins) { [void](Assert-ExactFile $pin.path $pin.bytes $pin.sha256 $pin.label) }
Assert-Unchanged $preserved.a002 $a002Receipt 'A002 receipt'
Assert-Unchanged $preserved.a002_sidecar "$a002Receipt.sha256" 'A002 receipt sidecar'
Assert-Unchanged $preserved.a003 $a003Receipt 'A003 receipt'
Assert-Unchanged $preserved.a003_sidecar "$a003Receipt.sha256" 'A003 receipt sidecar'
Assert-Unchanged $preserved.a004 $a004Receipt 'A004 receipt'
Assert-Unchanged $preserved.a004_sidecar "$a004Receipt.sha256" 'A004 receipt sidecar'
$afterHygiene = @(
	Get-ChildItem -LiteralPath $packageDir -Recurse -File -Filter '*.odin' |
	Select-String -Pattern $hygienePattern
)
if ($afterHygiene.Count -gt 0) { throw 'Post-build static hygiene scan found prohibited matches.' }
if (@(Get-ChildItem -LiteralPath $packageDir -Recurse -File -Filter '*.py').Count -ne 0) { throw 'Temporary Python files remain after build.' }

$sourceArtifacts = @(
	Get-ChildItem -LiteralPath $packageDir -Recurse -File |
	Sort-Object FullName |
	ForEach-Object {
		[ordered]@{
			path = $_.FullName.Substring($repoRoot.Length + 1).Replace('\','/')
			bytes = $_.Length
			sha256 = Get-Sha256 $_.FullName
		}
	}
)
$receipt = [ordered]@{
	schema = 'looking-glass-db-a005-build-receipt-v1'
	attempt = 'looking-glass-db-a005'
	status = 'completed'
	authority = 'proposed'
	scientific_qualification = 'HOLD'
	compiler = [ordered]@{ path = $odin; flags = @('-o:speed','-microarch:native','-vet','-vet-packages:looking_glass_db'); bounds_checks = 'enabled' }
	consumer_locks = [ordered]@{
		stage2_lock_sha256 = $lockShaExpected
		stage2_files_checked = 68
		dependency_source_baseline_sha256 = $sourceBaselineSha
		dependency_entries_checked = $baseline.Count
		bionic_quant_entries_checked = @($baseline | Where-Object { $_.path -like 'Orraea-Odin\bionic-quant\*' }).Count
		pre_post_hashes_identical = $true
		frozen_mismatches = 0
	}
	preserved_prior_receipts = [ordered]@{
		a002_sha256 = $preserved.a002.sha256
		a003_sha256 = $preserved.a003.sha256
		a004_sha256 = $preserved.a004.sha256
		all_receipts_and_sidecars_unchanged = $true
	}
	approved_real_inputs = $inputMarkers
	test_suite = [ordered]@{ passed = 20; total = 20; failed = 0; tracking_allocator_leaks = 0; bad_frees = 0; bounds_checks = 'enabled' }
	gate_ids = @('A5-G1','A5-G2','A5-G3','A5-G4','A5-G5','A5-G6')
	cli_determinism = [ordered]@{ g_runs = 2; c_linked_smoke_runs = 1; exit_codes = @(0,0,0); outputs_byte_identical = $true }
	component_metrics = $core
	static_hygiene = [ordered]@{ odin_files_scanned = @(Get-ChildItem -LiteralPath $packageDir -Recurse -File -Filter '*.odin').Count; prohibited_matches = 0; temporary_python_files = 0 }
	source_artifacts = $sourceArtifacts
	scope_limits = @(
		'Scientific qualification remains HOLD; exact top-10 parity is against the exhaustive f32 oracle, not a claim of judged relevance superiority.',
		'A005 gates use a deterministic synthetic 256-span RDR fixture, finite-sample calibration panel, CBWA exact solver controls and measured-work rent stream; they do not constitute independent scientific qualification.',
		'Real H0-SCALE group and item pruning rates are model-specific; synthetic structured skip thresholds do not transfer to this corpus.',
		'The target-only overlay adapts imported frozen dependency source for this compiler and excludes unrelated dependency test-only organs; no frozen source was changed.'
	)
}
$receiptJson = ConvertTo-Json -InputObject $receipt -Depth 20
[System.IO.File]::WriteAllText($receiptPath,$receiptJson + [Environment]::NewLine,[System.Text.UTF8Encoding]::new($false))
$receiptHash = Get-Sha256 $receiptPath
$sidecarText = "$receiptHash  LOOKING-GLASS-DB-A005-RECEIPT.json" + [Environment]::NewLine
[System.IO.File]::WriteAllText($receiptSidecarPath,$sidecarText,[System.Text.UTF8Encoding]::new($false))

Assert-ConsumerPins $baseline
Assert-Unchanged $preserved.a002 $a002Receipt 'A002 receipt'
Assert-Unchanged $preserved.a002_sidecar "$a002Receipt.sha256" 'A002 receipt sidecar'
Assert-Unchanged $preserved.a003 $a003Receipt 'A003 receipt'
Assert-Unchanged $preserved.a003_sidecar "$a003Receipt.sha256" 'A003 receipt sidecar'
Assert-Unchanged $preserved.a004 $a004Receipt 'A004 receipt'
Assert-Unchanged $preserved.a004_sidecar "$a004Receipt.sha256" 'A004 receipt sidecar'
[pscustomobject]@{
	receipt = $receiptPath
	receipt_bytes = (Get-Item -LiteralPath $receiptPath).Length
	receipt_sha256 = $receiptHash
	tests = '20/20'
	gemma_h0_top10_mismatches = $core.a004.gemma_top10_mismatches
	jina_h0_top10_mismatches = $core.a004.jina_top10_mismatches
	cold_h_observations = $core.a004.cold_h_observations
	cold_h_retractions = $core.a004.cold_h_retractions
	cli_runs_identical = $true
	frozen_sources_unchanged = $true
} | ConvertTo-Json -Compress
