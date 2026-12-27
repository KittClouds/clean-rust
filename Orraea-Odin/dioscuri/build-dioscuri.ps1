# Builds and checks DIOSCURI-A001: hygiene, tests, boxes for all functions of the tiles, the survey, the hunt twice, the independent
# checker, the marks, the page and the planted faults; then writes the receipt and the manifest. Stops at the first failure.
# The survey has a time limit and so depends on how busy the computer is; the one that counts is kept in receipts/survey.json. -NewSurvey makes another.
# -ManifestOnly writes the manifest again after README.md or INSPECTION-AND-CLEANUP.md were written, and refuses if a sealed program file changed.
# -SkipFaults leaves the planted faults out and seals nothing. -Seed takes another seed for a pilot and seals nothing. Needs Odin and Python.
param([switch]$SkipFaults, [switch]$ManifestOnly, [switch]$NewSurvey, [int]$Seed = 0x44490100)
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$house = Split-Path $pkg
$out = "C:\orraea-odin-target\dioscuri"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$flags = "-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors"
$began = Get-Date
$utf8 = New-Object Text.UTF8Encoding $false
$run = "$out\seed_$Seed"
New-Item -ItemType Directory -Force -Path $run | Out-Null
$py = "-I", "-B"

Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public static class Peak {
  [StructLayout(LayoutKind.Sequential)] public struct Memory { public uint Size, Faults; public UIntPtr PeakWorkingSet, WorkingSet, A, B, C, D, Pagefile, PeakPagefile; }
  [DllImport("psapi.dll")] static extern bool GetProcessMemoryInfo(IntPtr p, out Memory m, uint n);
  public static ulong Of(IntPtr p) { Memory m; uint n = (uint)Marshal.SizeOf(typeof(Memory)); return GetProcessMemoryInfo(p, out m, n) ? m.PeakWorkingSet.ToUInt64() : 0; }
}
"@
function Get-Sha([string]$path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLower() }
function Stop-If([bool]$bad, [string]$why) { if ($bad) { Write-Host "FAILED: $why"; exit 1 } }
$rss = [ordered]@{} # peak resident MiB of each program started here; its own children are not in it
function Start-Step([string]$name, [string]$file, [string[]]$arguments) {
    $quoted = $arguments | ForEach-Object { if ($_ -match ' ') { "`"$_`"" } else { $_ } }
    $p = Start-Process -FilePath $file -ArgumentList $quoted -NoNewWindow -PassThru -RedirectStandardOutput "$out\$name.txt" -RedirectStandardError "$out\$name.err.txt"
    $null = $p.Handle # keeps the exit code readable
    @{ name = $name; p = $p }
}
function Wait-Step($step) {
    $step.p.WaitForExit()
    $rss[$step.name] = [math]::Round([Peak]::Of($step.p.Handle) / 1MB, 1)
    $text = ([IO.File]::ReadAllText("$out\$($step.name).txt") + [IO.File]::ReadAllText("$out\$($step.name).err.txt")).Trim()
    if ($text) { Write-Host $text }
    Stop-If ($step.p.ExitCode -ne 0) "$($step.name) ended with $($step.p.ExitCode)"
    $text
}
function Build-Hunt([string]$name) {
    Wait-Step (Start-Step $name $odin (@("build", "$pkg\cli") + $flags + "-vet-packages:main,dioscuri" + "-collection:house=$house" + "-collection:packs=$out\packs" + "-collection:work=$run" + "-define:SEED=$Seed" + "-out:$run\hunt.exe"))
}

function Write-Manifest {
    $skip = "DIOSCURI-A001-MANIFEST.sha256", "WORKBENCH-RECEIPT.json"
    $lines = Get-ChildItem -File -Recurse -LiteralPath $pkg | Where-Object { $_.Name -notin $skip -and $_.FullName -notmatch '__pycache__' } | ForEach-Object { "$(Get-Sha $_.FullName)  $($_.FullName.Substring($pkg.Length + 1).Replace('\', '/'))" } | Sort-Object { $_.Substring(66) }
    [IO.File]::WriteAllText("$pkg\DIOSCURI-A001-MANIFEST.sha256", ($lines -join "`n") + "`n", $utf8)
    $bad = @([IO.File]::ReadAllLines("$pkg\DIOSCURI-A001-MANIFEST.sha256") | Where-Object { (Get-Sha "$pkg\$($_.Substring(66))") -ne $_.Substring(0, 64) }).Count
    Stop-If ($bad -ne 0) "$bad files do not match the manifest"
    "MANIFEST_FILES=$(@($lines).Count) MISMATCHES=0"
}
if ($ManifestOnly) {
    foreach ($l in [IO.File]::ReadAllLines("$pkg\DIOSCURI-A001-MANIFEST.sha256")) {
        $name = $l.Substring(66)
        Stop-If ($name -notmatch '\.md$' -and (Get-Sha "$pkg\$name") -ne $l.Substring(0, 64)) "$name changed after the run; build again"
    }
    Write-Host (Write-Manifest)
    exit 0
}

Write-Host "=== 1. HYGIENE ==="
$hits = [ordered]@{ float_hits = 0; do_hits = 0; div_mod_hits = 0; other_imports = 0 }
$scanned = 0
foreach ($f in Get-ChildItem -File "$pkg\src\*.odin", "$pkg\cli\*.odin", "$pkg\planted\*.odin") {
    $scanned++
    $n = 0
    foreach ($line in [IO.File]::ReadAllLines($f.FullName)) {
        $n++
        $found = @()
        if ($line -match '^(foreign )?import .*"([^"]+)"' -and $matches[2] -notmatch '^(core:[\w/]+|\.\./src|\.\./\.\./mimesis/src|work:table)$') { $found += 'other_imports' }
        $code = ($line -replace '"(\\.|[^"\\])*"', '""') -replace '//.*$', ''
        if ($code -match '\b(f16|f32|f64|float)\b|(?<![\w.])\d[\d_]*\.\d|(?<![\w.])\d[\d_]*[eE][+-]?\d') { $found += 'float_hits' }
        if ($code -match '\bdo\b') { $found += 'do_hits' }
        if ($f.Directory.Name -eq 'src' -and $code -match '[/%]') { $found += 'div_mod_hits' }
        foreach ($k in $found) { $hits[$k]++; Write-Host "$k $($f.Name):${n}: $line" }
    }
}
Stop-If (($hits.Values | Measure-Object -Sum).Sum -ne 0) "hygiene"
Write-Host "HYGIENE_FILES=$scanned $(($hits.Keys | ForEach-Object { "$_=$($hits[$_])" }) -join ' ')"

Write-Host "=== 2. TESTS, AND A BOX FOR EVERY FUNCTION ==="
$tests = Start-Step "tests" $odin (@("test", "$pkg\tests") + $flags + "-vet-packages:dioscuri_test,dioscuri" + "-out:$out\tests.exe")
$scanText = Wait-Step (Start-Step "scan" "python" ($py + "$pkg\tools\scan.py", $house, "$out\functions.json", "$pkg\planted"))
$boxText = Wait-Step (Start-Step "boxes" "python" ($py + "$pkg\tools\box.py", $house, "$out\functions.json", $out, $odin))
$testsText = Wait-Step $tests
Stop-If ($testsText -notmatch 'Finished (\d+) tests in' -or $testsText -notmatch 'All tests were successful' -or $testsText -match 'leak|bad free') "tests"
$testCount = [int][regex]::Match($testsText, 'Finished (\d+) tests').Groups[1].Value

Write-Host "=== 3. SURVEY ==="
$saved = "$pkg\receipts\survey.json"
$surveyText = "taken from receipts/survey.json"
$known = -not $NewSurvey -and $Seed -eq 0x44490100 -and (Test-Path $saved)
Stop-If ($known -and (Get-Sha "$out\boxed.json") -ne "4133bf431a1cb3337182f5c18be4d87507af7dd3250ce516154c1815c8691fc7") "the tiles are not the ones of the saved survey; use -NewSurvey"
if ($known) { Copy-Item $saved "$run\safe.json" -Force } elseif (Test-Path "$run\safe.json") { Remove-Item "$run\safe.json" }
if (-not $known) {
    $null = Wait-Step (Start-Step "table1" "python" ($py + "$pkg\tools\box.py", $house, "-", $out, $odin, "--table", $run))
    $null = Build-Hunt "build1"
    $surveyText = Wait-Step (Start-Step "survey" "python" ($py + "$pkg\tools\survey.py", "$run\hunt.exe", "$out\boxed.json", "$run\safe.json"))
}
$null = Wait-Step (Start-Step "table2" "python" ($py + "$pkg\tools\box.py", $house, "-", $out, $odin, "--table", $run))
$null = Build-Hunt "build2"

Write-Host "=== 4. THE HUNT, TWICE ==="
$run1 = Wait-Step (Start-Step "run1" "$run\hunt.exe" @("$run\run1"))
$null = Wait-Step (Start-Step "run2" "$run\hunt.exe" @("$run\run2"))
Stop-If ((Get-Sha "$run\run1\hunt_raw.json") -ne (Get-Sha "$run\run2\hunt_raw.json")) "the two runs differ"
Write-Host "RUNS_BYTE_IDENTICAL=true"
$checker = Start-Step "checker" "python" ($py + "$pkg\oracles\verify_dioscuri.py", "$run\run1", "$out\boxed.json")
$marksText = Wait-Step (Start-Step "marks" "python" ($py + "$pkg\tools\marks.py", "$out\boxed.json", "$run\run1", "$pkg\trials\read_by_eye.txt", $house))
$checkText = Wait-Step $checker
Stop-If ($checkText -notmatch 'OWN_VERSIONS=24 .*MISMATCHES=0$') "checker"
$most = ($rss.Keys | Where-Object { $_ -notin "tests", "build1", "build2" } | ForEach-Object { $rss[$_] } | Measure-Object -Maximum).Maximum # those three are the compiler
Stop-If ($most -gt 512) "a program needed $most MiB"
$pageText = Wait-Step (Start-Step "page" "python" ($py + "$pkg\tools\page.py", "$out\boxed.json", "$run\run1", "$run\dioscuri.html"))
if ($SkipFaults -or $Seed -ne 0x44490100) { Write-Host "NOT SEALED: a pilot, or the planted faults were left out"; exit 0 }

Write-Host "=== 5. PLANTED FAULTS ==="
$faultText = Wait-Step (Start-Step "faults" "python" ($py + "$pkg\trials\mutants.py", "$out\mutants", $odin))
$againText = Wait-Step (Start-Step "house" "python" ($py + "$pkg\tools\marks.py", "--house", "$out\boxed.json", $house))

Write-Host "=== 6. RECEIPT AND MANIFEST ==="
$wall = [math]::Round(((Get-Date) - $began).TotalSeconds)
New-Item -ItemType Directory -Force -Path "$pkg\receipts", "$pkg\demo" | Out-Null
Copy-Item "$run\dioscuri.html" "$pkg\demo\dioscuri.html" -Force
Copy-Item "$run\run1\hunt_raw.json", "$run\run1\independent_checks.json", "$run\run1\marks.json" "$pkg\receipts\" -Force
Copy-Item "$out\boxed.json" "$pkg\receipts\functions.json" -Force
$marks = [IO.File]::ReadAllText("$run\run1\marks.json") | ConvertFrom-Json
$receipt = [ordered]@{
    package = "dioscuri-a001"; campaign = "ginger-kitsune-odin-lab-v01"; authority = "proposed"; qualification = "HOLD"; review = "ai_only_self_audit"
    charter = "Owner, 2026-12-26: yes, go find them (twins among all the tiles)"; compiler = (& $odin version | Out-String).Trim(); build_flags = "$($flags -join ' '), bounds checks on"
    seed = $Seed; binary_sha256 = Get-Sha "$run\hunt.exe"; hygiene = $hits; hygiene_files = $scanned; tests_passed = $testCount
    scan = @($scanText -split "`r?`n"); boxes = @($boxText -split "`r?`n"); survey = $surveyText; hunt = @($run1 -split "`r?`n")
    runs_byte_identical = $true; run_sha256 = Get-Sha "$run\run1\hunt_raw.json"; functions_sha256 = Get-Sha "$out\boxed.json"; safe_sha256 = Get-Sha "$run\safe.json"
    marks = $marks; checker = $checkText; page = $pageText; planted_faults = @($faultText -split "`r?`n"); house_afterwards = $againText
    wall_seconds = $wall; peak_resident_mib = $rss
}
[IO.File]::WriteAllText("$pkg\DIOSCURI-A001-RECEIPT.json", (($receipt | ConvertTo-Json -Depth 8) -replace "`r`n", "`n") + "`n", $utf8)
Write-Host "$(Write-Manifest) WALL_SECONDS=$wall"
Write-Host "PEAK_RESIDENT_MIB $(($rss.Keys | ForEach-Object { "$_=$($rss[$_])" }) -join ' ')"
Write-Host "DIOSCURI_BUILD_AND_VERIFY_COMPLETE=true"
