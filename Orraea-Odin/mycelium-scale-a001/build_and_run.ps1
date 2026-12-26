$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\mycelium-scale-a001\src"
$cliDir = "C:\code land\clean-rust\Orraea-Odin\mycelium-scale-a001\cli"
$outDir = "C:\orraea-odin-target\mycelium-scale-a001"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

# Static hygiene scan on src/*.odin
$srcText = (Get-ChildItem "$srcDir\*.odin" | ForEach-Object { Get-Content $_.FullName -Raw }) -join "`n"
$noComments = [regex]::Replace($srcText, "//.*", "")
$floatHits = ([regex]::Matches($noComments, "\b(f16|f32|f64|float)\b")).Count
$doHits    = ([regex]::Matches($noComments, "\bdo\b")).Count
$divHits   = ([regex]::Matches($noComments, "(?<!/)/(?!/)")).Count
$modHits   = ([regex]::Matches($noComments, "%")).Count
Write-Output "STATIC_SCAN float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $modHits -ne 0) {
    throw "Static hygiene scan failed!"
}

$exePath = "$outDir\mycelium_scale_a001.exe"
$jsonPath = "$outDir\mycelium_scale_a001_results.json"
& odin build $cliDir -out:$exePath -o:speed -vet-unused -vet-shadowing -strict-style
if ($LASTEXITCODE -ne 0) { throw "Odin build failed" }

& $exePath $jsonPath
if ($LASTEXITCODE -ne 0) { throw "Execution failed" }

& python "C:\code land\clean-rust\Orraea-Odin\mycelium-scale-a001\oracles\verify_ms1.py" $jsonPath
if ($LASTEXITCODE -ne 0) { throw "Oracle failed" }
