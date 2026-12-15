<#
.SYNOPSIS
  Dry-run inventory for BANK-08 stage artifacts.

.DESCRIPTION
  Prints SHA-256, byte length, and path for the exact source, contract, test,
  and result files in this build. No content is uploaded. The current session
  has no authenticated Worker write client, so -Register fails closed rather
  than silently using the older artifact-only CLI or a read-only MCP route.

  Credentials are never read, printed, or stored by this script.
#>
param([switch]$Register)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$relativePaths = @(
    'README.md',
    '08A\CONTRACT-v01.md', '08A\Cargo.toml', '08A\Cargo.lock',
    '08A\src\lib.rs', '08A\tests\exact_algebra.rs', '08A\RESULT-v01.md',
    '08B\CONTRACT-v01.md', '08B\Cargo.toml', '08B\Cargo.lock',
    '08B\src\lib.rs', '08B\src\bin\factory_smoke.rs',
    '08B\tests\factory.rs', '08B\RESULT-v01.md',
    '08C\CONTRACT-v01.md', '08C\Cargo.toml', '08C\Cargo.lock',
    '08C\src\lib.rs', '08C\tests\pairing.rs', '08C\RESULT-v01.md',
    '08D\CONTRACT-v01.md', '08D\Cargo.toml', '08D\Cargo.lock',
    '08D\src\lib.rs', '08D\src\bin\operational_smoke.rs',
    '08D\tests\operational.rs', '08D\RESULT-v01.md',
    '08E\CONTRACT-v01.md', '08E\Cargo.toml', '08E\Cargo.lock',
    '08E\src\lib.rs', '08E\tests\contract.rs', '08E\RESULT-v01.md',
    'scripts\Register-Bank08Evidence.ps1'
)

foreach ($relativePath in $relativePaths) {
    $file = Join-Path $root $relativePath
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "Manifest file is missing: $relativePath"
    }
    $item = Get-Item -LiteralPath $file
    $sha = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
    "{0}  {1}  {2}" -f $sha, $item.Length, $item.FullName
}

if ($Register) {
    $required = @('KAMMI_URL', 'KAMMI_TOKEN', 'KAMMI_ACTOR')
    $missing = @($required | Where-Object { -not [Environment]::GetEnvironmentVariable($_) })
    if ($missing.Count -gt 0) {
        throw 'Library registration is not available in this session; no values were read or printed.'
    }
    throw 'No authenticated Worker write client is exposed to this process. Registration was not attempted; use the approved Worker route after it is connected.'
}

'Dry-run only. No Library write occurred. -Register fails closed while the Worker write route is absent.'
