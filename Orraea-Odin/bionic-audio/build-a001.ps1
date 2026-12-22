param(
	[string]$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe",
	[string]$Out  = "G:\bionic-audio-a001-target"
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
	if (-not $glslc) {
		$cmd = Get-Command glslc.exe -ErrorAction SilentlyContinue
		if ($cmd) { $glslc = $cmd.Source }
	}
	if (-not $glslc) { throw "glslc.exe not found" }

	Write-Output "Using glslc: $glslc"
	$sdir = Join-Path $here "shaders"
	Get-ChildItem "$sdir\*.comp" | Sort-Object Name | ForEach-Object {
		$spv = Join-Path $sdir "$($_.BaseName).spv"
		& $glslc --target-env=vulkan1.3 -O $_.FullName -o $spv
		if ($LASTEXITCODE -ne 0) { throw "glslc failed on $($_.Name) ($LASTEXITCODE)" }
		if ($spirvVal) {
			& $spirvVal --target-env vulkan1.3 $spv
			if ($LASTEXITCODE -ne 0) { throw "spirv-val failed on $($_.BaseName).spv ($LASTEXITCODE)" }
		}
	}
	Write-Output "Compiled and validated all SPIR-V shaders."

	$cliExe  = Join-Path $Out "bionic-audio-a001-cli.exe"
	$testExe = Join-Path $Out "bionic-audio-a001-tests.exe"

	& $Odin build cli -o:speed -microarch:native -vet "-vet-packages:bionic_audio,main" "-out:$cliExe"
	if ($LASTEXITCODE -ne 0) { throw "CLI build failed ($LASTEXITCODE)" }

	& $Odin test src -o:speed -microarch:native -vet "-vet-packages:bionic_audio" "-define:ODIN_TEST_THREADS=1" "-out:$testExe" -keep-executable
	if ($LASTEXITCODE -ne 0) { throw "Tests failed ($LASTEXITCODE)" }

	# Verify default 1 MiB PE stack reserve (1,048,576 B) on both binaries
	python -I -B -c "
import struct, pathlib, sys
for p in [r'$cliExe', r'$testExe']:
    b = pathlib.Path(p).read_bytes()
    pe = struct.unpack_from('<I', b, 0x3C)[0]
    assert b[pe:pe+4] == b'PE\0\0'
    opt = pe + 24
    magic = struct.unpack_from('<H', b, opt)[0]
    assert magic == 0x20B, hex(magic)
    stk = struct.unpack_from('<Q', b, opt + 72)[0]
    print(f'PE_STACK_RESERVE {pathlib.Path(p).name} = {stk}')
    assert stk == 1048576, f'Expected 1048576, got {stk}'
"
	if ($LASTEXITCODE -ne 0) { throw "PE stack reserve check failed" }

	# Static hygiene scan: zero mmap / MapViewOfFile / CreateFileMapping / coopmat2 / worker exe spawns
	$hits = Select-String -Path "$here\src\*.odin","$here\cli\*.odin","$here\shaders\*.comp","$here\shaders\*.glsl" -Pattern "\bmmap\b|MapViewOfFile|CreateFileMapping|phoenix-.*-worker\.exe|cooperativeMatrix2|\bcoopmat2\b" -ErrorAction SilentlyContinue
	if ($hits) {
		$hits | ForEach-Object { Write-Output "HYGIENE_HIT $($_.Path):$($_.LineNumber): $($_.Line)" }
		# Allow comment mentions only
		$bad = $hits | Where-Object { $_.Line -notmatch "^\s*//" }
		if ($bad) { throw "Static hygiene check failed!" }
	}
	Write-Output "Static hygiene scan OK (0 forbidden calls)."

	# Double-run CLI to verify byte-identical receipt & streamed WAV (BA1-G6)
	$run1 = Join-Path $Out "run1"
	$run2 = Join-Path $Out "run2"
	New-Item -ItemType Directory -Force $run1, $run2 | Out-Null

	& $cliExe --out-dir $run1
	if ($LASTEXITCODE -ne 0) { throw "CLI run1 failed ($LASTEXITCODE)" }
	& $cliExe --out-dir $run2
	if ($LASTEXITCODE -ne 0) { throw "CLI run2 failed ($LASTEXITCODE)" }

	foreach ($fn in @("BIONIC-AUDIO-A001-RECEIPT.json", "reconstructed_voice_a001_streamed.wav", "GGUF-AUDIO-SCHEMA-AUDIT-A001.json")) {
		$h1 = (Get-FileHash (Join-Path $run1 $fn) -Algorithm SHA256).Hash.ToLower()
		$h2 = (Get-FileHash (Join-Path $run2 $fn) -Algorithm SHA256).Hash.ToLower()
		if ($h1 -ne $h2) { throw "Determinism mismatch on $fn ($h1 vs $h2)" }
		Write-Output "IDENTICAL $fn sha256=$h1"
	}

	Copy-Item -Force "$run1\*" $Out
	$rcptHash = (Get-FileHash (Join-Path $Out "BIONIC-AUDIO-A001-RECEIPT.json") -Algorithm SHA256).Hash.ToLower()
	Set-Content -NoNewline -Encoding Ascii (Join-Path $Out "BIONIC-AUDIO-A001-RECEIPT.json.sha256") "$rcptHash  BIONIC-AUDIO-A001-RECEIPT.json`n"
	Write-Output "BUILD_A001_COMPLETE rcpt_sha256=$rcptHash"
} finally {
	Pop-Location
}
