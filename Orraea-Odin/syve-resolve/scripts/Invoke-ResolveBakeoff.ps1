param([ValidateSet(5)][int]$Reps = 5)
# syve-resolve a022 bake-off: lower-ring immutability check, Ring 1-4 odin test, R4-K3 real-corpus
# evaluation, R4-K4 5-rep scale sweep (10K / 100K / 500K, g = 8 / 32 / 128, 1% ACL), SHA-256 receipt.
# Bulky outputs (binaries, raw rows, logs) stay on D: outside the Kammi-watched experiments tree.
$ErrorActionPreference = 'Stop'
$Odin = 'C:/Tools/Odin/dev-2026-12/odin.exe'
$Pkg  = Split-Path -Parent $PSScriptRoot
$Lab  = Split-Path -Parent $Pkg
$Repo = Split-Path -Parent $Lab
$Out  = 'D:/genesis-odin-syve-resolve-a022'
$Bin  = "$Out/bin"
$Logs = "$Out/logs"
New-Item -ItemType Directory -Force -Path $Bin, $Logs | Out-Null
if (Test-Path -LiteralPath "$Pkg/SYVE-RESOLVE-RECEIPT.json") { throw 'Preserve a022: SYVE-RESOLVE-RECEIPT.json exists. Use a fresh attempt.' }

