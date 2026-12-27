# Builds and checks BC-GOLDENTIMEGEL-A00: hygiene, tests, the whole judging once more (it must come out byte for byte as in receipts\judging), the two
# oracles, the page and the planted mistakes; then writes the receipt and the manifest. Stops at the first failure. About five minutes.
# -ManifestOnly writes the manifest again after a text was written, and refuses if anything else changed. Needs Odin, Python and Node.js.
param([switch]$ManifestOnly)
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$out = "C:\orraea-odin-target\goldentimegel"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$flags = "-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors"
$kitsune = "-collection:kitsune=$(Split-Path $pkg)\kitsune-fst\src" # the TwinTsugi donor, used by the tests only, needs it
$utf8 = New-Object Text.UTF8Encoding $false
$began = Get-Date
$manifest = "$pkg\BC-GOLDENTIMEGEL-A00-MANIFEST.sha256"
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
$rss = [ordered]@{}
function Start-Step([string]$name, [string]$file, [string[]]$arguments) {
    $quoted = $arguments | ForEach-Object { if ($_ -match ' ') { "`"$_`"" } else { $_ } }
    $how = @{ FilePath = $file; NoNewWindow = $true; PassThru = $true; RedirectStandardOutput = "$out\again\$name"; RedirectStandardError = "$out\again\$name.err" }
    if ($quoted) { $how.ArgumentList = $quoted }
    $p = Start-Process @how
    $null = $p.Handle
    @{ name = $name; p = $p }
}
function Wait-Step($step) {
    $step.p.WaitForExit()
    $rss[$step.name] = [math]::Round([Peak]::Of($step.p.Handle) / 1MB, 1)
    $text = ([IO.File]::ReadAllText("$out\again\$($step.name)") + [IO.File]::ReadAllText("$out\again\$($step.name).err")).Trim()
    Stop-If ($step.p.ExitCode -ne 0) "$($step.name) ended with $($step.p.ExitCode): $text"
    $text
}
function Write-Manifest {
    $skip = "BC-GOLDENTIMEGEL-A00-MANIFEST.sha256", "WORKBENCH-RECEIPT.json"
    $lines = Get-ChildItem -File -Recurse -LiteralPath $pkg | Where-Object { $_.Name -notin $skip -and $_.FullName -notmatch '__pycache__' } | ForEach-Object { "$(Get-Sha $_.FullName)  $($_.FullName.Substring($pkg.Length + 1).Replace('\', '/'))" } | Sort-Object { $_.Substring(66) }
    [IO.File]::WriteAllText($manifest, ($lines -join "`n") + "`n", $utf8)
    "MANIFEST_FILES=$(@($lines).Count)"
}
if ($ManifestOnly) {
    foreach ($l in [IO.File]::ReadAllLines($manifest)) { Stop-If ($l -notmatch '(README|INSPECTION-AND-CLEANUP)\.md$' -and (Get-Sha "$pkg\$($l.Substring(66))") -ne $l.Substring(0, 64)) "$($l.Substring(66)) changed after the run; build again" }
    Write-Host (Write-Manifest)
    exit 0
}
New-Item -ItemType Directory -Force -Path "$out\again" | Out-Null

foreach ($l in [IO.File]::ReadAllLines("$pkg\receipts\before-the-judging.sha256")) { Stop-If ((Get-Sha "$pkg\$($l.Substring(66))") -ne $l.Substring(0, 64)) "$($l.Substring(66)) is not what was judged" }
Write-Host "AS_JUDGED=true"
$hits = [ordered]@{ floats = 0; do_ = 0; division = 0; other_imports = 0 }
foreach ($f in Get-ChildItem -File "$pkg\src\*.odin") { foreach ($line in [IO.File]::ReadAllLines($f.FullName)) {
    if ($line -match '^import .*"([^"]+)"' -and $matches[1] -notmatch '^core:') { $hits.other_imports++ }
    $code = ($line -replace '"(\\.|[^"\\])*"', '""') -replace '//.*$', ''
    if ($code -match '\b(f16|f32|f64)\b|(?<![\w.])\d[\d_]*\.\d') { $hits.floats++ }
    if ($code -match '\bdo\b') { $hits.do_++ }
    if ($code -match '[/%]') { $hits.division++ }
} }
Stop-If (($hits.Values | Measure-Object -Sum).Sum -ne 0) "hygiene: $($hits | ConvertTo-Json -Compress)"
$t = Start-Step "tests.txt" $odin (@("test", "$pkg\tests", $kitsune) + $flags + "-out:$out\tests.exe")
$b = Start-Step "build.txt" $odin (@("build", "$pkg\cli") + $flags + "-out:$out\golden.exe")
$s = Start-Step "speak_build.txt" $odin (@("build", "$pkg\oracles\speak") + $flags + "-out:$out\speak.exe")
$testsText = Wait-Step $t; $null = Wait-Step $b; $null = Wait-Step $s
Stop-If ($testsText -notmatch 'Finished (\d+) tests' -or $testsText -notmatch 'All tests were successful' -or $testsText -match 'leak|bad free') "tests: $testsText"
$testCount = [int][regex]::Match($testsText, 'Finished (\d+) tests').Groups[1].Value
Write-Host "TESTS=$testCount"

$null = Wait-Step (Start-Step "said.txt" "$out\speak.exe" @())
& python "$pkg\demo\make_page.py"
$o1 = Start-Step "no_mistakes.txt" "python" @("-I", "-B", "$pkg\oracles\no_mistakes.py", "$out\again\said.txt")
$o2 = Start-Step "page_replay.txt" "node" @("$pkg\oracles\page_replay.js", "$out\again\said.txt")
$oracle = Wait-Step $o1; $page = Wait-Step $o2
Write-Host $oracle; Write-Host $page

# The judging once more, four at a time. `price` measures time and is not compared.
$files = Get-ChildItem -File "$pkg\receipts\judging\*.csv" | Where-Object { $_.Name -notmatch '^price' } | Sort-Object { if ($_.Name -match '^(full-7|life-7|thin-7|life-6)') { 0 } else { 1 } }
$running = New-Object Collections.ArrayList
foreach ($f in $files) {
    while ($running.Count -ge 4) { $done = @($running | Where-Object { $_.p.HasExited }); foreach ($d in $done) { $null = Wait-Step $d; $running.Remove($d) }; Start-Sleep -Milliseconds 50 }
    $null = $running.Add((Start-Step $f.Name "$out\golden.exe" ($f.BaseName -split '-')))
}
foreach ($d in @($running)) { $null = Wait-Step $d }
foreach ($f in $files) { Stop-If ((Get-Sha $f.FullName) -ne (Get-Sha "$out\again\$($f.Name)")) "$($f.Name) came out differently" }
$peak = ($rss.Keys | Where-Object { $_ -match 'csv$' } | ForEach-Object { $rss[$_] } | Measure-Object -Maximum).Maximum
Write-Host "JUDGING_TWICE_THE_SAME=$(@($files).Count) PEAK_MIB=$peak"

$faults = Wait-Step (Start-Step "faults.txt" "python" @("-B", "$pkg\oracles\plant_faults.py", "$out\faults", "$pkg\receipts\faults.json"))
Write-Host $faults
$wall = [math]::Round(((Get-Date) - $began).TotalSeconds)
$rows = Get-Content -Raw "$pkg\receipts\faults.json" | ConvertFrom-Json
$receipt = [ordered]@{
    package = "bc-goldentimegel-a00"; campaign = "ginger-kitsune-odin-lab-v01"; authority = "proposed"; qualification = "HOLD"; review = "ai_only_self_audit"
    charter = "Owner, 2026-12-26: BC-GoldenTimeGel-a00, base camp"; compiler = (& $odin version | Out-String).Trim(); flags = "$($flags -join ' '), bounds checks on"
    marks = [ordered]@{ J1 = "pass"; J2 = "pass"; J3 = "pass"; J4 = "FAIL at side 128 (pass at 32 and 64)"; J5 = "pass"; J6 = "pass"; J7 = "pass"; J8 = "reported, not judged" }
    hygiene = $hits; tests = $testCount; python_oracle = $oracle; page = $page; gates_run_twice_the_same = @($files).Count; peak_mib = $peak
    planted = @($rows).Count; noticed = @($rows | Where-Object { $_.noticed_by -ne "NOBODY" }).Count
    golden_sha256 = Get-Sha "$out\golden.exe"; lean = "proofs/every_leap.lean, proofs/checked.json"; wall_seconds = $wall
}
[IO.File]::WriteAllText("$pkg\BC-GOLDENTIMEGEL-A00-RECEIPT.json", (($receipt | ConvertTo-Json -Depth 6) -replace "`r`n", "`n") + "`n", $utf8)
Write-Host "$(Write-Manifest) SECONDS=$wall COMPLETE=true"
