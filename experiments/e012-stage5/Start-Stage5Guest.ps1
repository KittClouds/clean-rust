#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$prior = Join-Path $PSScriptRoot 'HOST-PROVISIONING-v01.json'
$priorDigest = '6c82257cf1ffa868ab5cd0f62e0c89ba4658cb8257f93b612356e929c74addf7'
$output = Join-Path $PSScriptRoot 'HOST-FIRST-BOOT-v02.json'
$id = [guid]'bf687b4c-51dc-444c-af6a-4ff547131049'
$name = 'E012-Stage5-Worker-v01'
$diskPath = Join-Path $env:ProgramFiles 'Kammi-E012-Stage5-v01\guest.vhdx'
$startupBytes = 8GB

if ((Get-FileHash -LiteralPath $prior -Algorithm SHA256).Hash -ne $priorDigest) {
    throw 'The original first-boot receipt has changed.'
}
$priorResult = Get-Content -LiteralPath $prior -Raw | ConvertFrom-Json
if ($priorResult.status -ne 'REFUSED' -or $priorResult.phase -ne 'first_boot' -or
    [guid]$priorResult.vm_id -ne $id -or $priorResult.error -notmatch '0x800705AA') {
    throw 'The original refusal does not match the recovery scope.'
}
$vm = Get-VM -Id $id
$drives = @(Get-VMHardDiskDrive -VM $vm)
$memory = Get-VMMemory -VM $vm
if ($vm.Name -ne $name -or $vm.State -ne 'Off' -or $vm.Generation -ne 2 -or
    $drives.Count -ne 1 -or $drives[0].Path -ne $diskPath -or
    $memory.Startup -ne $startupBytes -or $memory.DynamicMemoryEnabled -or
    (Get-VMProcessor -VM $vm).Count -ne 2 -or
    @(Get-VMNetworkAdapter -VM $vm).Count -or
    @(Get-VMGpuPartitionAdapter -VM $vm).Count -or
    @(Get-VMAssignableDevice -VM $vm).Count -or
    @(Get-VMIntegrationService -VM $vm | Where-Object Enabled).Count) {
    throw 'The installed guest differs from the original isolated configuration.'
}
$disk = Get-VHD -Path $diskPath
if ($disk.Attached -or $disk.ParentPath -or $disk.Size -ne 64GB) {
    throw 'The installed guest disk differs from the original standalone disk.'
}
$available = [int64](Get-CimInstance -ClassName Win32_OperatingSystem).FreePhysicalMemory * 1KB
if ($available -lt $startupBytes) {
    throw 'Available physical memory is below the existing guest startup allocation.'
}

$stream = [IO.File]::Open($output, 'CreateNew', 'Write', 'None')
$receipt = [ordered]@{
    status = 'REFUSED'
    attempted_utc = [DateTime]::UtcNow.ToString('o')
    prior_receipt_sha256 = $priorDigest
    vm_name = $name
    vm_id = [string]$id
    disk_identifier = [string]$disk.DiskIdentifier
    memory_bytes = $startupBytes
    available_memory_bytes = $available
    virtual_cpus = 2
    network_adapters = 0
    protected_input_delivered = $false
    stage5_executed = $false
}
try {
    Start-VM -VM $vm | Out-Null
    $receipt['vm_state'] = [string](Get-VM -Id $id).State
    $receipt['status'] = 'GUEST_FIRST_BOOT_REQUESTED'
} catch {
    $receipt['error'] = $_.Exception.Message
    throw
} finally {
    $receipt['recorded_utc'] = [DateTime]::UtcNow.ToString('o')
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($receipt | ConvertTo-Json) + [Environment]::NewLine)
        $stream.Write($bytes, 0, $bytes.Length)
    } finally {
        $stream.Dispose()
    }
}
