[CmdletBinding()]
param(
    [switch]$Provision,
    [switch]$CheckOnly
)

$ErrorActionPreference = 'Stop'

$buildLetter = 'G'
$outputLetter = 'H'
$buildLimit = 6.5GB
$outputLimit = 768MB
$base = 'D:\phoenix-target-overgraph\genesis-ig01m-bounded-20261204'
$buildVhd = Join-Path $base 'build.vhdx'
$outputVhd = Join-Path $base 'output.vhdx'

function Assert-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Provisioning requires an elevated Windows administrator token.'
    }
}

function Get-DriveVolume([string]$Letter) {
    $volume = Get-Volume -DriveLetter $Letter -ErrorAction SilentlyContinue
    if ($null -eq $volume) { throw "Required bounded volume $Letter`: is not mounted." }
    if ($volume.FileSystem -ne 'NTFS') { throw "Volume $Letter`: must be NTFS; found '$($volume.FileSystem)'." }
    if ($volume.DriveType -ne 'Fixed') { throw "Volume $Letter`: must be a fixed local volume." }
    return $volume
}

if ($Provision -and $CheckOnly) { throw 'Choose either -Provision or -CheckOnly, not both.' }

if ($Provision) {
    Assert-Administrator
    if (-not (Test-Path -LiteralPath 'D:\phoenix-target-overgraph' -PathType Container)) {
        throw 'Expected existing target parent D:\phoenix-target-overgraph was not found.'
    }
    foreach ($letter in @($buildLetter, $outputLetter)) {
        if (Get-Volume -DriveLetter $letter -ErrorAction SilentlyContinue) {
            throw "Drive $letter`: is already assigned; no existing volume will be modified."
        }
    }
    foreach ($path in @($buildVhd, $outputVhd)) {
        if (Test-Path -LiteralPath $path) { throw "Refusing to overwrite existing path: $path" }
    }

    New-Item -ItemType Directory -Path $base -ErrorAction Stop | Out-Null
    # The total virtual capacity is 7.25 GiB. The remaining 0.75 GiB of the
    # 8 GiB campaign ceiling covers VHDX metadata and the small bound source
    # receipts copied into the repository. No existing target tree is reused.
    $null = New-VHD -Path $buildVhd -SizeBytes $buildLimit -Dynamic
    $null = New-VHD -Path $outputVhd -SizeBytes $outputLimit -Dynamic

    foreach ($spec in @(
        @{ Path = $buildVhd; Letter = $buildLetter; Label = 'GENIG01M_BUILD' },
        @{ Path = $outputVhd; Letter = $outputLetter; Label = 'GENIG01M_OUTPUT' }
    )) {
        $virtualDisk = Mount-VHD -Path $spec.Path -Passthru
        $disk = $virtualDisk | Get-Disk
        if ($null -eq $disk) { throw "Could not resolve newly mounted disk for $($spec.Path)." }
        Initialize-Disk -Number $disk.Number -PartitionStyle GPT | Out-Null
        $partition = New-Partition -DiskNumber $disk.Number -UseMaximumSize -DriveLetter $spec.Letter
        $null = Format-Volume -Partition $partition -FileSystem NTFS -NewFileSystemLabel $spec.Label -Confirm:$false
    }
}

if ($Provision -or $CheckOnly) {
    $build = Get-DriveVolume $buildLetter
    $output = Get-DriveVolume $outputLetter
    if ($build.Size -gt $buildLimit) { throw "Build volume exceeds its hard ceiling: $($build.Size) > $buildLimit bytes." }
    if ($output.Size -gt $outputLimit) { throw "Output volume exceeds its hard ceiling: $($output.Size) > $outputLimit bytes." }
    $buildPartition = Get-Partition -DriveLetter $buildLetter
    $outputPartition = Get-Partition -DriveLetter $outputLetter
    if ($buildPartition.Size -gt $buildLimit -or $outputPartition.Size -gt $outputLimit) {
        throw 'Partition geometry exceeds a declared hard ceiling.'
    }
    [pscustomobject]@{
        schema = 'genesis.ig01m.bounded-volumes/v1'
        disposition = 'PASS'
        build = [pscustomobject]@{ drive = "$buildLetter`:\"; label = $build.FileSystemLabel; size_bytes = $build.Size; maximum_bytes = $buildLimit; partition_bytes = $buildPartition.Size }
        output = [pscustomobject]@{ drive = "$outputLetter`:\"; label = $output.FileSystemLabel; size_bytes = $output.Size; maximum_bytes = $outputLimit; partition_bytes = $outputPartition.Size }
        backing_files = @($buildVhd, $outputVhd)
        maximum_virtual_capacity_bytes = ($buildLimit + $outputLimit)
        note = 'Filesystem capacity is the hard write ceiling; sampled directory monitoring is not used as a substitute.'
    } | ConvertTo-Json -Depth 5
}
