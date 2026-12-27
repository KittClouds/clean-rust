# Builds and checks LABYRINTHIA-A002: hygiene, tests, the run twice, the independent checker, the page against the
# library, timing and the planted faults; then writes the receipt and the manifest. Stops at the first failure.
# -ManifestOnly writes the manifest again after a text or a proof was written, and refuses if a sealed program file changed.
# -Seed takes another seed for a pilot and seals nothing. Needs Odin, Python and Node.js.
param([switch]$ManifestOnly, [int]$Seed = 0x4C410200)
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$out = "C:\orraea-odin-target\labyrinthia2"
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
function Write-Manifest {
    $skip = "LABYRINTHIA-A002-MANIFEST.sha256", "WORKBENCH-RECEIPT.json"
    $lines = Get-ChildItem -File -Recurse -LiteralPath $pkg | Where-Object { $_.Name -notin $skip -and $_.FullName -notmatch '__pycache__' } | ForEach-Object { "$(Get-Sha $_.FullName)  $($_.FullName.Substring($pkg.Length + 1).Replace('\', '/'))" } | Sort-Object { $_.Substring(66) }
    [IO.File]::WriteAllText("$pkg\LABYRINTHIA-A002-MANIFEST.sha256", ($lines -join "`n") + "`n", $utf8)
    $bad = @([IO.File]::ReadAllLines("$pkg\LABYRINTHIA-A002-MANIFEST.sha256") | Where-Object { (Get-Sha "$pkg\$($_.Substring(66))") -ne $_.Substring(0, 64) }).Count
    Stop-If ($bad -ne 0) "$bad files do not match the manifest"
    "MANIFEST_FILES=$(@($lines).Count) MISMATCHES=0"
}
if ($ManifestOnly) {
    foreach ($l in [IO.File]::ReadAllLines("$pkg\LABYRINTHIA-A002-MANIFEST.sha256")) {
        $name = $l.Substring(66)
        Stop-If ($name -notmatch '\.md$|^proofs/' -and (Get-Sha "$pkg\$name") -ne $l.Substring(0, 64)) "$name changed after the run; build again"
    }
    Write-Host (Write-Manifest)
    exit 0
}

Write-Host "=== 1. HYGIENE ==="
$parent = Join-Path (Split-Path $pkg) "labyrinthia"
$changed = @([IO.File]::ReadAllLines("$parent\LABYRINTHIA-A001-MANIFEST.sha256") | Where-Object { (Get-Sha "$parent\$($_.Substring(66))") -ne $_.Substring(0, 64) }).Count
Stop-If ($changed -ne 0) "$changed files of the first tile are not as sealed"
Write-Host "FIRST_TILE_AS_SEALED=true"
$hits = [ordered]@{ float_hits = 0; do_hits = 0; div_mod_hits = 0; other_imports = 0 }
$scanned = 0
foreach ($f in Get-ChildItem -File "$pkg\src\*.odin", "$pkg\cli\*.odin") {
    $scanned++
    $n = 0
    foreach ($line in [IO.File]::ReadAllLines($f.FullName)) {
        $n++
        $found = @()
        if ($line -match '^(foreign )?import .*"([^"]+)"' -and $matches[2] -notmatch '^(core:[\w/]+|\.\./src|\.\./\.\./labyrinthia/src|system:Kernel32.lib)$') { $found += 'other_imports' }
        $code = ($line -replace '"(\\.|[^"\\])*"', '""') -replace '//.*$', ''
        if ($code -match '\b(f16|f32|f64|float)\b|(?<![\w.])\d[\d_]*\.\d|(?<![\w.])\d[\d_]*[eE][+-]?\d') { $found += 'float_hits' }
        if ($code -match '\bdo\b') { $found += 'do_hits' }
        if ($f.Directory.Name -eq 'src' -and $code -match '[/%]') { $found += 'div_mod_hits' }
        foreach ($k in $found) { $hits[$k]++; Write-Host "$k $($f.Name):${n}: $line" }
    }
}
Stop-If (($hits.Values | Measure-Object -Sum).Sum -ne 0) "hygiene"
Write-Host "HYGIENE_FILES=$scanned $(($hits.Keys | ForEach-Object { "$_=$($hits[$_])" }) -join ' ')"

