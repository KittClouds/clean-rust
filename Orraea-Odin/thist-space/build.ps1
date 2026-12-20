# thist-space Sprint 3 (attempt thist-space-a003; Sprint 1/2 receipts are write-protected): build the CLI and run all gate tests.
# Flags: -o:speed -microarch:native -vet -vet-packages:thist_space, bounds checks ON (no -no-bounds-check).
# All outputs go to C:\thist-space-target. Then run:
#   C:\thist-space-target\thist-space-cli.exe --out C:\thist-space-target\THIST-SPACE-SPRINT3-RECEIPT.json
$ErrorActionPreference = 'Stop'
$Odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$Pkg  = $PSScriptRoot
$Out  = 'C:\thist-space-target'
$Logs = Join-Path $Out 'logs'
New-Item -ItemType Directory -Force -Path $Out, $Logs, (Join-Path $Out 'test-out') | Out-Null
$Flags = '-o:speed -microarch:native -vet -vet-packages:thist_space'

function Invoke-Logged([string]$Exe, [string]$ArgString, [string]$Log) {
  # Start-Process keeps native stderr out of the PowerShell 5.1 error stream.
  $p = Start-Process -FilePath $Exe -ArgumentList $ArgString -WorkingDirectory $Pkg -NoNewWindow -Wait -PassThru `
       -RedirectStandardOutput "$Log.out" -RedirectStandardError "$Log.err"
  $text = (Get-Content -LiteralPath "$Log.out" -Raw) + (Get-Content -LiteralPath "$Log.err" -Raw)
  [IO.File]::WriteAllText($Log, [string]$text, (New-Object Text.UTF8Encoding $false))
  Remove-Item -LiteralPath "$Log.out", "$Log.err"
  return $p.ExitCode
}

$cli = Invoke-Logged $Odin "build cli -out:`"$Out\thist-space-cli.exe`" $Flags" (Join-Path $Logs 'build-cli.log')
Write-Host "build cli exit $cli"
if ($cli -ne 0) { Get-Content (Join-Path $Logs 'build-cli.log'); throw 'CLI build failed' }

$test = Invoke-Logged $Odin "test src -out:`"$Out\thist-space-test.exe`" -keep-executable $Flags" (Join-Path $Logs 'test.log')
Write-Host "odin test exit $test (non-zero means at least one gate test failed; see logs\test.log)"
Get-Content (Join-Path $Logs 'test.log') | Select-Object -Last 40
