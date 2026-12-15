$ErrorActionPreference = 'Stop'
$expectedSid = 'S-1-5-21-1437352242-3184704396-2143392977-1001'
$expires = [DateTimeOffset]::Parse('2026-11-12T11:07:31.540149+00:00')
$receiptRoot = 'C:\code land\clean-rust\program-infrastructure\governance\inbox\20261112\rp02-v2-hyperv-enablement-v1'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($identity.User.Value -ne $expectedSid -or
    -not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { exit 4 }
if ([DateTimeOffset]::UtcNow -ge $expires) { exit 5 }
if (-not (Get-CimInstance Win32_Processor | Where-Object VirtualizationFirmwareEnabled)) { exit 6 }
Import-Module "$env:SystemRoot\System32\WindowsPowerShell\v1.0\Modules\Dism\Dism.psd1"
$before = Dism\Get-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V
if ([string]$before.State -ne 'Disabled') { exit 7 }

function Write-Receipt($name, $record) {
    $path = Join-Path $receiptRoot $name
    $stream = [IO.File]::Open($path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($record | ConvertTo-Json -Depth 5 -Compress))
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush($true)
    } finally {
        $stream.Dispose()
    }
}

Write-Receipt 'INSTALL-STARTED.json' @{
    utc = [DateTimeOffset]::UtcNow.ToString('o')
    sid = $identity.User.Value
    feature_state = [string]$before.State
}
try {
    $installed = Dism\Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All -NoRestart
    $states = foreach ($name in 'Microsoft-Hyper-V','Microsoft-Hyper-V-Hypervisor','Microsoft-Hyper-V-Management-PowerShell') {
        $current = Dism\Get-WindowsOptionalFeature -Online -FeatureName $name
        @{name = $name; state = [string]$current.State}
    }
    Write-Receipt 'INSTALL-RESULT.json' @{
        status = 'INSTALL_RETURNED_SUCCESS'
        utc = [DateTimeOffset]::UtcNow.ToString('o')
        restart_needed = [bool]$installed.RestartNeeded
        features = @($states)
    }
    exit 0
} catch {
    Write-Receipt 'INSTALL-RESULT.json' @{
        status = 'INSTALL_OR_VERIFICATION_FAILED'
        utc = [DateTimeOffset]::UtcNow.ToString('o')
        error_id = $_.FullyQualifiedErrorId
        error = $_.Exception.Message
    }
    exit 8
}
