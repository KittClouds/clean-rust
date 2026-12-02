#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = 'D:\codex-runs\jev-l1-stage-a-executor-v01'
$diskPath = Join-Path $root 'guest.vhdx'
$iso = 'D:\codex-runs\rp02-windows-install-media-v1\Windows11_Client_x64_en-us_26300_9457.iso'
$receiptPath = Join-Path $root 'PROVISIONING.json'
$installReceipt = Join-Path $root 'IMAGE-INSTALL.json'
$isoDigest = 'bd4307df32bc8af33b39ccecb1174aeb345386630f89a2b86c7a4e36b55ea650'
if ((Get-FileHash -LiteralPath $receiptPath).Hash -ne '8f278aa6b90a34bd0093eb51b98c5fb5b956b16c8c57de9956e4562ffb47acc6') {
    throw 'Unexpected provisioning receipt identity.'
}
if (Test-Path -LiteralPath $installReceipt) { throw 'Image installation already has a receipt.' }
$receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json
$vm = Get-VM -Id ([Guid]$receipt.vm_id)
$drives = @(Get-VMHardDiskDrive -VM $vm)
if ($vm.State -ne 'Off' -or $drives.Count -ne 1 -or $drives[0].Path -ne $diskPath -or
    @(Get-VMNetworkAdapter -VM $vm).Count -or @(Get-VMGpuPartitionAdapter -VM $vm).Count -or
    @(Get-VMAssignableDevice -VM $vm).Count) {
    throw 'Unexpected VM state, disk, or device binding.'
}
if ((Get-FileHash -LiteralPath $iso).Hash -ne $isoDigest) { throw 'Installation media changed.' }
if ((Get-DiskImage -ImagePath $iso).Attached) { throw 'ISO is already mounted. Preserve its existing owner.' }
if ((Get-VHD -Path $diskPath).Attached) { throw 'Guest disk is already attached.' }

$isoMounted = $false
$vhdMounted = $false
try {
    $mountedIso = Mount-DiskImage -ImagePath $iso -PassThru
    $isoMounted = $true
    $isoVolume = $mountedIso | Get-Volume
    if (-not $isoVolume.DriveLetter) { throw 'Installation media has no drive letter.' }
    $sources = Join-Path ($isoVolume.DriveLetter + ':\') 'sources'
    $images = @(Get-ChildItem -LiteralPath $sources -File | Where-Object Name -in 'install.wim','install.esd')
    if ($images.Count -ne 1) { throw 'Expected one Windows installation image.' }
    $image = @(Get-WindowsImage -ImagePath $images[0].FullName | Where-Object ImageName -eq 'Windows 11 Pro')
    if ($image.Count -ne 1) { throw 'Expected one Windows 11 Pro image.' }

    $mountedDisk = Mount-VHD -Path $diskPath -Passthru
    $vhdMounted = $true
    $disk = Get-Disk -Number $mountedDisk.DiskNumber
    if ($mountedDisk.Path -ne $diskPath -or $disk.IsBoot -or $disk.IsSystem -or
        $disk.PartitionStyle -ne 'RAW' -or $disk.Size -ne 64GB) {
        throw 'Refusing to initialize a disk other than the empty bound guest VHDX.'
    }
    Initialize-Disk -Number $disk.Number -PartitionStyle GPT | Out-Null
    $efi = New-Partition -DiskNumber $disk.Number -Size 260MB -AssignDriveLetter `
        -GptType '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}'
    New-Partition -DiskNumber $disk.Number -Size 16MB -GptType '{e3c9e316-0b5c-4db8-817d-f92df00215ae}' | Out-Null
    $os = New-Partition -DiskNumber $disk.Number -UseMaximumSize -AssignDriveLetter
    if ($efi.DiskNumber -ne $disk.Number -or $os.DiskNumber -ne $disk.Number -or
        -not $efi.DriveLetter -or -not $os.DriveLetter -or $efi.DriveLetter -eq $os.DriveLetter) {
        throw 'Guest partition binding failed.'
    }
    Format-Volume -Partition $efi -FileSystem FAT32 -NewFileSystemLabel 'JEV EFI' -Confirm:$false | Out-Null
    Format-Volume -Partition $os -FileSystem NTFS -NewFileSystemLabel 'JEV OS' -Confirm:$false | Out-Null
    $osRoot = $os.DriveLetter + ':\'
    $efiRoot = $efi.DriveLetter + ':'
    & "$env:SystemRoot\System32\dism.exe" /Apply-Image "/ImageFile:$($images[0].FullName)" "/Index:$($image[0].ImageIndex)" "/ApplyDir:$osRoot" /CheckIntegrity
    if ($LASTEXITCODE) { throw "DISM image apply failed with exit $LASTEXITCODE." }
    & "$env:SystemRoot\System32\bcdboot.exe" (Join-Path $osRoot 'Windows') /s $efiRoot /f UEFI
    if ($LASTEXITCODE) { throw "BCDBoot failed with exit $LASTEXITCODE." }
} finally {
    if ($vhdMounted) { Dismount-VHD -Path $diskPath }
    if ($isoMounted) { Dismount-DiskImage -ImagePath $iso | Out-Null }
}

Set-VMFirmware -VM $vm -FirstBootDevice $drives[0]
$record = [ordered]@{
    status = 'WINDOWS_IMAGE_APPLIED_FIRST_BOOT_PENDING'
    observed_utc = [DateTime]::UtcNow.ToString('o')
    vm_id = [string]$vm.Id
    guest_disk = $diskPath
    install_iso_sha256 = $isoDigest
    image_index = $image[0].ImageIndex
    image_name = $image[0].ImageName
    stage_a_executed = $false
}
$stream = [IO.File]::Open($installReceipt, 'CreateNew', 'Write', 'None')
try {
    $bytes = [Text.Encoding]::UTF8.GetBytes(($record | ConvertTo-Json) + "`n")
    $stream.Write($bytes, 0, $bytes.Length)
} finally {
    $stream.Dispose()
}
