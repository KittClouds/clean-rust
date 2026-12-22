param(
	[string]$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe",
	[string]$Out = "C:\bionic-llm-target",
	[switch]$SkipTests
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
	if (-not $glslc) {
		throw "glslc.exe not found (set VULKAN_SDK or install KhronosGroup.VulkanSDK)"
	}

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
	Write-Output "Compiled and validated SPIR-V shaders."

	$flags = @("-o:speed", "-microarch:native", "-vet", "-vet-packages:bionic_llm,main")
	& $Odin build bench @flags "-out:$Out\bionic-llm.exe"
	if ($LASTEXITCODE -ne 0) { throw "bionic-llm build failed ($LASTEXITCODE)" }
	Write-Output "Built $Out\bionic-llm.exe"

	if (-not $SkipTests) {
		& $Odin test src -o:speed -microarch:native -vet "-vet-packages:bionic_llm" "-out:$Out\bionic-llm-tests.exe" -keep-executable
		if ($LASTEXITCODE -ne 0) { throw "bionic-llm tests failed ($LASTEXITCODE)" }
	}
} finally {
	Pop-Location
}
