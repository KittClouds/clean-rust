#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess)]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$name = 'JEV-L1-StageA-CPU-v1'
$root = 'D:\codex-runs\jev-l1-stage-a-executor-v01'
$iso = 'D:\codex-runs\rp02-windows-install-media-v1\Windows11_Client_x64_en-us_26300_9457.iso'
$isoHash = 'bd4307df32bc8af33b39ccecb1174aeb345386630f89a2b86c7a4e36b55ea650'
$disk = Join-Path $root 'guest.vhdx'

if (Test-Path -LiteralPath $root) { throw "Guest destination already exists: $root" }
if (Get-VM | Where-Object Name -eq $name) { throw "Guest already exists: $name" }
if ((Get-FileHash -LiteralPath $iso -Algorithm SHA256).Hash -ne $isoHash) {
    throw 'Windows installation media hash mismatch.'
}
if ((Get-PSDrive -Name D).Free -lt 80GB) { throw 'The guest requires at least 80 GiB free on D:.' }
if (-not $PSCmdlet.ShouldProcess($name, "Create the isolated installation guest under $root")) { return }

New-Item -ItemType Directory -Path $root | Out-Null
New-VHD -Path $disk -SizeBytes 64GB -Dynamic | Out-Null
$vm = New-VM -Name $name -Generation 2 -Path $root -MemoryStartupBytes 4GB -VHDPath $disk
Set-VM -VM $vm -StaticMemory -MemoryStartupBytes 4GB -AutomaticCheckpointsEnabled $false `
    -AutomaticStartAction Nothing -CheckpointType Disabled -EnhancedSessionTransportType VMBus
Set-VMProcessor -VM $vm -Count 2 -ExposeVirtualizationExtensions $false
Get-VMNetworkAdapter -VM $vm | Remove-VMNetworkAdapter
Get-VMIntegrationService -VM $vm | Where-Object Enabled | Disable-VMIntegrationService
Set-VMKeyProtector -VM $vm -NewLocalKeyProtector
Enable-VMTPM -VM $vm
$dvd = Add-VMDvdDrive -VM $vm -Path $iso -Passthru
Set-VMFirmware -VM $vm -EnableSecureBoot On -FirstBootDevice $dvd

$vm = Get-VM -Name $name
$net = @(Get-VMNetworkAdapter -VM $vm)
$gpu = @(Get-VMGpuPartitionAdapter -VM $vm)
$assigned = @(Get-VMAssignableDevice -VM $vm)
$integration = @(Get-VMIntegrationService -VM $vm | Where-Object Enabled)
$mem = Get-VMMemory -VM $vm
$cpu = Get-VMProcessor -VM $vm
if ($vm.State -ne 'Off' -or $net.Count -or $gpu.Count -or $assigned.Count -or
    $integration.Count -or $mem.DynamicMemoryEnabled -or $mem.Startup -ne 4GB -or $cpu.Count -ne 2) {
    throw 'Guest provisioning failed its static configuration checks. Preserve the guest for inspection.'
}

$receipt = [ordered]@{
    status = 'INSTALLATION_GUEST_CREATED_POWERED_OFF'
    observed_utc = [DateTime]::UtcNow.ToString('o')
    vm_id = [string]$vm.Id
    vm_name = $name
    generation = $vm.Generation
    virtual_cpus = $cpu.Count
    startup_memory_bytes = $mem.Startup
    network_adapters = $net.Count
    gpu_partition_adapters = $gpu.Count
    assigned_devices = $assigned.Count
    enabled_integration_services = $integration.Count
    install_iso_sha256 = $isoHash
    guest_disk = $disk
    stage_a_executed = $false
}
$output = Join-Path $root 'PROVISIONING.json'
$stream = [System.IO.File]::Open($output, 'CreateNew', 'Write', 'None')
try {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes(($receipt | ConvertTo-Json -Depth 4) + "`n")
    $stream.Write($bytes, 0, $bytes.Length)
} finally {
    $stream.Dispose()
}
$receipt | ConvertTo-Json -Depth 4