$Pinned = [ordered]@{
  'syve/SYVE-BAKEOFF-RECEIPT.json'      = 'e9dc07147fd4a27e7ceaf81c9077b11394152e909b0004cab7f6d8de72ee2c34'
  'syve-weave/SYVE-WEAVE-RECEIPT.json'  = '822768886c239060c01479b4c0162f1e4be4529f54ab50ce063bfbea2214eed1'
  'syve-weave/RING-2-FREEZE-V01.md'     = 'ab126cc3b79ef496ac95de0877f2aab0265e93c7f005f5ab2b74c2e970955ea2'
  'syve-span/SYVE-SPAN-RECEIPT.json'    = 'dea1f6f6434de838c4131ea4abfc1a6f7bfd3f987755ba9d69e9999a2a90f833'
}
function Test-Pinned {
  $r = [ordered]@{}
  foreach ($k in $Pinned.Keys) {
    $h = (Get-FileHash -LiteralPath "$Lab/$k" -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($h -ne $Pinned[$k]) { throw "Lower-ring hash changed: $k $h" }
    $r[$k] = $h
  }
  return $r
}
$pinnedBefore = Test-Pinned
$lowerSrcBefore = @{}
foreach ($ring in 'syve', 'syve-weave', 'syve-span', 'pharos-substrate') {
  $lowerSrcBefore[$ring] = @(Get-ChildItem -LiteralPath "$Lab/$ring/src" -File | Sort-Object Name | ForEach-Object { "$($_.Name)=$((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash)" }) -join ';'
}

function Invoke-Logged([string]$Exe, [string]$ArgString, [string]$Log) {
  # Start-Process passes the argument string verbatim and keeps native stderr out of PowerShell's error stream
  $p = Start-Process -FilePath $Exe -ArgumentList $ArgString -NoNewWindow -Wait -PassThru -RedirectStandardOutput "$Log.out" -RedirectStandardError "$Log.err"
  $text = (Get-Content -LiteralPath "$Log.out" -Raw) + (Get-Content -LiteralPath "$Log.err" -Raw)
  [IO.File]::WriteAllText($Log, [string]$text, (New-Object Text.UTF8Encoding $false))
  Remove-Item -LiteralPath "$Log.out", "$Log.err"
  return $p.ExitCode
}
$Python = (Get-Command python).Source

# Source manifest
$files = @(Get-ChildItem -LiteralPath "$Pkg/src", "$Pkg/bench", "$Pkg/scripts" -Recurse -File | Where-Object { $_.Extension -in '.odin', '.py', '.ps1' }) |
  Sort-Object { $_.FullName.ToLowerInvariant() }
$manifest = [ordered]@{
  schema = 'orraea-odin-syve-resolve-source-manifest-v1'
  attempt = 'ginger-kitsune-odin-lab-v01/syve-resolve/a022'
  files = @($files | ForEach-Object { [ordered]@{
      path = $_.FullName.Substring($Pkg.Length + 1).Replace('\', '/')
      bytes = $_.Length
      sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant() } })
}
$manifestPath = "$Pkg/results/SYVE-RESOLVE-SOURCE-MANIFEST-V01.json"
$manifest | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $manifestPath -Encoding UTF8
$mh = (Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash.ToLowerInvariant()
"$mh  SYVE-RESOLVE-SOURCE-MANIFEST-V01.json" | Set-Content -LiteralPath "$manifestPath.sha256" -Encoding ASCII

# Ring 1-4 tests (bounds checks ON, -vet)
$tests = [ordered]@{}
foreach ($t in @(@('ring1', 'syve', 'syve'), @('ring2', 'syve-weave', 'syve_weave'), @('ring3', 'syve-span', 'syve_span'), @('ring4', 'syve-resolve', 'syve_resolve'))) {
  $log = "$Logs/$($t[0])-test.log"
  $cmd = "test `"$Lab/$($t[1])/src`" -o:speed -microarch:native -vet -vet-packages:$($t[2]) -keep-executable `"-out:$Bin/$($t[0])-test.exe`""
  $start = Get-Date
  $code = Invoke-Logged $Odin $cmd $log
  $text = Get-Content -LiteralPath $log -Raw
  $m = [regex]::Match($text, 'Finished (\d+) tests? in')
  $tests[$t[0]] = [ordered]@{ command = "odin $cmd"; exit_code = $code; finished = if ($m.Success) { [int]$m.Groups[1].Value } else { -1 }
    all_successful = $text -match 'All tests were successful|The test was successful'; leak_lines = ([regex]::Matches($text, '\+\+\+ leak')).Count
    seconds = ((Get-Date) - $start).TotalSeconds; log_sha256 = (Get-FileHash -LiteralPath $log -Algorithm SHA256).Hash.ToLowerInvariant() }
  if ($code -ne 0) { Write-Warning "$($t[0]) tests failed (exit $code); see $log" }
}

# Bench
if (Invoke-Logged $Odin "build `"$Pkg/bench`" -o:speed -microarch:native -vet -vet-packages:syve_resolve `"-out:$Bin/main.exe`"" "$Logs/bench-build.log") { throw 'bench build failed' }
if (Invoke-Logged $Python "-B `"$Pkg/scripts/k3.py`"" "$Logs/k3.log") { throw 'K3 failed' }
if (Invoke-Logged $Python "-B `"$Pkg/scripts/k4.py`" 10000 100000 500000" "$Logs/k4.log") { throw 'K4 failed' }

$pinnedAfter = Test-Pinned
foreach ($ring in $lowerSrcBefore.Keys) {
  $now = @(Get-ChildItem -LiteralPath "$Lab/$ring/src" -File | Sort-Object Name | ForEach-Object { "$($_.Name)=$((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash)" }) -join ';'
  if ($now -ne $lowerSrcBefore[$ring]) { throw "Lower-ring source changed during run: $ring" }
}
Push-Location $Repo
$rustStatus = (git status --short -- rust rust-native | Out-String).Trim()
Pop-Location
$bm25 = @(Select-String -Path "$Pkg/src/*.odin" -Pattern 'bm25' -SimpleMatch).Count

$env_json = [ordered]@{
  odin = (& $Odin version | Out-String).Trim()
  flags = '-o:speed -microarch:native -vet -vet-packages:syve_resolve (bounds checks ON); tests also -keep-executable'
  bench_sha256 = (Get-FileHash -LiteralPath "$Bin/main.exe" -Algorithm SHA256).Hash.ToLowerInvariant()
  ring4_test_exe_sha256 = (Get-FileHash -LiteralPath "$Bin/ring4-test.exe" -Algorithm SHA256).Hash.ToLowerInvariant()
  source_manifest_sha256 = $mh
  pinned_before = $pinnedBefore; pinned_after = $pinnedAfter
  lower_ring_src_unchanged = $true
  rust_status_empty = [string]::IsNullOrEmpty($rustStatus)
  bm25_in_src = $bm25
  tests = $tests
}
$env_json | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath "$Out/bakeoff-env.json" -Encoding UTF8
if (Invoke-Logged $Python "-B `"$Pkg/scripts/receipt.py`" `"$Out/bakeoff-env.json`"" "$Logs/receipt.log") { throw 'receipt failed' }
