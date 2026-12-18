$ErrorActionPreference = 'Stop'
$Odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$Pkg = $PSScriptRoot
$GOut = 'G:\orraea-odin-target\orbital-space'
$COut = 'C:\orbital-space-target'
New-Item -ItemType Directory -Force -Path $GOut, $COut | Out-Null
$Flags = @('-o:speed', '-microarch:native', '-vet', '-vet-packages:orbital_space')

Push-Location $Pkg
try {
    & $Odin build cli "-out:$GOut\orbital-space-cli.exe" @Flags
    if ($LASTEXITCODE -ne 0) { throw "Odin CLI build failed: $LASTEXITCODE" }
    Copy-Item -LiteralPath "$GOut\orbital-space-cli.exe" -Destination "$COut\orbital-space-cli.exe" -Force

    # Bounds checks remain enabled: this script never supplies -no-bounds-check.
    & $Odin test src "-out:$GOut\orbital-space-test.exe" -keep-executable @Flags
    if ($LASTEXITCODE -ne 0) { throw "Odin test suite failed: $LASTEXITCODE" }
    Copy-Item -LiteralPath "$GOut\orbital-space-test.exe" -Destination "$COut\orbital-space-test.exe" -Force

    # Run the copied test binary from C: as the desktop-side test artifact.
    & "$COut\orbital-space-test.exe"
    if ($LASTEXITCODE -ne 0) { throw "Copied C: test executable failed: $LASTEXITCODE" }
} finally {
    Pop-Location
}

Write-Host "Build/test artifacts compiled on G: and copied to $COut"
