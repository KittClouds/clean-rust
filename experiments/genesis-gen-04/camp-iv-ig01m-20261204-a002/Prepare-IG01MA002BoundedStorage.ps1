$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$attemptId = 'genesis-camp-iv-ig01m-20261204-a002'
$attemptRoot = [System.IO.Path]::GetFullPath($PSScriptRoot)
$expectedRoot = [System.IO.Path]::GetFullPath('C:\code land\clean-rust\experiments\genesis-gen-04\camp-iv-ig01m-20261204-a002')
if ($attemptRoot -ne $expectedRoot) { throw 'Unexpected attempt root; refusing storage setup.' }
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this prepared step using the standard Windows administrator consent prompt.'
}
Import-Module Hyper-V -ErrorAction Stop
foreach ($name in @('New-VHD','Mount-VHD','Get-VHD','Get-Disk','Initialize-Disk','New-Partition','Format-Volume','Get-Volume')) {
    if (-not (Get-Command $name -ErrorAction SilentlyContinue)) { throw "Required storage command is unavailable: $name" }
}
$mediaRoot = Join-Path $attemptRoot 'bounded-media'
$scratchPath = Join-Path $mediaRoot 'ig01m-a002-scratch.vhdx'
$outputPath = Join-Path $mediaRoot 'ig01m-a002-output.vhdx'
$readyReceipt = Join-Path $attemptRoot 'IG01M-A002-BOUNDED-STORAGE-READY.json'
$failureReceipt = Join-Path $attemptRoot 'IG01M-A002-BOUNDED-STORAGE-SETUP-FAILURE.json'
$scratchBytes = [UInt64](6GB)
$outputBytes = [UInt64](0.75GB)
$created = [System.Collections.Generic.List[string]]::new()

function Write-JsonReceipt([string]$Path, [hashtable]$Value) {
    $json = $Value | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($Path, $json + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
}

function New-BoundedVolume([string]$Path, [string]$Letter, [string]$Label, [UInt64]$CapBytes) {
    $null = New-VHD -Path $Path -SizeBytes $CapBytes -Dynamic -ErrorAction Stop
    $created.Add($Path)
    $mounted = Mount-VHD -Path $Path -Passthru -ErrorAction Stop
    $disk = Get-Disk -Number $mounted.DiskNumber -ErrorAction Stop
    if ($disk.IsOffline) { Set-Disk -Number $disk.Number -IsOffline $false -ErrorAction Stop }
    if ($disk.IsReadOnly) { Set-Disk -Number $disk.Number -IsReadOnly $false -ErrorAction Stop }
    Initialize-Disk -Number $disk.Number -PartitionStyle GPT -ErrorAction Stop | Out-Null
    New-Partition -DiskNumber $disk.Number -UseMaximumSize -DriveLetter $Letter -ErrorAction Stop | Out-Null
    Format-Volume -DriveLetter $Letter -FileSystem NTFS -NewFileSystemLabel $Label -AllocationUnitSize 4096 -Confirm:$false -Force -ErrorAction Stop | Out-Null
    $volume = Get-Volume -DriveLetter $Letter -ErrorAction Stop
    $vhd = Get-VHD -Path $Path -ErrorAction Stop
    if ($volume.FileSystem -ne 'NTFS' -or [UInt64]$vhd.Size -ne $CapBytes -or -not $vhd.Attached) {
        throw "Volume $Letter`: failed NTFS, capacity, or attachment verification."
    }
    return @{ drive = "$Letter`:"; label = $Label; disk_number = [int]$disk.Number; size_bytes = [UInt64]$volume.Size; vhdx_max_bytes = [UInt64]$vhd.Size; vhdx_file_bytes = [UInt64](Get-Item -LiteralPath $Path).Length; vhd_path = $Path; filesystem = $volume.FileSystem; attached = [bool]$vhd.Attached }
}

try {
    # G: and H: are attached to the preserved a001 VHDX images. Use fresh letters so
    # this attempt cannot write into the previous attempt's bounded volumes.
    foreach ($letter in @('I','J')) {
        if (Get-PSDrive -Name $letter -ErrorAction SilentlyContinue) { throw "Drive letter $letter`: is already assigned." }
        if (Get-Volume -DriveLetter $letter -ErrorAction SilentlyContinue) { throw "Volume letter $letter`: is already assigned." }
    }
    if ((Test-Path -LiteralPath $mediaRoot) -or (Test-Path -LiteralPath $readyReceipt) -or (Test-Path -LiteralPath $failureReceipt)) {
        throw 'a002 storage output paths already exist; refusing overwrite.'
    }
    $backing = [System.IO.DriveInfo]::new([System.IO.Path]::GetPathRoot($attemptRoot))
    $minimumFree = [Int64](8GB)
    if ($backing.AvailableFreeSpace -lt $minimumFree) { throw 'Backing volume has less than the required 8 GiB free.' }
    $hostFreeBefore = [UInt64]$backing.AvailableFreeSpace
    New-Item -ItemType Directory -Path $mediaRoot | Out-Null
    $scratch = New-BoundedVolume -Path $scratchPath -Letter 'I' -Label 'IG01M_A002_SCRATCH' -CapBytes $scratchBytes
    $output = New-BoundedVolume -Path $outputPath -Letter 'J' -Label 'IG01M_A002_OUTPUT' -CapBytes $outputBytes
    New-Item -ItemType Directory -Force -Path 'I:\workspace','I:\target','I:\temp','J:\output' | Out-Null
    $hostFreeAfter = [UInt64]$backing.AvailableFreeSpace
    $receipt = @{
        schema = 'genesis.ig01m.a002.bounded-storage-ready/v1'; attempt_id = $attemptId
        created_utc = [DateTime]::UtcNow.ToString('o'); status = 'ready'
        scratch = $scratch; diagnostic_output = $output
        configured_scratch_cap_bytes = $scratchBytes; configured_output_cap_bytes = $outputBytes
        combined_vhdx_max_bytes = [UInt64]($scratchBytes + $outputBytes)
        temporary_disk_hard_cap_bytes = [UInt64](8GB); diagnostic_output_hard_cap_bytes = [UInt64](1GB)
        host_backing_volume = $backing.Name; host_free_bytes_before = $hostFreeBefore; host_free_bytes_after = $hostFreeAfter
        hard_boundary = 'All compiler/build/temp writes use I; all diagnostic outputs use J; dynamic VHDX maxima are fixed and verified; C-side attempt metadata is separately inventoried. G/H remain the attached prior-attempt volumes and are not read or modified.'
        a001_storage_touched = $false; cleanup_policy = 'No automatic deletion. Dismount only a002 volumes after closeout with a separately recorded exact-path verification.'
    }
    Write-JsonReceipt -Path $readyReceipt -Value $receipt
    $receipt | ConvertTo-Json -Depth 10
}
catch {
    $failure = @{
        schema = 'genesis.ig01m.a002.bounded-storage-failure/v1'; attempt_id = $attemptId
        failed_utc = [DateTime]::UtcNow.ToString('o'); status = 'failed'; error = $_.Exception.Message
        created_vhdx_paths = @($created); created_vhdx_file_bytes = @($created | ForEach-Object { if (Test-Path -LiteralPath $_) { [UInt64](Get-Item -LiteralPath $_).Length } else { 0 } })
        instruction = 'Preserve any partial a002 images; do not delete or repurpose them automatically.'
    }
    try { Write-JsonReceipt -Path $failureReceipt -Value $failure } catch {}
    throw
}
