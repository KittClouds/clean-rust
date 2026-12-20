$ErrorActionPreference = 'Stop'
$homePath = 'D:\orraenix-gemini-r01'
$env:ORRAENIX_GEMINI_PUBLIC_BASE = 'https://gemini-orraenix.kittcloudworx.dpdns.org'
$env:ORRAENIX_GEMINI_HOME = $homePath
$python = Join-Path $homePath 'venv\Scripts\python.exe'
$gateway = Join-Path $PSScriptRoot 'gateway.py'
if (-not (Test-Path -LiteralPath $python) -or -not (Test-Path -LiteralPath $gateway)) {
    throw 'Gemini gateway environment or source is missing.'
}
& $python $gateway
