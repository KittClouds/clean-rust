# Windows PowerShell 5.1 outer shell for frozen planned commands (attempt 16).
# Reproduces the preparation environment chain exactly: load the frozen Visual Studio developer environment once
# (-SkipAutomaticLocation, amd64), then prepend the frozen pinned PowerShell directory, verify the frozen linker and
# compiler identities, and start the pinned PowerShell child that runs the guarded planned command.
# A pwsh 7 outer shell is refused: its own startup prepends the pinned directory to PATH before the VS load, which moves
# that entry to a different index and changes the frozen PATH (see A15-GUARD-PROBE-ENVIRONMENT-DRIFT.txt).
param(
    [Parameter(Mandatory=$true)][string]$FreezeManifestPath,
    [Parameter(Mandatory=$true)][string]$FreezeReceiptPath,
    [Parameter(Mandatory=$true)][string]$CommandId
)

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -ne 5) { throw 'Outer launcher must run in Windows PowerShell 5.1 (not pwsh 7).' }
function Get-Sha256([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }

$expectedRoot = [IO.Path]::GetFullPath('C:\code land\clean-rust\experiments\turboquant-refinery-r01-eq1-v04-attempt16')
$toolchainPath = Join-Path $expectedRoot 'evidence\toolchain-manifest-v04.json'
$toolchain = Get-Content -LiteralPath $toolchainPath -Raw | ConvertFrom-Json
$dev = $toolchain.visual_studio_developer_environment
if ([string]$dev.architecture -cne 'amd64' -or [string]$dev.host_architecture -cne 'amd64') { throw 'Frozen developer-shell architecture differs from the preparation chain (amd64).' }
$launcher = @($toolchain.tools | Where-Object { [string]$_.name -ceq 'vs-dev-shell-launcher' })
if ($launcher.Count -ne 1) { throw 'Frozen developer-shell launcher identity is missing or ambiguous.' }
if ((Get-Sha256 ([string]$launcher[0].path)) -cne [string]$launcher[0].sha256) { throw 'Frozen developer-shell launcher hash changed.' }
$pwshTool = @($toolchain.tools | Where-Object { [string]$_.name -ceq 'pwsh' })
if ($pwshTool.Count -ne 1) { throw 'Frozen PowerShell identity is missing or ambiguous.' }
$pwsh = [string]$pwshTool[0].path
if ((Get-Sha256 $pwsh) -cne [string]$pwshTool[0].sha256) { throw 'Frozen pinned PowerShell hash changed.' }

& ([string]$launcher[0].path) -VsInstallationPath ([string]$dev.installation_path) -Arch 'amd64' -HostArch 'amd64' -SkipAutomaticLocation -NoLogo
$env:PATH = (Split-Path -Parent $pwsh) + ';' + $env:PATH

$link = Get-Command link.exe -ErrorAction Stop | Select-Object -First 1
$cl = Get-Command cl.exe -ErrorAction Stop | Select-Object -First 1
if ([IO.Path]::GetFullPath($link.Source) -cne [IO.Path]::GetFullPath([string]$dev.selected_linker_path)) { throw 'Developer shell resolved a different linker than Freeze A.' }
if ([IO.Path]::GetFullPath($cl.Source) -cne [IO.Path]::GetFullPath([string]$dev.selected_compiler_path)) { throw 'Developer shell resolved a different compiler than Freeze A.' }
if ((Get-Sha256 $link.Source) -cne [string]$dev.selected_linker_sha256) { throw 'Frozen MSVC linker hash changed.' }
if ((Get-Sha256 $cl.Source) -cne [string]$dev.selected_compiler_sha256) { throw 'Frozen MSVC compiler hash changed.' }

$child = Join-Path $expectedRoot 'scripts\Invoke-V04PlannedCommand.ps1'
& $pwsh -NoLogo -NoProfile -NonInteractive -File $child -FreezeManifestPath ([IO.Path]::GetFullPath($FreezeManifestPath)) -FreezeReceiptPath ([IO.Path]::GetFullPath($FreezeReceiptPath)) -CommandId $CommandId
exit $LASTEXITCODE
