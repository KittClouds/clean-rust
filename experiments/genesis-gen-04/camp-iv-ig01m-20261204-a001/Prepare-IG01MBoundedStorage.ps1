$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$attemptId = 'genesis-camp-iv-ig01m-20261204-a001'
$attemptRoot = [System.IO.Path]::GetFullPath($PSScriptRoot)
$expectedRoot = [System.IO.Path]::GetFullPath('C:\code land\clean-rust\experiments\genesis-gen-04\camp-iv-ig01m-20261204-a001')
if ($attemptRoot -ne $expectedRoot) { throw 'Unexpected attempt root; refusing to create storage.' }

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this prepared step with the standard Windows administrator consent prompt.'
}

Import-Module Hyper-V -ErrorAction Stop
$mediaRoot = Join-Path $attemptRoot 'bounded-media'
$scratchPath = Join-Path $mediaRoot 'ig01m-scratch.vhdx'
$outputPath = Join-Path $mediaRoot 'ig01m-diagnostic-output.vhdx'
$readyReceipt = Join-Path $attemptRoot 'IG01M-BOUNDED-STORAGE-READY-V01.json'
$cleanupRequest = Join-Path $attemptRoot 'IG01M-BOUNDED-STORAGE-CLEANUP-REQUEST.json'
$cleanupReceipt = Join-Path $attemptRoot 'IG01M-BOUNDED-STORAGE-CLEANUP-V01.json'
$failureReceipt = Join-Path $attemptRoot 'IG01M-BOUNDED-STORAGE-SETUP-FAILURE-V01.json'
$scratchBytes = [UInt64](6GB)
$outputBytes = [UInt64](0.75GB)
$deadline = [DateTime]::UtcNow.AddHours(3)
$created = [System.Collections.Generic.List[string]]::new()

