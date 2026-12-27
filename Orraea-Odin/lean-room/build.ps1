# Builds the Lean room: the Odin program, and the judge and the list of names, which are written in Lean itself.
# -Install also copies both to the room's folder and lets the sandbox read Lean and Mathlib.
param([string]$Out = "C:\orraea-odin-target\lean-room", [string]$Root = "C:\orraenix-lean", [string]$Odin = "C:\Tools\Odin\dev-2026-12\odin.exe", [switch]$Install)
$ErrorActionPreference = "Stop"
$lean = "$Root\toolchain"
New-Item -ItemType Directory -Force $Out | Out-Null
& $Odin build "$PSScriptRoot\src" "-out:$Out\lean-room.exe" -o:speed -vet -vet-packages:lean_room
if ($LASTEXITCODE) { exit $LASTEXITCODE }
& "$lean\bin\lean.exe" -c "$Out\Judge.c" "$PSScriptRoot\lean\Judge.lean"
if ($LASTEXITCODE) { exit $LASTEXITCODE }
& "$lean\bin\leanc.exe" -O2 -leanshared -o "$Out\judge.exe" "$Out\Judge.c" "$lean\lib\lean\libLeanExport.a"
if ($LASTEXITCODE) { exit $LASTEXITCODE }
# Every declaration of Lean's basics, Batteries and Mathlib, for the search. About 25 seconds.
& "$lean\bin\lean.exe" -c "$Out\Index.c" "$PSScriptRoot\lean\Index.lean"
if ($LASTEXITCODE) { exit $LASTEXITCODE }
& "$lean\bin\leanc.exe" -O2 -leanshared -o "$Out\index.exe" "$Out\Index.c"
if ($LASTEXITCODE) { exit $LASTEXITCODE }
$env:PATH = "$lean\bin;$env:PATH"
$parts = 6
$running = 0..($parts - 1) | ForEach-Object { Start-Process "$Out\index.exe" "`"$Root`" `"$Out\names.$_`" $_ $parts" -NoNewWindow -PassThru -RedirectStandardOutput "$Out\index.$_.log" }
foreach ($p in $running) { $null = $p.Handle; $p.WaitForExit(); if ($p.ExitCode) { exit 1 } }
$list = [IO.File]::Create("$Out\names.tsv")
0..($parts - 1) | ForEach-Object { $bytes = [IO.File]::ReadAllBytes("$Out\names.$_"); $list.Write($bytes, 0, $bytes.Length); Remove-Item "$Out\names.$_", "$Out\index.$_.log" }
$list.Close()
if ($Install) {
    New-Item -ItemType Directory -Force "$Root\room", "$Root\runs" | Out-Null
    # A running program cannot be overwritten, but it can be renamed: open sessions keep the old one.
    foreach ($file in "names.tsv", "judge.exe", "lean-room.exe") {
        $old = "$Root\room\$file"
        Get-ChildItem "$Root\room" -Filter "$file.old-*" | Remove-Item -Force -ErrorAction SilentlyContinue
        if (Test-Path $old) { Rename-Item $old "$file.old-$(Get-Date -Format yyyyMMddHHmmss)" }
        Copy-Item "$Out\$file" $old
    }
    # S-1-15-2-1 is "every app container", which is what the sandbox runs as. Read and run only.
    foreach ($folder in "toolchain", "mathlib", "room") {
        icacls "$Root\$folder" /grant "*S-1-15-2-1:(OI)(CI)RX" /Q | Select-Object -Last 1
        if ($LASTEXITCODE) { exit $LASTEXITCODE }
    }
}
exit 0
