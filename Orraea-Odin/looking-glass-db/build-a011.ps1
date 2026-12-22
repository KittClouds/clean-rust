$ErrorActionPreference = 'Stop'

$packageDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = (Resolve-Path (Join-Path $packageDir '..\..')).Path
$odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$targetDir = 'G:\looking-glass-db-a011-target'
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
	a007 = @{ path = 'G:\looking-glass-db-a007-target\LOOKING-GLASS-DB-A007-RECEIPT-V04.json'; sha = 'bca7d516cca4e3210be5bc180fad8cce648f3c0568216dde54b7277b7a375477' }
	a008 = @{ path = 'G:\looking-glass-db-a008-target\LOOKING-GLASS-DB-A008-RECEIPT.json'; sha = '2b4597e583aab444e9eba78f8c69a83c8e6698c652cdd2b360ce4e6f437cc210' }
	a009 = @{ path = 'G:\looking-glass-db-a009-target\LOOKING-GLASS-DB-A009-RECEIPT.json'; sha = 'eda590588b9a19ef610bd29d3c5498fc8a8eebb49c61fa1422a266f9e568db17' }
	a010 = @{ path = 'G:\looking-glass-db-a010-target\LOOKING-GLASS-DB-A010-RECEIPT.json'; sha = '72c4ee10cfed4d1a0d211c31c54d05bfabd7afce8d0948f231330f10fca8f358' }
}

