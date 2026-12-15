[CmdletBinding()]
param(
    [string] $RequestPath,
    [string] $ReceiptPath,
    [switch] $AllowSyntheticFixtureSource
)

$ErrorActionPreference = 'Stop'
$workspace = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
if (-not $RequestPath) {
    $RequestPath = Join-Path $workspace 'requests\ge03i-a002\inspect-doc6-transient.json'
}
$runner = Join-Path $workspace 'scripts\Invoke-GenesisInspect-R02.ps1'
$executable = 'D:\phoenix-target-overgraph\genesis-inspect-ge03i-a002\target\release\genesis-inspect.exe'
$invoke = @{
    Executable = $executable
    Request = $RequestPath
}
if ($ReceiptPath) { $invoke.Receipt = $ReceiptPath }
if ($AllowSyntheticFixtureSource) {
    $invoke.AllowSourceBytes = $true
} else {
    $invoke.DenySourceBytes = $true
}
& $runner @invoke
exit $LASTEXITCODE