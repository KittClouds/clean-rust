$ErrorActionPreference = 'Stop'
$Odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$Pkg = $PSScriptRoot
$GOut = 'G:\orraea-odin-target\orbital-space\sprint3'
$COut = 'C:\orbital-space-target\orbital-space-a003'
$StressOut = Join-Path $COut 'stress'
New-Item -ItemType Directory -Force -Path $GOut, $COut, $StressOut | Out-Null
$Flags = @('-o:speed', '-microarch:native', '-vet', '-vet-packages:orbital_space')

Push-Location $Pkg
try {
    & $Odin build cli "-out:$GOut\orbital-space-a003-cli.exe" @Flags
    if ($LASTEXITCODE -ne 0) { throw "Sprint 3 CLI build failed: $LASTEXITCODE" }
    & $Odin test src "-out:$GOut\orbital-space-a003-test.exe" -keep-executable @Flags
    if ($LASTEXITCODE -ne 0) { throw "Sprint 3 test build failed: $LASTEXITCODE" }
} finally {
    Pop-Location
}

Copy-Item -LiteralPath "$GOut\orbital-space-a003-cli.exe" -Destination "$COut\orbital-space-a003-cli.exe" -Force
Copy-Item -LiteralPath "$GOut\orbital-space-a003-test.exe" -Destination "$COut\orbital-space-a003-test.exe" -Force
& "$COut\orbital-space-a003-test.exe"
if ($LASTEXITCODE -ne 0) { throw "Copied C: Sprint 3 test runner failed: $LASTEXITCODE" }

$Cli = "$COut\orbital-space-a003-cli.exe"
$Receipt1 = Join-Path $COut 'determinism-run-1.json'
$Receipt2 = Join-Path $COut 'determinism-run-2.json'
& $Cli --sprint3 --out $Receipt1 | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Sprint 3 deterministic run 1 failed: $LASTEXITCODE" }
& $Cli --sprint3 --out $Receipt2 | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Sprint 3 deterministic run 2 failed: $LASTEXITCODE" }
$Hash1 = (Get-FileHash -LiteralPath $Receipt1 -Algorithm SHA256).Hash.ToLowerInvariant()
$Hash2 = (Get-FileHash -LiteralPath $Receipt2 -Algorithm SHA256).Hash.ToLowerInvariant()
if ($Hash1 -ne $Hash2) { throw 'Sprint 3 canonical receipt is not byte deterministic' }
$CanonicalReceipt = 'C:\orbital-space-target\ORBITAL-SPACE-SPRINT3-RECEIPT.json'
& $Cli --sprint3 --out $CanonicalReceipt | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Canonical Sprint 3 receipt run failed: $LASTEXITCODE" }
$CanonicalHash = (Get-FileHash -LiteralPath $CanonicalReceipt -Algorithm SHA256).Hash.ToLowerInvariant()
if ($CanonicalHash -ne $Hash1) { throw 'Canonical Sprint 3 receipt differs from the two deterministic runs' }

# A debug build plus in-process tracking is used for the CLI heap audit. The
# external process loop captures intermittent launch/layout faults as well.
Push-Location $Pkg
try {
    & $Odin build cli "-out:$GOut\orbital-space-a003-cli-debug.exe" -debug -vet -vet-packages:orbital_space
    if ($LASTEXITCODE -ne 0) { throw "Sprint 3 debug CLI build failed: $LASTEXITCODE" }
} finally {
    Pop-Location
}
$DebugCli = Join-Path $COut 'orbital-space-a003-cli-debug.exe'
Copy-Item -LiteralPath "$GOut\orbital-space-a003-cli-debug.exe" -Destination $DebugCli -Force
$StressReceipt = Join-Path $StressOut 'last-run.json'
$ExitCodes = [System.Collections.Generic.List[int]]::new()
for ($i = 0; $i -lt 50; $i++) {
    & $DebugCli --sprint3 --out $StressReceipt *> $null
    $ExitCodes.Add($LASTEXITCODE)
}
$Failures = @($ExitCodes | Where-Object { $_ -ne 0 })
$DebugHash = (Get-FileHash -LiteralPath $DebugCli -Algorithm SHA256).Hash.ToLowerInvariant()
$StressHash = (Get-FileHash -LiteralPath $StressReceipt -Algorithm SHA256).Hash.ToLowerInvariant()
$ReceiptData = Get-Content -LiteralPath $StressReceipt -Raw | ConvertFrom-Json
$Report = [ordered]@{
    schema = 'orraea.orbital-space.a003-cli-heap-stress/v1'
    executable = $DebugCli
    executable_sha256 = $DebugHash
    iterations = $ExitCodes.Count
    exit_zero = $ExitCodes.Count - $Failures.Count
    failures = $Failures.Count
    failure_codes = @($Failures | Group-Object | ForEach-Object { @{ code = [int]$_.Name; count = $_.Count } })
    last_receipt_sha256 = $StressHash
    tracked_gate_allocations = $ReceiptData.cli_heap_audit.allocations
    tracked_gate_frees = $ReceiptData.cli_heap_audit.frees
    outstanding_allocations = $ReceiptData.cli_heap_audit.outstanding_allocations
    bad_frees = $ReceiptData.cli_heap_audit.bad_frees
    receipt_formatting_allocations = $ReceiptData.receipt_formatting.allocations
    receipt_formatting_frees = $ReceiptData.receipt_formatting.frees
    receipt_formatting_outstanding_allocations = $ReceiptData.receipt_formatting.outstanding_allocations
    receipt_formatting_bad_frees = $ReceiptData.receipt_formatting.bad_frees
    result = if ($Failures.Count -eq 0 -and $ReceiptData.cli_heap_audit.outstanding_allocations -eq 0 -and $ReceiptData.cli_heap_audit.bad_frees -eq 0 -and $ReceiptData.receipt_formatting.outstanding_allocations -eq 0 -and $ReceiptData.receipt_formatting.bad_frees -eq 0) { 'pass' } else { 'fail' }
}
$ReportPath = Join-Path $StressOut 'HEAP-STRESS-REPORT.json'
$ReportText = ($Report | ConvertTo-Json -Depth 5) + "`n"
[System.IO.File]::WriteAllText($ReportPath, $ReportText, [System.Text.UTF8Encoding]::new($false))
if ($Report.result -ne 'pass') { throw "Sprint 3 50-iteration CLI heap stress failed; see $ReportPath" }
Write-Host "Sprint 3 tests passed; deterministic receipt SHA-256: $CanonicalHash"
Write-Host "Debug CLI stress passed: $($Report.exit_zero)/$($Report.iterations); report: $ReportPath"