function Get-Sha256([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }
function Assert-ExactFile([string]$Path, [long]$Bytes, [string]$Sha256, [string]$Label) {
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "$Label is missing: $Path" }
	$item = Get-Item -LiteralPath $Path
	$hash = Get-Sha256 $Path
	if (($Bytes -ge 0 -and $item.Length -ne $Bytes) -or $hash -ne $Sha256) { throw "$Label differs from pin: $Path ($hash != $Sha256)" }
}
function Get-SourceSnapshot([string]$Root) {
	@(Get-ChildItem -LiteralPath $Root -Recurse -File -Filter '*.odin' | Sort-Object FullName | ForEach-Object {
		[ordered]@{ path = $_.FullName.Substring($repoRoot.Length + 1).Replace('\','/'); bytes = $_.Length; sha256 = Get-Sha256 $_.FullName }
	})
}
function Get-PeStackReserve([string]$Path) {
	$bytes = [System.IO.File]::ReadAllBytes($Path)
	$peOffset = [BitConverter]::ToInt32($bytes, 0x3c)
	if ([BitConverter]::ToUInt32($bytes, $peOffset) -ne 0x00004550) { throw "Invalid PE signature: $Path" }
	$opt = $peOffset + 24
	$magic = [BitConverter]::ToUInt16($bytes, $opt)
	if ($magic -eq 0x20b) { return [BitConverter]::ToUInt64($bytes, $opt + 72) }
	if ($magic -eq 0x10b) { return [BitConverter]::ToUInt32($bytes, $opt + 72) }
	throw "Unsupported PE optional header: $Path"
}
function Assert-ConsumerPins($Baseline) {
	if ((Get-Sha256 $lockPath) -ne $lockShaExpected) { throw 'STAGE2 lock hash mismatch' }
	$lock = Get-Content -LiteralPath $lockPath -Raw | ConvertFrom-Json
	$pinned = [System.Collections.Generic.List[object]]::new()
	foreach ($groupName in @('cbwa_v2_a007','mnemosyne_stage2a_a002_revision02','mnemosyne_stage2b_a003_revision02')) {
		foreach ($f in $lock.frozen_inputs.$groupName.files) { $pinned.Add($f) }
	}
	if ($pinned.Count -ne 68) { throw "Expected 68 frozen pins, got $($pinned.Count)" }
	foreach ($entry in $pinned) {
		if ($entry.path -match '(?i)H1|eval_final_reserved') { throw 'Forbidden H1 path in lock' }
		$n = $entry.path.Replace('/','\')
		$src = if ([System.IO.Path]::IsPathRooted($n)) { [System.IO.Path]::GetFullPath($n) } else { [System.IO.Path]::GetFullPath((Join-Path $repoRoot $n)) }
		Assert-ExactFile $src $entry.bytes $entry.sha256 "lock:$($entry.path)"
	}
	if ((Get-Sha256 $sourceBaselinePath) -ne $sourceBaselineShaExpected -or $Baseline.Count -ne 70) { throw 'Dependency baseline mismatch' }
	foreach ($entry in $Baseline) {
		$src = [System.IO.Path]::GetFullPath((Join-Path $repoRoot $entry.path))
		Assert-ExactFile $src $entry.bytes $entry.sha256 "dep:$($entry.path)"
	}
	foreach ($name in $priorReceipts.Keys) {
		Assert-ExactFile $priorReceipts[$name].path -1 $priorReceipts[$name].sha "prior:$name"
	}
}
function Invoke-Captured([string]$Exe, [string[]]$Arguments) {
	$tmpOut = [System.IO.Path]::GetTempFileName()
	$tmpErr = [System.IO.Path]::GetTempFileName()
	try {
		$quoted = foreach ($a in $Arguments) {
			if ($a -match '[\s"]') { '"' + $a.Replace('"', '\"') + '"' } else { $a }
		}
		$argStr = $quoted -join ' '
		$proc = Start-Process -FilePath $Exe -ArgumentList $argStr -NoNewWindow -PassThru `
			-RedirectStandardOutput $tmpOut -RedirectStandardError $tmpErr
		$null = $proc.Handle
		$proc.WaitForExit()
		$stdout = if (Test-Path -LiteralPath $tmpOut) { [System.IO.File]::ReadAllText($tmpOut) } else { '' }
		$stderr = if (Test-Path -LiteralPath $tmpErr) { [System.IO.File]::ReadAllText($tmpErr) } else { '' }
		[pscustomobject]@{ exit_code = $proc.ExitCode; stdout = $stdout; stderr = $stderr }
	} finally {
		Remove-Item -LiteralPath $tmpOut,$tmpErr -Force -ErrorAction SilentlyContinue
	}
}

$clock = [System.Diagnostics.Stopwatch]::StartNew()
New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
$baseline = Get-Content -LiteralPath $sourceBaselinePath -Raw | ConvertFrom-Json
Assert-ConsumerPins $baseline
Assert-ExactFile $h0Manifest 14895 $h0ManifestSha 'H0 manifest'
Assert-ExactFile $crystal 162574080 $crystalSha 'Bionic-Jina crystal'
$jinaBefore = Get-SourceSnapshot (Join-Path $orraeaOdin 'bionic-jina\src')
$thistBefore = Get-SourceSnapshot (Join-Path $orraeaOdin 'thist-space\src')

# Static hygiene scan (0 mmap / MapViewOfFile / BM25 / os.exec / temp .py).
$hygienePattern = '(?i)\bmmap\b|MapViewOfFile|BM25|\b(?:os\.exec|exec_command|createprocessw?|process\.start)\s*\('
$hygiene = @(Get-ChildItem -LiteralPath $packageDir -Recurse -File -Filter '*.odin' | Select-String -Pattern $hygienePattern)
if ($hygiene.Count -gt 0) { throw "Hygiene violations: $($hygiene.Path -join ',')" }
if (@(Get-ChildItem -LiteralPath $packageDir -Recurse -File -Filter '*.py').Count -ne 0) { throw 'Temp .py files found in package' }

# Overlay matches build-a010.ps1 exactly.
$replace = [ordered]@{}
$mnemSrc = Join-Path $orraeaOdin 'mnemosyne-bc01\src'
foreach ($name in @('a009_replay.odin','cold_h_reader_test.odin','cold_h_wire_test.odin','quotients.odin','a003_test.odin','a005_fiber_test.odin','fiber_space.odin')) { $replace[(Join-Path $mnemSrc $name)] = '' }
$replace[(Join-Path $mnemSrc 'continuation.odin')] = Join-Path $packageDir 'compat\mnemosyne-continuation.odin'
$replace[(Join-Path $mnemSrc 'hmm_interval.odin')] = Join-Path $packageDir 'compat\hmm_interval.consumer-compat.odin'
$cbwa = Join-Path $orraeaOdin 'cbwa-v2\src'
foreach ($name in @('induction_bridge_test.odin','cbwa_v25_test.odin','cbwa_v24_test.odin','cbwa_v23_test.odin','cbwa_v22_test.odin','cbwa_test.odin')) { $replace[(Join-Path $cbwa $name)] = '' }
$replace[(Join-Path $orraeaOdin 'bionic-quant\src\bionic_quant_test.odin')] = ''
$replace[(Join-Path $orraeaOdin 'pharos-substrate\src\substrate_test.odin')] = ''
$overlayPath = Join-Path $targetDir 'odin-overlay-a011-spectral.json'
[System.IO.File]::WriteAllText($overlayPath,(ConvertTo-Json -InputObject ([ordered]@{ Replace = $replace }) -Depth 6),[System.Text.UTF8Encoding]::new($false))
$common = @("-collection:kitsune=$(Join-Path $orraeaOdin 'kitsune-fst\src')","-overlay:$overlayPath",'-o:speed','-microarch:native','-vet','-vet-packages:looking_glass_db')

# Run full test suite (60 inherited + 8 new a011 = 68 tests!)
$testExe = Join-Path $targetDir 'looking-glass-db-a011-tests.exe'
$testLog = Join-Path $targetDir 'looking-glass-db-a011-tests.log'
$testRun = Invoke-Captured $odin (@('test', (Join-Path $packageDir 'src'), "-out:$testExe") + $common + @('-keep-executable'))
$testExit = $testRun.exit_code
$testText = $testRun.stdout + [Environment]::NewLine + $testRun.stderr
[System.IO.File]::WriteAllText($testLog,$testText+[Environment]::NewLine,[System.Text.UTF8Encoding]::new($false))
Write-Output $testText
if ($testExit -ne 0 -or $testText -notmatch 'All tests were successful') { throw "A011 tests failed (exit $testExit)" }
if ($testText -match '(?i)(memory leak|leaks? detected|leaks?: [1-9]|bad frees?: [1-9])') { throw 'Leak or bad free detected' }
$testStack = Get-PeStackReserve $testExe
if ($testStack -ne 1048576) { throw "Test PE stack reserve != 1 MiB: $testStack" }

# Build dedicated Spectral CLI on default 1 MiB stack.
$cliExe = Join-Path $targetDir 'looking-glass-db-a011-cli.exe'
$cliBuild = Invoke-Captured $odin (@('build', (Join-Path $packageDir 'cli-a011-spectral'), "-out:$cliExe") + $common)
if ($cliBuild.exit_code -ne 0) { throw "A011 CLI build failed (exit $($cliBuild.exit_code)):`n$($cliBuild.stdout)`n$($cliBuild.stderr)" }
$cliStack = Get-PeStackReserve $cliExe
if ($cliStack -ne 1048576) { throw "CLI PE stack reserve != 1 MiB: $cliStack" }

# Two independent runs for byte-identical LOOKING-GLASS-DB-A011-RECEIPT.json (+ timing sidecar).
$workDir1 = Join-Path $targetDir 'spectral-run-1'
$workDir2 = Join-Path $targetDir 'spectral-run-2'
New-Item -ItemType Directory -Path $workDir1, $workDir2 -Force | Out-Null
$timingPath = Join-Path $targetDir 'TIMING-SIDECAR-A011.json'
$run1 = Invoke-Captured $cliExe @('--output-dir', $workDir1, '--timing-out', $timingPath)
if ($run1.exit_code -ne 0) { throw "CLI run 1 failed ($($run1.exit_code)): $($run1.stderr)$($run1.stdout)" }
$run2 = Invoke-Captured $cliExe @('--output-dir', $workDir2)
if ($run2.exit_code -ne 0) { throw "CLI run 2 failed ($($run2.exit_code)): $($run2.stderr)$($run2.stdout)" }

$receiptPath = Join-Path $targetDir 'LOOKING-GLASS-DB-A011-RECEIPT.json'
$receiptRun1Path = Join-Path $targetDir 'LOOKING-GLASS-DB-A011-RECEIPT-RUN1.json'
[System.IO.File]::WriteAllText($receiptRun1Path, $run1.stdout, [System.Text.UTF8Encoding]::new($false))
[System.IO.File]::WriteAllText($receiptPath, $run2.stdout, [System.Text.UTF8Encoding]::new($false))
$sha1 = Get-Sha256 $receiptRun1Path
$sha2 = Get-Sha256 $receiptPath
if ($sha1 -ne $sha2) { throw "Determinism mismatch: run1=$sha1 run2=$sha2" }
[System.IO.File]::WriteAllText("$receiptPath.sha256", "$sha2  LOOKING-GLASS-DB-A011-RECEIPT.json`n", [System.Text.UTF8Encoding]::new($false))

# Post-build custody checks
Assert-ConsumerPins $baseline
$jinaAfter = Get-SourceSnapshot (Join-Path $orraeaOdin 'bionic-jina\src')
$thistAfter = Get-SourceSnapshot (Join-Path $orraeaOdin 'thist-space\src')
if ((ConvertTo-Json -InputObject $jinaBefore -Depth 5 -Compress) -cne (ConvertTo-Json -InputObject $jinaAfter -Depth 5 -Compress)) { throw 'bionic-jina changed!' }
if ((ConvertTo-Json -InputObject $thistBefore -Depth 5 -Compress) -cne (ConvertTo-Json -InputObject $thistAfter -Depth 5 -Compress)) { throw 'thist-space changed!' }

$clock.Stop()
Write-Output "A11 BUILD/TESTS/CLI EXIT 0 | receipt_sha256=$sha2 | test_stack=$testStack | cli_stack=$cliStack | elapsed_s=$([math]::Round($clock.Elapsed.TotalSeconds, 3))"
Write-Output $run2.stdout
