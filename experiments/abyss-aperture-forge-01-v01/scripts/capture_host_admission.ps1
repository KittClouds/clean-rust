$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$target = "D:\abyss-aperture-forge-01-target"
New-Item -ItemType Directory -Force -Path $target | Out-Null
$os = Get-CimInstance Win32_OperatingSystem
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$system = Get-CimInstance Win32_ComputerSystem
$volumes = Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" |
    ForEach-Object {
        [ordered]@{
            drive = $_.DeviceID
            total_bytes = [int64]$_.Size
            free_bytes = [int64]$_.FreeSpace
        }
    }
$receipt = [ordered]@{
    schema = "abyss.aperture_forge.host_admission.v1"
    campaign = "abyss-aperture-forge-01-v01"
    captured_local = (Get-Date).ToString("o")
    host = [ordered]@{
        os = $os.Caption
        os_version = $os.Version
        os_build = $os.BuildNumber
        architecture = $os.OSArchitecture
        processor = $cpu.Name
        physical_cores = $cpu.NumberOfCores
        logical_processors = $cpu.NumberOfLogicalProcessors
        physical_memory_bytes = [int64]$system.TotalPhysicalMemory
        available_memory_bytes_at_capture = [int64]$os.FreePhysicalMemory * 1024
        volumes = @($volumes)
    }
    toolchain = [ordered]@{
        rustc = (& rustc --version).Trim()
        cargo = (& cargo --version).Trim()
        cargo_lock_present = Test-Path -LiteralPath (Join-Path $root "Cargo.lock")
        target_directory = $target
        target_volume = "D:"
        build_jobs = 1
    }
    admission = [ordered]@{
        max_rows = 100000
        max_dimension = 16384
        max_vector_bytes = 268435456
        max_query_bytes = 16777216
        max_abs_coordinate = 2.0
        process_memory_cap_enforced = $false
        sampled_memory_is_not_a_hard_cap = $true
        build_and_tests_to_g_disabled = $true
        g_volume_disposition = "REFUSED: another campaign owns this volume and remaining free space is inadequate"
        target_capacity_checked = $true
    }
}
$out = Join-Path $root "results\AF-00-RESOURCE-ADMISSION-V01.json"
$receipt | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $out -Encoding utf8
Get-Content -LiteralPath $out -Raw
