param(
	[string]$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe",
	[string]$Out  = "G:\bionic-audio-a003-target"
)

$ErrorActionPreference = "Continue"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Push-Location $here
try {
	New-Item -ItemType Directory -Force $Out | Out-Null

	# Verify preserved a001 and a002 custody hashes PRE-run
	$a001Rcpt  = "G:\bionic-audio-a001-target\BIONIC-AUDIO-A001-RECEIPT.json"
	$a001Audit = "G:\bionic-audio-a001-target\GGUF-AUDIO-SCHEMA-AUDIT-A001.json"
	$a002Rcpt  = "G:\bionic-audio-a002-target\BIONIC-AUDIO-A002-RECEIPT.json"
	$exp1Rcpt  = "8c8806497c03e080a69e9f098b8acf963584dd0afa83689b2c1cdc3855e5e7ca"
	$exp1Audit = "608d48321f8d0ca7edfa0889bddf5e9da1d6deec269688ad0e1a8028e99f72f6"
	$exp2Rcpt  = "6846091a74e091b60620569814d57f0b3145f6807de592182fd0785fc240d4f4"
	if ((Get-FileHash $a001Rcpt -Algorithm SHA256).Hash.ToLower() -ne $exp1Rcpt) { throw "a001 receipt hash mismatch PRE" }
	if ((Get-FileHash $a001Audit -Algorithm SHA256).Hash.ToLower() -ne $exp1Audit) { throw "a001 audit hash mismatch PRE" }
	if ((Get-FileHash $a002Rcpt -Algorithm SHA256).Hash.ToLower() -ne $exp2Rcpt) { throw "a002 receipt hash mismatch PRE" }
	Write-Output "a001 + a002 custody hashes verified PRE."

	# Auto-detect Vulkan SDK shader compiler (glslc + spirv-val)
	$glslc = $null
	$spirvVal = $null
	$candidates = @()
	if ($env:VULKAN_SDK) { $candidates += (Join-Path $env:VULKAN_SDK "Bin") }
	if (Test-Path "C:\VulkanSDK") {
		Get-ChildItem "C:\VulkanSDK" -Directory | Sort-Object Name -Descending | ForEach-Object {
			$candidates += (Join-Path $_.FullName "Bin")
		}
	}
	foreach ($bin in $candidates) {
		if ((-not $glslc) -and (Test-Path (Join-Path $bin "glslc.exe"))) {
			$glslc = Join-Path $bin "glslc.exe"
			$sv = Join-Path $bin "spirv-val.exe"
			if (Test-Path $sv) { $spirvVal = $sv }
		}
	}
	if (-not $glslc) { throw "glslc.exe not found" }

	Write-Output "Using glslc: $glslc"
	$sdir = Join-Path $here "shaders"
	# Compile ONLY the 4 new a003 shaders so all a001/a002 .spv files stay byte-for-byte untouched!
	foreach ($name in @("geglu.comp", "rope_ext_ring.comp", "bidir_attn.comp", "breeze_sample_cfg.comp")) {
		$src = Join-Path $sdir $name
		$base = [System.IO.Path]::GetFileNameWithoutExtension($name)
		$spv = Join-Path $sdir "$base.spv"
		& $glslc --target-env=vulkan1.3 -O $src -o $spv
		if ($LASTEXITCODE -ne 0) { throw "glslc failed on $name ($LASTEXITCODE)" }
		if ($spirvVal) {
			& $spirvVal --target-env vulkan1.3 $spv
			if ($LASTEXITCODE -ne 0) { throw "spirv-val failed on $base.spv ($LASTEXITCODE)" }
		}
	}
	Write-Output "Compiled and validated 4 new a003 SPIR-V shaders (a001/a002 .spv untouched)."

	$cliExe  = Join-Path $Out "bionic-audio-a003-cli.exe"
	$testExe = Join-Path $Out "bionic-audio-a003-tests.exe"

	& $Odin build cli-a003 -o:speed -microarch:native -vet "-vet-packages:bionic_audio,main" "-out:$cliExe"
	if ($LASTEXITCODE -ne 0) { throw "CLI build failed ($LASTEXITCODE)" }

	& $Odin test src -o:speed -microarch:native -vet "-vet-packages:bionic_audio" "-define:ODIN_TEST_THREADS=1" "-out:$testExe" -keep-executable
	if ($LASTEXITCODE -ne 0) { throw "Tests failed ($LASTEXITCODE)" }

	# Verify default 1 MiB PE stack reserve (1,048,576 B) on both binaries
	$chkPy = @"
import struct, pathlib
for p in [r'$cliExe', r'$testExe']:
    b = pathlib.Path(p).read_bytes()
    pe = struct.unpack_from('<I', b, 0x3C)[0]
    assert b[pe:pe+4] == b'PE\0\0'
    opt = pe + 24
    assert struct.unpack_from('<H', b, opt)[0] == 0x20B
    stk = struct.unpack_from('<Q', b, opt + 72)[0]
    print('PE_STACK_RESERVE', pathlib.Path(p).name, '=', stk)
    assert stk == 1048576, f'Expected 1048576, got {stk}'
"@
	$chkPy | python -I -B -
	if ($LASTEXITCODE -ne 0) { throw "PE stack reserve check failed" }

	# Static hygiene scan
	$hits = Select-String -Path "$here\src\*.odin","$here\cli-a003\*.odin","$here\shaders\*.comp","$here\shaders\*.glsl" -Pattern "\bmmap\b|MapViewOfFile|CreateFileMapping|phoenix-.*-worker\.exe|cooperativeMatrix2|\bcoopmat2\b" -ErrorAction SilentlyContinue
	if ($hits) {
		$bad = $hits | Where-Object { $_.Line -notmatch "^\s*//" }
		if ($bad) {
			$bad | ForEach-Object { Write-Output "HYGIENE_HIT $($_.Path):$($_.LineNumber): $($_.Line)" }
			throw "Static hygiene check failed!"
		}
	}
	Write-Output "Static hygiene scan OK (0 forbidden calls)."

	# Double-run CLI to verify byte-identical receipt, code streams, and WAVs (BA3-G6)
	$run1 = Join-Path $Out "run1"
	$run2 = Join-Path $Out "run2"
	New-Item -ItemType Directory -Force $run1, $run2 | Out-Null

	& $cliExe --out-dir $run1
	if ($LASTEXITCODE -ne 0) { throw "CLI run1 failed ($LASTEXITCODE)" }
	& $cliExe --out-dir $run2
	if ($LASTEXITCODE -ne 0) { throw "CLI run2 failed ($LASTEXITCODE)" }

	foreach ($fn in @("BIONIC-AUDIO-A003-RECEIPT.json", "breeze2_clone_codes_a003.bin", "breeze2_clone_a003.wav", "breeze2_design_codes_a003.bin", "breeze2_design_a003.wav", "breeze2_cfg2_codes_a003.bin", "breeze2_cfg2_probe_a003.wav")) {
		$h1 = (Get-FileHash (Join-Path $run1 $fn) -Algorithm SHA256).Hash.ToLower()
		$h2 = (Get-FileHash (Join-Path $run2 $fn) -Algorithm SHA256).Hash.ToLower()
		if ($h1 -ne $h2) { throw "Determinism mismatch on $fn ($h1 vs $h2)" }
		Write-Output "IDENTICAL $fn sha256=$h1"
	}

	Copy-Item -Force "$run1\*" $Out
	$rcptHash = (Get-FileHash (Join-Path $Out "BIONIC-AUDIO-A003-RECEIPT.json") -Algorithm SHA256).Hash.ToLower()
	Set-Content -NoNewline -Encoding Ascii (Join-Path $Out "BIONIC-AUDIO-A003-RECEIPT.json.sha256") "$rcptHash  BIONIC-AUDIO-A003-RECEIPT.json`n"

	# Validate all emitted JSON files
	$valPy = @"
import json, pathlib
for fn in ['BIONIC-AUDIO-A003-RECEIPT.json', 'TIMING-SIDECAR-A003.json']:
    p = pathlib.Path(r'$Out') / fn
    json.loads(p.read_text(encoding='utf-8'))
    print('JSON_OK', fn, p.stat().st_size, 'bytes')
"@
	$valPy | python -I -B -
	if ($LASTEXITCODE -ne 0) { throw "JSON validation failed" }

	# Verify preserved a001 and a002 custody hashes POST-run
	if ((Get-FileHash $a001Rcpt -Algorithm SHA256).Hash.ToLower() -ne $exp1Rcpt) { throw "a001 receipt hash mismatch POST" }
	if ((Get-FileHash $a001Audit -Algorithm SHA256).Hash.ToLower() -ne $exp1Audit) { throw "a001 audit hash mismatch POST" }
	if ((Get-FileHash $a002Rcpt -Algorithm SHA256).Hash.ToLower() -ne $exp2Rcpt) { throw "a002 receipt hash mismatch POST" }
	Write-Output "a001 + a002 custody hashes verified POST."
	Write-Output "BUILD_A003_COMPLETE rcpt_sha256=$rcptHash"
} finally {
	Pop-Location
}
