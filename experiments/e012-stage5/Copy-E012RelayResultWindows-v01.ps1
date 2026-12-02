#Requires -Version 5.1
param(
    [Parameter(Mandatory)][string]$WorkerResultRoot,
    [Parameter(Mandatory)][string]$PrivateSealRoot
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$helper = Join-Path $PSScriptRoot 'Stage5WindowsRelay-v12.cs'
$bytes = [IO.File]::ReadAllBytes($helper)
$hash = [Security.Cryptography.SHA256]::Create()
try { $digest = [BitConverter]::ToString($hash.ComputeHash($bytes)).Replace('-', '') }
finally { $hash.Dispose() }
if ($digest -cne 'C5ADFB2E83CDAECE30884379A900B63AE5046C279D1A3B9F754120C94A212526') {
    throw 'WINDOWS_RELAY_HELPER_DIGEST_MISMATCH'
}
Add-Type -Language CSharp -TypeDefinition ([Text.Encoding]::UTF8.GetString($bytes))

$seal = Get-Item -LiteralPath $PrivateSealRoot -Force
if (!$seal.PSIsContainer -or ($seal.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw 'PRIVATE_SEAL_ROOT_NOT_A_REGULAR_DIRECTORY'
}
$workerRoot = [IO.Path]::GetFullPath($WorkerResultRoot).TrimEnd('\')
if ($seal.FullName.TrimEnd('\') -eq $workerRoot -or
    $seal.FullName.StartsWith($workerRoot + '\', [StringComparison]::OrdinalIgnoreCase) -or
    $workerRoot.StartsWith($seal.FullName.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) {
    throw 'WORKER_AND_PRIVATE_SEAL_ROOTS_OVERLAP'
}
$records = [ordered]@{}
$inventory = @(
    @('matrix-job-receipt.json', 'matrix-job-receipt.json', 1048576),
    @('matrix-output\label-matrix.json', 'label-matrix.json', 4194304),
    @('matrix-runner.log', 'matrix-runner.log', 4194304)
)
foreach ($item in $inventory) {
    $result = [KammiPinnedFileRelay]::CopyVerifiedRegularFile(
        $workerRoot, (Join-Path $workerRoot $item[0]), (Join-Path $seal.FullName $item[1]), $item[2])
    $records[$item[1]] = [ordered]@{sha256=$result.Sha256.ToLowerInvariant(); bytes=$result.Bytes;
        link_count=$result.LinkCount; file_index=$result.FileIndexHex; pinned_directories=$result.PinnedDirectorySegments}
}
$records | ConvertTo-Json -Compress -Depth 4