Write-Host "=== 2. TESTS AND BUILD ==="
$tests = Start-Step "tests" $odin (@("test", "$pkg\tests") + $flags + "-out:$out\tests.exe")
$null = Wait-Step (Start-Step "build" $odin (@("build", "$pkg\cli") + $flags + "-define:SEED=$Seed" + "-out:$run\labyrinthia2.exe"))
$testsText = Wait-Step $tests
Stop-If ($testsText -notmatch 'Finished (\d+) tests in' -or $testsText -notmatch 'All tests were successful' -or $testsText -match 'leak|bad free') "tests"
$testCount = [int][regex]::Match($testsText, 'Finished (\d+) tests').Groups[1].Value

Write-Host "=== 3. THE RUN, TWICE ==="
$one = Start-Step "run1" "$run\labyrinthia2.exe" @("$run\run1")
$two = Start-Step "run2" "$run\labyrinthia2.exe" @("$run\run2")
$runText = Wait-Step $one
$null = Wait-Step $two
Stop-If ((Get-Sha "$run\run1\labyrinthia2_run_raw.json") -ne (Get-Sha "$run\run2\labyrinthia2_run_raw.json")) "the two runs differ"
Stop-If ($runText -notmatch 'FAILED=0 ' -or $runText -notmatch 'LEAKS=0 BAD_FREES=0') "marks"
Write-Host "RUNS_BYTE_IDENTICAL=true"

Write-Host "=== 4. CHECKS ==="
$checker = Start-Step "checker" "python" ($py + "$pkg\oracles\verify_labyrinthia2.py", "$run\run1")
$checkText = Wait-Step $checker
Stop-If ($checkText -notmatch 'MISMATCHES=0') "checker"
$pageText = Wait-Step (Start-Step "page" "python" ($py + "$pkg\trials\page_rule.py", "$run\run1" + $(if ($Seed -eq 0x4C410200) { "--fill" })))
$timingText = Wait-Step (Start-Step "timing" "$run\labyrinthia2.exe" @("$run\run1", "--timing"))
$most = ($rss.Keys | Where-Object { $_ -notin "tests", "build" } | ForEach-Object { $rss[$_] } | Measure-Object -Maximum).Maximum # those two are the compiler
Stop-If ($most -gt 512) "a program needed $most MiB"
if ($Seed -ne 0x4C410200) { Write-Host "NOT SEALED: a pilot"; exit 0 }

Write-Host "=== 5. PLANTED FAULTS ==="
$faultText = Wait-Step (Start-Step "faults" "python" ($py + "$pkg\trials\mutants.py", "$out\mutants", $odin))

Write-Host "=== 6. RECEIPT AND MANIFEST ==="
$wall = [math]::Round(((Get-Date) - $began).TotalSeconds)
Copy-Item "$run\run1\labyrinthia2_run_raw.json", "$run\run1\independent_checks.json", "$run\run1\timing.json" "$pkg\receipts\" -Force
[IO.File]::WriteAllText("$pkg\receipts\run.txt", ($runText -replace "`r`n", "`n") + "`n", $utf8)
$receipt = [ordered]@{
    parent = [ordered]@{ package = "labyrinthia-a001"; manifest_sha256 = Get-Sha "$pkg\..\labyrinthia\LABYRINTHIA-A001-MANIFEST.sha256" }
    package = "labyrinthia-a002"; campaign = "ginger-kitsune-odin-lab-v01"; authority = "proposed"; qualification = "HOLD"; review = "ai_only_self_audit"
    charter = "Owner, 2026-12-26: push it even further, with no cheating"; compiler = (& $odin version | Out-String).Trim(); build_flags = "$($flags -join ' '), bounds checks on"
    seed = $Seed; binary_sha256 = Get-Sha "$run\labyrinthia2.exe"; hygiene = $hits; hygiene_files = $scanned; tests_passed = $testCount
    run = @($runText -split "`r?`n"); runs_byte_identical = $true; run_sha256 = Get-Sha "$run\run1\labyrinthia2_run_raw.json"
    checker = @($checkText -split "`r?`n"); page = $pageText; timing = @($timingText -split "`r?`n"); planted_faults = @($faultText -split "`r?`n")
    proofs = "checked on their own, see proofs/checked.json"
    wall_seconds = $wall; peak_resident_mib = $rss
}
[IO.File]::WriteAllText("$pkg\LABYRINTHIA-A002-RECEIPT.json", (($receipt | ConvertTo-Json -Depth 8) -replace "`r`n", "`n") + "`n", $utf8)
Write-Host "$(Write-Manifest) WALL_SECONDS=$wall"
Write-Host "PEAK_RESIDENT_MIB $(($rss.Keys | ForEach-Object { "$_=$($rss[$_])" }) -join ' ')"
Write-Host "LABYRINTHIA2_BUILD_AND_VERIFY_COMPLETE=true"
