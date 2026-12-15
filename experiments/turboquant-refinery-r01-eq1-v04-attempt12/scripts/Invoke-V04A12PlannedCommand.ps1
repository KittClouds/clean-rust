param(
    [Parameter(Mandatory=$true)][string]$FreezeManifestPath,
    [Parameter(Mandatory=$true)][string]$FreezeReceiptPath,
    [Parameter(Mandatory=$true)][string]$CommandId
)
$ErrorActionPreference = 'Stop'
function Get-Hash([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }
$manifestPath = [IO.Path]::GetFullPath($FreezeManifestPath)
$receiptPath = [IO.Path]::GetFullPath($FreezeReceiptPath)
if (!(Test-Path -LiteralPath $manifestPath -PathType Leaf) -or !(Test-Path -LiteralPath $receiptPath -PathType Leaf)) { throw 'A12 Freeze A manifest and receipt are required before any child launch.' }
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
$expectedRoot = [IO.Path]::GetFullPath('C:\code land\clean-rust\experiments\turboquant-refinery-r01-eq1-v04-attempt12')
if ([string]$manifest.schema -cne 'tq-eq1-freeze-a/v1' -or [string]$manifest.attempt_id -cne 'tq-r01-eq1-v04-attempt12' -or [string]$manifest.status -cne 'FROZEN_BEFORE_BUILD_AND_MEASUREMENTS' -or [IO.Path]::GetFullPath([string]$manifest.experiment_root) -cne $expectedRoot) { throw 'Freeze A identity, status, or root does not match A12.' }
$seal = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable
$issuancePath = Join-Path $expectedRoot 'evidence\owner-go-issuance-v04.txt'
if ([string]$manifest.authority_issuance_record_sha256 -cne [string]$manifest.parent_bindings.owner_go_issuance_sha256 -or !(Test-Path -LiteralPath $issuancePath -PathType Leaf) -or (Get-Hash $issuancePath) -cne [string]$manifest.authority_issuance_record_sha256) { throw 'A12 direct Owner GO issuance is absent or not bound by Freeze A.' }
if ([string]$seal.status -cne 'SEALED' -or [string]$seal.freeze_manifest_sha256 -cne (Get-Hash $manifestPath)) { throw 'A12 Freeze A receipt is not sealed to the supplied manifest.' }
$root = [IO.Path]::GetFullPath([string]$manifest.experiment_root)
$toolchainPath = Join-Path $root 'evidence\toolchain-manifest-v04.json'
$toolchain = Get-Content -LiteralPath $toolchainPath -Raw | ConvertFrom-Json -AsHashtable
$dev = $toolchain.visual_studio_developer_environment
$launcher = @($toolchain.tools | Where-Object { [string]$_.name -ceq 'vs-dev-shell-launcher' })
if ($launcher.Count -ne 1) { throw 'Frozen developer-shell launcher identity is missing or ambiguous.' }
if ((Get-FileHash -LiteralPath ([string]$launcher[0].path) -Algorithm SHA256).Hash.ToLowerInvariant() -cne [string]$launcher[0].sha256) { throw 'Frozen developer-shell launcher hash changed.' }
& ([string]$launcher[0].path) -VsInstallationPath ([string]$dev.installation_path) -Arch ([string]$dev.architecture) -HostArch ([string]$dev.host_architecture) -NoLogo
$link = Get-Command link.exe -ErrorAction Stop | Select-Object -First 1
$cl = Get-Command cl.exe -ErrorAction Stop | Select-Object -First 1
if ([IO.Path]::GetFullPath($link.Source) -cne [IO.Path]::GetFullPath([string]$dev.selected_linker_path)) { throw 'Developer shell resolved a different linker than Freeze A.' }
if ([IO.Path]::GetFullPath($cl.Source) -cne [IO.Path]::GetFullPath([string]$dev.selected_compiler_path)) { throw 'Developer shell resolved a different compiler than Freeze A.' }
if ((Get-FileHash -LiteralPath $link.Source -Algorithm SHA256).Hash.ToLowerInvariant() -cne [string]$dev.selected_linker_sha256) { throw 'Frozen MSVC linker hash changed.' }
if ((Get-FileHash -LiteralPath $cl.Source -Algorithm SHA256).Hash.ToLowerInvariant() -cne [string]$dev.selected_compiler_sha256) { throw 'Frozen MSVC compiler hash changed.' }
if (!$env:VCToolsInstallDir -or !$env:WindowsSdkDir -or !$env:LIB -or !$env:INCLUDE) { throw 'Developer shell environment is incomplete.' }
$pwsh = @($toolchain.tools | Where-Object { [string]$_.name -ceq 'pwsh' })
if ($pwsh.Count -ne 1) { throw 'Frozen PowerShell identity is missing or ambiguous.' }
$wrapper = Join-Path $root 'scripts\Invoke-V04PlannedCommand.ps1'
& ([string]$pwsh[0].path) -NoLogo -NoProfile -NonInteractive -File $wrapper -FreezeManifestPath $manifestPath -FreezeReceiptPath ([IO.Path]::GetFullPath($FreezeReceiptPath)) -CommandId $CommandId
exit $LASTEXITCODE