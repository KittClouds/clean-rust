#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$name = 'E012-Stage5-Worker-v01'
$root = Join-Path $env:ProgramFiles 'Kammi-E012-Stage5-v01'
$diskPath = Join-Path $root 'guest.vhdx'
$iso = 'D:\codex-runs\rp02-windows-install-media-v1\Windows11_Client_x64_en-us_26300_9457.iso'
$isoSha = 'bd4307df32bc8af33b39ccecb1174aeb345386630f89a2b86c7a4e36b55ea650'
$receiptPath = 'C:\code land\clean-rust\experiments\e012-stage5\HOST-PROVISIONING-v01.json'
$admins = [Security.Principal.SecurityIdentifier]'S-1-5-32-544'
$system = [Security.Principal.SecurityIdentifier]'S-1-5-18'
$receipt = [ordered]@{
    status = 'REFUSED'
    phase = 'preflight'
    vm_name = $name
    vm_id = $null
    protected_input_delivered = $false
    stage5_executed = $false
}

$receiptStream = [IO.File]::Open($receiptPath, 'CreateNew', 'Write', 'None')
$mountedIso = $false
$mountedDisk = $false
try {
    if (Test-Path -LiteralPath $root) { throw 'Private guest root already exists.' }
    if (@(Get-VM | Where-Object Name -eq $name).Count) { throw 'Guest already exists.' }
    $programFiles = Get-Item -LiteralPath $env:ProgramFiles
    if ($programFiles.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw 'Unexpected Program Files reparse point.'
    }
    if ((Get-PSDrive -Name $programFiles.PSDrive.Name).Free -lt 50GB) {
        throw 'At least 50 GiB free space required for guest image setup.'
    }
    if ((Get-FileHash -LiteralPath $iso).Hash -ne $isoSha) { throw 'ISO identity drift.' }
    if ((Get-DiskImage -ImagePath $iso).Attached) { throw 'ISO already mounted by another owner.' }

    $receipt['phase'] = 'private_host_storage'
    New-Item -ItemType Directory -Path $root | Out-Null
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($principal in @($admins, $system)) {
        $rule = [Security.AccessControl.FileSystemAccessRule]::new(
            $principal, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $root -AclObject $acl
    $actual = Get-Acl -LiteralPath $root
    $actualRules = @($actual.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]))
    if (-not $actual.AreAccessRulesProtected -or
        $actual.GetOwner([Security.Principal.SecurityIdentifier]) -ne $admins -or
        $actualRules.Count -ne 2 -or @($actualRules | Where-Object {
            $_.IdentityReference -notin @($admins, $system) -or $_.IsInherited -or
            $_.AccessControlType -ne 'Allow' -or $_.FileSystemRights -ne 'FullControl'
        }).Count) { throw 'Private root did not match the scoped ACL.' }

    $receipt['phase'] = 'vm_configuration'
    New-VHD -Path $diskPath -SizeBytes 64GB -Dynamic | Out-Null
    $vm = New-VM -Name $name -Generation 2 -Path $root -MemoryStartupBytes 8GB -VHDPath $diskPath
    $receipt['vm_id'] = [string]$vm.Id
    $settings = @{
        VM = $vm
        StaticMemory = $true
        MemoryStartupBytes = 8GB
        AutomaticCheckpointsEnabled = $false
        AutomaticStartAction = 'Nothing'
        CheckpointType = 'Disabled'
    }
    Set-VM @settings
    Set-VMProcessor -VM $vm -Count 2 -ExposeVirtualizationExtensions $false
    Get-VMNetworkAdapter -VM $vm | Remove-VMNetworkAdapter
    Get-VMIntegrationService -VM $vm | Where-Object Enabled | Disable-VMIntegrationService
    Set-VMKeyProtector -VM $vm -NewLocalKeyProtector
    Enable-VMTPM -VM $vm
    Set-VMFirmware -VM $vm -EnableSecureBoot On
    $disks = @(Get-VMHardDiskDrive -VM $vm)
    $net = @(Get-VMNetworkAdapter -VM $vm)
    $gpu = @(Get-VMGpuPartitionAdapter -VM $vm)
    if ($vm.State -ne 'Off' -or $disks.Count -ne 1 -or $disks[0].Path -ne $diskPath -or
        $net.Count -or $gpu.Count -or @(Get-VMAssignableDevice -VM $vm).Count) {
        throw 'Guest hardware differs from the expected isolated configuration.'
    }
    $receipt['host_storage'] = $root
    $receipt['memory_bytes'] = (Get-VMMemory -VM $vm).Startup
    $receipt['virtual_cpus'] = (Get-VMProcessor -VM $vm).Count
    $receipt['network_adapters'] = $net.Count
    $receipt['gpu_adapters'] = $gpu.Count
    $receipt['iso_sha256'] = $isoSha

    $receipt['phase'] = 'offline_image_setup'
    $media = Mount-DiskImage -ImagePath $iso -PassThru
    $mountedIso = $true
    $mediaVolume = $media | Get-Volume
    if (-not $mediaVolume.DriveLetter) { throw 'ISO has no drive letter.' }
    $images = @(Get-ChildItem -LiteralPath ($mediaVolume.DriveLetter + ':\sources') -File |
        Where-Object Name -in 'install.wim','install.esd')
    if ($images.Count -ne 1) { throw 'Expected one Windows install image.' }
    $edition = @(Get-WindowsImage -ImagePath $images[0].FullName | Where-Object ImageName -eq 'Windows 11 Pro')
    if ($edition.Count -ne 1) { throw 'Expected one pinned Windows 11 Pro edition.' }
    $attached = Mount-VHD -Path $diskPath -Passthru
    $mountedDisk = $true
    $disk = Get-Disk -Number $attached.DiskNumber
    if ($attached.Path -ne $diskPath -or $disk.IsBoot -or $disk.IsSystem -or
        $disk.PartitionStyle -ne 'RAW' -or $disk.Size -ne 64GB) {
        throw 'The selected disk is not the new, empty E012 guest VHDX.'
    }
    Initialize-Disk -Number $disk.Number -PartitionStyle GPT | Out-Null
    $efi = New-Partition -DiskNumber $disk.Number -Size 260MB -AssignDriveLetter -GptType '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}'
    New-Partition -DiskNumber $disk.Number -Size 16MB -GptType '{e3c9e316-0b5c-4db8-817d-f92df00215ae}' | Out-Null
    $os = New-Partition -DiskNumber $disk.Number -UseMaximumSize -AssignDriveLetter
    if ($efi.DiskNumber -ne $disk.Number -or $os.DiskNumber -ne $disk.Number -or
        -not $efi.DriveLetter -or -not $os.DriveLetter -or $efi.DriveLetter -eq $os.DriveLetter) {
        throw 'Guest partition identities do not match.'
    }
    Format-Volume -Partition $efi -FileSystem FAT32 -NewFileSystemLabel 'E012 EFI' -Confirm:$false | Out-Null
    Format-Volume -Partition $os -FileSystem NTFS -NewFileSystemLabel 'E012 OS' -Confirm:$false | Out-Null
    $osRoot = $os.DriveLetter + ':\'
    $efiRoot = $efi.DriveLetter + ':'
    $applyArgs = @('/Apply-Image', "/ImageFile:$($images[0].FullName)", "/Index:$($edition[0].ImageIndex)", "/ApplyDir:$osRoot", '/CheckIntegrity')
    & "$env:SystemRoot\System32\dism.exe" @applyArgs
    if ($LASTEXITCODE) { throw "DISM failed with exit $LASTEXITCODE." }
    & "$env:SystemRoot\System32\bcdboot.exe" (Join-Path $osRoot 'Windows') /s $efiRoot /f UEFI
    if ($LASTEXITCODE) { throw "BCDBoot failed with exit $LASTEXITCODE." }
    Dismount-VHD -Path $diskPath
    $mountedDisk = $false
    Dismount-DiskImage -ImagePath $iso | Out-Null
    $mountedIso = $false
    $receipt['phase'] = 'first_boot'
    Set-VMFirmware -VM $vm -FirstBootDevice $disks[0]
    Start-VM -VM $vm
    $receipt['vm_state'] = [string](Get-VM -Id $vm.Id).State
    $receipt['status'] = 'GUEST_FIRST_BOOT_REQUESTED'
} catch {
    $receipt['error'] = $_.Exception.Message
    throw
} finally {
    try {
        if ($mountedDisk) { Dismount-VHD -Path $diskPath -ErrorAction Continue }
        if ($mountedIso) { Dismount-DiskImage -ImagePath $iso -ErrorAction Continue | Out-Null }
    } finally {
        $receipt['utc'] = [DateTime]::UtcNow.ToString('o')
        $bytes = [Text.Encoding]::UTF8.GetBytes(($receipt | ConvertTo-Json -Depth 4) + [Environment]::NewLine)
        $receiptStream.Write($bytes, 0, $bytes.Length)
        $receiptStream.Dispose()
    }
}
