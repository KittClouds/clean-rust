param(
	[string]$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe",
	[string]$Out  = "G:\bionic-nli-a001-target"
)

$ErrorActionPreference = "Continue"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Push-Location $here
try {
	New-Item -ItemType Directory -Force $Out | Out-Null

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
	$shaders = @(
		"embed_rmsnorm_fwht.comp",
		"skip_rmsnorm_fwht.comp",
		"fused_swiglu_fwht.comp",
		"fwht_256_inplace.comp",
		"rope_dual.comp",
		"gemm_c6b_q4_simt.comp",
		"gemm_c6b_q4_coopmat.comp",
		"gemm_q8_0.comp",
		"varlen_sliding_flash_attn.comp",
		"nli_head_softmax.comp"
	)
	foreach ($name in $shaders) {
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
	Write-Output "Compiled and validated all 10 SPIR-V shaders."

	$cliExe  = Join-Path $Out "bionic-nli-a001-cli.exe"
	$testExe = Join-Path $Out "bionic-nli-a001-tests.exe"

	& $Odin build cli -o:speed -microarch:native -vet "-vet-packages:bionic_nli,main" "-out:$cliExe"
	if ($LASTEXITCODE -ne 0) { throw "CLI build failed ($LASTEXITCODE)" }

	& $Odin test src -o:speed -microarch:native -vet "-vet-packages:bionic_nli" "-define:ODIN_TEST_THREADS=1" "-out:$testExe" -keep-executable
	if ($LASTEXITCODE -ne 0) { throw "Tests failed ($LASTEXITCODE)" }

	# Verify default 1 MiB PE stack reserve (1,048,576 B) + zero CUDA/ONNX DLL imports!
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
    low = b.lower()
    for bad in [b'nvcuda.dll', b'cublas', b'cudnn', b'onnxruntime']:
        assert bad not in low, f'Forbidden DLL string {bad} in {p}'
    print('DLL_SCAN_OK', pathlib.Path(p).name)
"@
	$chkPy | python -I -B -
	if ($LASTEXITCODE -ne 0) { throw "PE stack / DLL import check failed" }

	# Static hygiene scan
	$hits = Select-String -Path "$here\src\*.odin","$here\cli\*.odin","$here\shaders\*.comp","$here\shaders\*.glsl" -Pattern "\bmmap\b|MapViewOfFile|CreateFileMapping|cooperativeMatrix2|\bcoopmat2\b" -ErrorAction SilentlyContinue
	if ($hits) {
		$bad = $hits | Where-Object { $_.Line -notmatch "^\s*//" }
		if ($bad) {
			$bad | ForEach-Object { Write-Output "HYGIENE_HIT $($_.Path):$($_.LineNumber): $($_.Line)" }
			throw "Static hygiene check failed!"
		}
	}
	Write-Output "Static hygiene scan OK (0 forbidden calls)."

	# Double-run CLI for byte-identical receipt (BN1-G6)
	$run1 = Join-Path $Out "run1"
	$run2 = Join-Path $Out "run2"
	New-Item -ItemType Directory -Force $run1, $run2 | Out-Null

	& $cliExe --out-dir $run1
	if ($LASTEXITCODE -ne 0) { throw "CLI run1 failed ($LASTEXITCODE)" }
	& $cliExe --out-dir $run2
	if ($LASTEXITCODE -ne 0) { throw "CLI run2 failed ($LASTEXITCODE)" }

	$h1 = (Get-FileHash (Join-Path $run1 "BIONIC-NLI-A001-RECEIPT.json") -Algorithm SHA256).Hash.ToLower()
	$h2 = (Get-FileHash (Join-Path $run2 "BIONIC-NLI-A001-RECEIPT.json") -Algorithm SHA256).Hash.ToLower()
	if ($h1 -ne $h2) { throw "Determinism mismatch on BIONIC-NLI-A001-RECEIPT.json ($h1 vs $h2)" }
	Write-Output "IDENTICAL BIONIC-NLI-A001-RECEIPT.json sha256=$h1"

	Copy-Item -Force "$run1\*" $Out
	Set-Content -NoNewline -Encoding Ascii (Join-Path $Out "BIONIC-NLI-A001-RECEIPT.json.sha256") "$h1  BIONIC-NLI-A001-RECEIPT.json`n"

	$valPy = @"
import json, pathlib
for fn in ['BIONIC-NLI-A001-RECEIPT.json', 'TIMING-SIDECAR-A001.json', 'FIDELITY-AUDIT-A001.json', 'MODEL-CUSTODY-A001.json']:
    p = pathlib.Path(r'$Out') / fn
    json.loads(p.read_text(encoding='utf-8'))
    print('JSON_OK', fn, p.stat().st_size, 'bytes')
"@
	$valPy | python -I -B -
	if ($LASTEXITCODE -ne 0) { throw "JSON validation failed" }
	Write-Output "BUILD_NLI_A001_COMPLETE rcpt_sha256=$h1"
} finally {
	Pop-Location
}