function Write-JsonReceipt([string]$Path, [hashtable]$Value) {
    $text = $Value | ConvertTo-Json -Depth 8
    [System.IO.File]::WriteAllText($Path, $text + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
}

function Get-NewVhdDisk([string]$Path, [string]$Letter, [string]$Label, [UInt64]$SizeBytes) {
    $vhd = New-VHD -Path $Path -SizeBytes $SizeBytes -Dynamic -ErrorAction Stop
    $created.Add($Path)
    $mounted = Mount-VHD -Path $Path -Passthru -ErrorAction Stop
    $disk = Get-Disk -Number $mounted.DiskNumber -ErrorAction Stop
    if ($disk.IsOffline) { Set-Disk -Number $disk.Number -IsOffline $false -ErrorAction Stop }
    if ($disk.IsReadOnly) { Set-Disk -Number $disk.Number -IsReadOnly $false -ErrorAction Stop }
    Initialize-Disk -Number $disk.Number -PartitionStyle GPT -ErrorAction Stop | Out-Null
    New-Partition -DiskNumber $disk.Number -UseMaximumSize -DriveLetter $Letter -ErrorAction Stop | Out-Null
    Format-Volume -DriveLetter $Letter -FileSystem NTFS -NewFileSystemLabel $Label -AllocationUnitSize 4096 -Confirm:$false -Force -ErrorAction Stop | Out-Null
    $volume = Get-Volume -DriveLetter $Letter -ErrorAction Stop
    if ($volume.FileSystem -ne 'NTFS' -or [UInt64]$volume.Size -gt $SizeBytes) { throw "Mounted volume $Letter`: failed filesystem or size verification." }
    return @{ drive = "$Letter`:\"; vhd_path = $Path; label = $Label; size_bytes = [UInt64]$volume.Size; filesystem = $volume.FileSystem; disk_number = $disk.Number }
}

try {
    foreach ($letter in @('G', 'H')) {
        if (Get-PSDrive -Name $letter -ErrorAction SilentlyContinue) { throw "Drive letter $letter`: is already in use." }
    }
    if ((Test-Path -LiteralPath $mediaRoot) -or (Test-Path -LiteralPath $readyReceipt) -or (Test-Path -LiteralPath $cleanupRequest)) {
        throw 'Bounded-storage paths already exist; refusing overwrite.'
    }
    $parent = [System.IO.Path]::GetPathRoot($attemptRoot)
    $drive = [System.IO.DriveInfo]::new($parent)
    if ($drive.AvailableFreeSpace -lt [Int64](8GB)) { throw 'Less than 8 GiB is free on the VHDX backing volume.' }
    New-Item -ItemType Directory -Path $mediaRoot | Out-Null

    $scratch = Get-NewVhdDisk -Path $scratchPath -Letter 'G' -Label 'IG01M_SCRATCH' -SizeBytes $scratchBytes
    $outputs = Get-NewVhdDisk -Path $outputPath -Letter 'H' -Label 'IG01M_OUTPUT' -SizeBytes $outputBytes
    $scratchVhd = Get-VHD -Path $scratchPath -ErrorAction Stop
    $outputVhd = Get-VHD -Path $outputPath -ErrorAction Stop
    if ([UInt64]$scratchVhd.Size -ne $scratchBytes -or [UInt64]$outputVhd.Size -ne $outputBytes) {
        throw 'VHDX maximum-capacity readback does not match the requested caps.'
    }
    New-Item -ItemType Directory -Force -Path 'G:\target','G:\temp','H:\output' | Out-Null
    $ready = @{
        schema = 'genesis.ig01m.bounded-storage-ready/v1'
        attempt_id = $attemptId
        created_utc = [DateTime]::UtcNow.ToString('o')
        status = 'ready'
        scratch = $scratch
        diagnostic_output = $outputs
        scratch_vhdx_max_size_bytes = [UInt64]$scratchVhd.Size
        diagnostic_output_vhdx_max_size_bytes = [UInt64]$outputVhd.Size
        combined_virtual_capacity_bytes = [UInt64]($scratch.size_bytes + $outputs.size_bytes)
        configured_scratch_capacity_bytes = $scratchBytes
        configured_diagnostic_output_capacity_bytes = $outputBytes
        enforcement = 'NTFS volumes inside dynamically expanding VHDX files with fixed maximum virtual capacities; G caps all build/temp output; H caps all diagnostic output'
        wait_for_cleanup_request = $true
    }
    Write-JsonReceipt -Path $readyReceipt -Value $ready

    while ([DateTime]::UtcNow -lt $deadline) {
        if (Test-Path -LiteralPath $cleanupRequest) {
            $request = Get-Content -LiteralPath $cleanupRequest -Raw | ConvertFrom-Json
            if ($request.attempt_id -ne $attemptId -or $request.action -ne 'dismount_and_remove_generated_vhdx') {
                throw 'Cleanup request identity/action mismatch.'
            }
            foreach ($p in @($scratchPath, $outputPath)) {
                if (Test-Path -LiteralPath $p) {
                    Dismount-VHD -Path $p -ErrorAction SilentlyContinue
                    Remove-VHD -Path $p -ErrorAction Stop
                }
            }
            $cleanup = @{
                schema = 'genesis.ig01m.bounded-storage-cleanup/v1'
                attempt_id = $attemptId
                completed_utc = [DateTime]::UtcNow.ToString('o')
                status = 'dismounted_and_removed'
                scratch_drive = 'G:'
                diagnostic_output_drive = 'H:'
                vhdx_files_remaining = @((Test-Path -LiteralPath $scratchPath),(Test-Path -LiteralPath $outputPath))
            }
            Write-JsonReceipt -Path $cleanupReceipt -Value $cleanup
            exit 0
        }
        Start-Sleep -Seconds 2
    }
    throw 'Three-hour storage-helper wait expired before cleanup was requested.'
}
catch {
    foreach ($p in @($created)) {
        try { Dismount-VHD -Path $p -ErrorAction SilentlyContinue } catch {}
        try { Remove-VHD -Path $p -ErrorAction SilentlyContinue } catch {}
    }
    $failure = @{
        schema = 'genesis.ig01m.bounded-storage-failure/v1'
        attempt_id = $attemptId
        failed_utc = [DateTime]::UtcNow.ToString('o')
        status = 'failed'
        error = $_.Exception.Message
        created_vhdx_paths = @($created)
    }
    try { Write-JsonReceipt -Path $failureReceipt -Value $failure } catch {}
    throw
}
