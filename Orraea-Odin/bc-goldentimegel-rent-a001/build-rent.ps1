# Builds and checks BC-GOLDENTIMEGEL-RENT-A001: hygiene, tests, the whole judging once more (it must come out byte for byte as in receipts\judging), the
# second voices, the page and the planted mistakes; then writes the receipt and the manifest. Stops at the first failure. About half an hour.
# -ManifestOnly writes the manifest again after a text was written, and refuses if anything else changed. Needs Odin, Python and Node.js.
param([switch]$ManifestOnly)
$ErrorActionPreference = "Stop"
$pkg = $PSScriptRoot
$out = "C:\orraea-odin-target\rent\build"
$odin = "C:\Tools\Odin\dev-2026-12\odin.exe"
$flags = "-o:speed", "-microarch:native", "-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors"
$utf8 = New-Object Text.UTF8Encoding $false
$began = Get-Date
$manifest = "$pkg\BC-GOLDENTIMEGEL-RENT-A001-MANIFEST.sha256"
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
    $skip = "BC-GOLDENTIMEGEL-RENT-A001-MANIFEST.sha256", "WORKBENCH-RECEIPT.json"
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
    if ($line -match '^import .*"([^"]+)"' -and $matches[1] -notmatch '^(core:|\.\./\.\./bc-goldentimegel-a0[03]/src$)') { $hits.other_imports++ }
    $code = ($line -replace '"(\\.|[^"\\])*"', '""') -replace '//.*$', ''
    if ($code -match '\b(f16|f32|f64)\b|(?<![\w.])\d[\d_]*\.\d') { $hits.floats++ }
    if ($code -match '\bdo\b') { $hits.do_++ }
    if ($code -match '[/%]') { $hits.division++ }
} }
Stop-If (($hits.Values | Measure-Object -Sum).Sum -ne 0) "hygiene: $($hits | ConvertTo-Json -Compress)"
$t = Start-Step "tests.txt" $odin (@("test", "$pkg\tests") + $flags + "-out:$out\tests.exe")
$b = Start-Step "build.txt" $odin (@("build", "$pkg\cli") + $flags + "-out:$out\rent.exe")
$testsText = Wait-Step $t; $null = Wait-Step $b
Stop-If ($testsText -notmatch 'Finished (\d+) tests' -or $testsText -notmatch 'All tests were successful' -or $testsText -match 'leak|bad free') "tests: $testsText"
$testCount = [int][regex]::Match($testsText, 'Finished (\d+) tests').Groups[1].Value
Write-Host "TESTS=$testCount"

# The second voice lives a quarter of the first life of parts one and two of the judging, and part three with other dice
$voices = @(0..1 | ForEach-Object { Start-Step "voice$_.txt" "node" @("$pkg\oracles\second_voice.js", "once", "0", "911", "$pkg\receipts\judging\once-00.csv", [string](1 + 5 * $_), "9") })
$voices += Start-Step "voice2.txt" "node" @("$pkg\oracles\second_voice.js", "again", "0", "911", "$pkg\receipts\judging\again-00.csv", "1", "4")
$voices += Start-Step "voice3.txt" "node" @("$pkg\oracles\nights.js")
$voice = @($voices | ForEach-Object { ((Wait-Step $_) -split "`n")[-1].Trim() })
$voice | ForEach-Object { Write-Host $_ }
$before = Get-Sha "$pkg\demo\when-forgetting-pays.html"
& python "$pkg\demo\make_page.py"
Stop-If ($before -ne (Get-Sha "$pkg\demo\when-forgetting-pays.html")) "the page was not up to date"

# The judging once more, six at a time, one file for every life.
$files = Get-ChildItem -File "$pkg\receipts\judging\*.csv"
$running = New-Object Collections.ArrayList
foreach ($f in $files) {
    while ($running.Count -ge 6) { $done = @($running | Where-Object { $_.p.HasExited }); foreach ($d in $done) { $null = Wait-Step $d; $running.Remove($d) }; Start-Sleep -Milliseconds 50 }
    $null = $running.Add((Start-Step $f.Name "$out\rent.exe" @(($f.BaseName -split '-')[0], [string][int]($f.BaseName -split '-')[1], '1', '911')))
}
foreach ($d in @($running)) { $null = Wait-Step $d }
New-Item -ItemType Directory -Force -Path "$out\again\csv" | Out-Null
foreach ($f in $files) { Copy-Item -LiteralPath "$out\again\$($f.Name)" -Destination "$out\again\csv\"; Stop-If ((Get-Sha $f.FullName) -ne (Get-Sha "$out\again\$($f.Name)")) "$($f.Name) came out differently" }
$marks = Wait-Step (Start-Step "marks.txt" "python" @("-I", "-B", "$pkg\oracles\marks.py", "$out\again\csv"))
Stop-If ($marks -replace "`r", '' -ne [IO.File]::ReadAllText("$pkg\receipts\marks.txt").Replace("`r", '').Trim()) "the marks came out differently"
$peak = ($rss.Keys | Where-Object { $_ -match 'csv$' } | ForEach-Object { $rss[$_] } | Measure-Object -Maximum).Maximum
Write-Host "JUDGING_TWICE_THE_SAME=$(@($files).Count) PEAK_MIB=$peak"

$faults = Wait-Step (Start-Step "faults.txt" "python" @("-B", "$pkg\oracles\plant_faults.py", "$out\faults", "$pkg\receipts\faults.json"))
Write-Host $faults
$wall = [math]::Round(((Get-Date) - $began).TotalSeconds)
$rows = (Get-Content -Raw "$pkg\receipts\faults.json" | ConvertFrom-Json).planted
$receipt = [ordered]@{
    package = "bc-goldentimegel-rent-a001"; campaign = "ginger-kitsune-odin-lab-v01"; authority = "proposed"; qualification = "HOLD"; review = "ai_only_self_audit"
    charter = "Owner, 2026-12-27: run the experiment (head, feet, roads, sky), with the payback curve and the periodic molting"; compiler = (& $odin version | Out-String).Trim(); flags = "$($flags -join ' '), bounds checks on"
    marks = [ordered]@{ @MARKS@ }
    hygiene = $hits; tests = $testCount; second_voice = $voice; gates_run_twice_the_same = @($files).Count; peak_mib = $peak
    planted = @($rows).Count; noticed = @($rows | Where-Object { $_.noticed_by -ne "NOBODY" }).Count
    rent_sha256 = Get-Sha "$out\rent.exe"; wall_seconds = $wall
}
[IO.File]::WriteAllText("$pkg\BC-GOLDENTIMEGEL-RENT-A001-RECEIPT.json", (($receipt | ConvertTo-Json -Depth 6) -replace "`r`n", "`n") + "`n", $utf8)
Write-Host "$(Write-Manifest) SECONDS=$wall COMPLETE=true"
