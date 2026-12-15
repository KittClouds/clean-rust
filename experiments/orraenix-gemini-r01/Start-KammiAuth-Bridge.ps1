$ErrorActionPreference = 'Stop'

$bridgeHome = 'D:\orraenix-kammi-bridge-r01'
$binary = Join-Path $bridgeHome 'orraenix_gemini_bridge.exe'
$state = Join-Path $env:LOCALAPPDATA 'OrraenixGeminiKammiBridgeR01'
$log = Join-Path $state 'bridge.stdout.log'
$errors = Join-Path $state 'bridge.stderr.log'

if (-not (Test-Path -LiteralPath $binary -PathType Leaf)) {
    throw "ORRÆNIX bridge binary is missing: $binary"
}
if (-not (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'KammiLinkV01\secrets\owner_authorize.pin') -PathType Leaf)) {
    throw 'Kammi Link local owner PIN file is missing.'
}
New-Item -ItemType Directory -Path $state -Force | Out-Null

$env:ORRAENIX_KAMMI_HOME = $state
$env:ORRAENIX_KAMMI_PIN_FILE = Join-Path $env:LOCALAPPDATA 'KammiLinkV01\secrets\owner_authorize.pin'
$env:ORRAENIX_WORKBENCH_WORKER = 'D:\orraenix-workbench-r02\orraenix-workspace.exe'
$env:ORRAENIX_WORKBENCH_GEMINI_CONFIG = 'D:\orraenix-gemini-r01\gemini-agent.json'
$env:ORRAENIX_KAMMI_BIND = '127.0.0.1:4197'
$env:ORRAENIX_KAMMI_PUBLIC_ORIGIN = 'https://gemini-orraenix.kittcloudworx.dpdns.org'

$process = Start-Process -FilePath $binary -WindowStyle Hidden -PassThru `
    -RedirectStandardOutput $log -RedirectStandardError $errors
Start-Sleep -Milliseconds 800
if ($process.HasExited) {
    throw "ORRÆNIX bridge exited during startup. See $errors"
}
Write-Output "ORRÆNIX Gemini bridge started (PID $($process.Id)); loopback listener 127.0.0.1:4197."
