# Builds harmonia-lack-a001, runs all checks and compares with the sealed results. -VerifyManifest only checks the files.
param([switch]$VerifyManifest)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$odin = Split-Path $here
$out = 'C:/orraea-odin-target/harmonia-lack-a001'
$manifest = Join-Path $here 'HARMONIA-LACK-A001-MANIFEST.sha256'
function Get-Files { Get-ChildItem $here -Recurse -File | Where-Object { $_.FullName -notmatch '__pycache__' -and $_.Name -notin 'HARMONIA-LACK-A001-MANIFEST.sha256', 'WORKBENCH-RECEIPT.json' } | Sort-Object FullName }
function Get-Line($f) { '{0}  {1}' -f (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLower(), $f.FullName.Substring($here.Length + 1).Replace('\', '/') }
if ($VerifyManifest) {
    $now = Get-Files | ForEach-Object { Get-Line $_ }
    $bad = @(Compare-Object @(Get-Content $manifest) @($now))
    "MANIFEST files=$(@($now).Count) mismatches=$($bad.Count)"
    exit [int]($bad.Count -gt 0)
}
function Assert-Ok($what) { if ($LASTEXITCODE -ne 0) { "FAILED $what"; exit 1 } }
$k = "-collection:kitsune=$odin/kitsune-fst/src"
New-Item -ItemType Directory -Force "$out/run" | Out-Null
odin build "$here/cli" $k -o:speed -microarch:native -vet -vet-packages:main,harmonia_lack -warnings-as-errors "-out:$out/lack.exe"; Assert-Ok 'build'
$ErrorActionPreference = 'Continue'
$t = cmd /c "odin test `"$here/tests`" `"$k`" -vet -vet-packages:harmonia_lack,lack_test -out:$out/t.exe -define:ODIN_TEST_FANCY=false -define:ODIN_TEST_THREADS=4 2>&1" | Out-String
$ErrorActionPreference = 'Stop'
if ($t -notmatch 'Finished (\d+) tests.*All tests were successful') { $t; 'FAILED tests'; exit 1 }
$tests = [int]$Matches[1]; "UNIT_TESTS=$tests"
cmd /c "$out\lack.exe practice 72 > $out\practice.txt"; Assert-Ok 'practice'
& "$out/lack.exe" judge "$out/run"; Assert-Ok 'judge'
foreach ($p in @(@("$out/practice.txt", 'practice.txt'), @("$out/run/lives.csv", 'lives.csv'))) {
    if ((Get-FileHash $p[0]).Hash -ne (Get-FileHash "$here/receipts/$($p[1])").Hash) { "FAILED $($p[1]) is not as sealed"; exit 1 }
}
'RESULTS as sealed'
cmd /c "python `"$here\oracles\tables.py`" `"$here\receipts\lives.csv`" > `"$here\receipts\tables.txt`""; Assert-Ok 'tables'
$f = python "$here/trials/planted_faults.py" $here "$out/mutants"; Assert-Ok 'planted faults'
$f | Select-Object -First 1
if ($f[0] -notmatch 'PLANTED (\d+) CAUGHT (\d+)' -or $Matches[1] -ne $Matches[2]) { $f; 'FAILED planted faults'; exit 1 }
Copy-Item "$out/mutants/faults.json" "$here/receipts/faults.json"
[IO.File]::WriteAllText("$here/HARMONIA-LACK-A001-RECEIPT.json", ([ordered]@{ package = 'harmonia-lack-a001'; standing = 'proposed, HOLD'; review = 'ai self-review only'; unit_tests = $tests; same_results_again = $true; planted_faults = [int]$Matches[1]; caught = [int]$Matches[2]; lives_sha256 = (Get-FileHash "$here/receipts/lives.csv").Hash.ToLower() } | ConvertTo-Json) + "`n")
[IO.File]::WriteAllText($manifest, ((Get-Files | ForEach-Object { Get-Line $_ }) -join "`n") + "`n")
"MANIFEST files=$(@(Get-Files).Count)"
'HARMONIA_LACK_A001_COMPLETE'
