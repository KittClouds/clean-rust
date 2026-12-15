param(
    [Parameter(Mandatory=$true)][string]$FreezeManifestPath,
    [Parameter(Mandatory=$true)][string]$FreezeReceiptPath,
    [Parameter(Mandatory=$true)][string]$CommandId
)
$ErrorActionPreference = 'Stop'
$manifestPath = [IO.Path]::GetFullPath($FreezeManifestPath)
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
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