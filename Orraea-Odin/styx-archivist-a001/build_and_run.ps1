$ErrorActionPreference = "Stop"
$srcDir = "C:\code land\clean-rust\Orraea-Odin\styx-archivist-a001\src"
$cliDir = "C:\code land\clean-rust\Orraea-Odin\styx-archivist-a001\cli"
$outDir = "C:\orraea-odin-target\styx-archivist-a001"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$srcText = (Get-ChildItem "$srcDir\*.odin" | ForEach-Object { Get-Content $_.FullName -Raw }) -join "`n"
$noComments = [regex]::Replace($srcText, "//.*", "")
$noStrings  = [regex]::Replace($noComments, '"[^"]*"', '""')
$floatHits = ([regex]::Matches($noStrings, "\b(f16|f32|f64|float)\b")).Count
$doHits    = ([regex]::Matches($noStrings, "\bdo\b")).Count
$divHits   = ([regex]::Matches($noStrings, "(?<!/)/(?!/)")).Count
$modHits   = ([regex]::Matches($noStrings, "%")).Count
Write-Output "STATIC_SCAN float_hits=$floatHits do_hits=$doHits src_div_hits=$divHits src_mod_hits=$modHits"
if ($floatHits -ne 0 -or $doHits -ne 0 -or $divHits -ne 0 -or $modHits -ne 0) {
    throw "Static hygiene scan failed!"
}

$exePath = "$outDir\styx_archivist_a001.exe"
$jsonPath = "$outDir\styx_results.json"
& odin build $cliDir -out:$exePath -o:speed -collection:kitsune="C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src" -vet-unused -vet-shadowing -strict-style
if ($LASTEXITCODE -ne 0) { throw "Odin build failed" }

& $exePath $jsonPath
if ($LASTEXITCODE -ne 0) { throw "Execution failed" }

& python "C:\code land\clean-rust\Orraea-Odin\styx-archivist-a001\oracles\verify_styx.py" $jsonPath
if ($LASTEXITCODE -ne 0) { throw "Oracle failed" }
