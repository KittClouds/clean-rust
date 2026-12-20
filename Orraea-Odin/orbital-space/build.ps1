$ErrorActionPreference = 'Stop'
$Odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$Pkg = $PSScriptRoot
$GOut = 'G:\orraea-odin-target\orbital-space'
$COut = 'C:\orbital-space-target'
New-Item -ItemType Directory -Force -Path $GOut, $COut | Out-Null
$Flags = @('-o:speed', '-microarch:native', '-vet', '-vet-packages:orbital_space')

Push-Location $Pkg
try {
    & $Odin build cli "-out:$GOut\orbital-space-a002-cli.exe" @Flags
    if ($LASTEXITCODE -ne 0) { throw "Odin Sprint 2 CLI build failed: $LASTEXITCODE" }
    Copy-Item -LiteralPath "$GOut\orbital-space-a002-cli.exe" -Destination "$COut\orbital-space-a002-cli.exe" -Force

    # Bounds checks remain enabled: this script never supplies -no-bounds-check.
    & $Odin test src "-out:$GOut\orbital-space-a002-test.exe" -keep-executable @Flags
    if ($LASTEXITCODE -ne 0) { throw "Odin test suite failed: $LASTEXITCODE" }
    Copy-Item -LiteralPath "$GOut\orbital-space-a002-test.exe" -Destination "$COut\orbital-space-a002-test.exe" -Force

    # Run the copied test binary from C: as the desktop-side test artifact.
    & "$COut\orbital-space-a002-test.exe"
    if ($LASTEXITCODE -ne 0) { throw "Copied C: test executable failed: $LASTEXITCODE" }

    # The CLI refuses Sprint 1 and real-dev-crucible paths. Two consecutive
    # executions must emit byte-identical canonical Sprint 2 receipts.
    $Receipt = "$COut\ORBITAL-SPACE-SPRINT2-RECEIPT.json"
    & "$COut\orbital-space-a002-cli.exe" --sprint2 --out $Receipt | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Sprint 2 receipt run 1 failed: $LASTEXITCODE" }
    $FirstHash = (Get-FileHash -LiteralPath $Receipt -Algorithm SHA256).Hash
    & "$COut\orbital-space-a002-cli.exe" --sprint2 --out $Receipt | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Sprint 2 receipt run 2 failed: $LASTEXITCODE" }
    $SecondHash = (Get-FileHash -LiteralPath $Receipt -Algorithm SHA256).Hash
    if ($FirstHash -ne $SecondHash) { throw "Sprint 2 canonical receipt is not byte deterministic" }
} finally {
    Pop-Location
}

Write-Host "Sprint 2 build and tests passed; receipt is deterministic: $FirstHash"
