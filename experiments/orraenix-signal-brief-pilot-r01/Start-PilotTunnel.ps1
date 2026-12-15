$ErrorActionPreference = 'Stop'
$pilotRoot = 'D:\orraenix-signal-brief-pilot-r01'
$profileFile = Join-Path $pilotRoot 'profiles\orraenix-signal-brief-pilot-r01.yaml'
$client = Join-Path $pilotRoot 'tunnel-client-v0.0.22\tunnel-client.exe'
$healthFile = Join-Path $pilotRoot 'pilot-tunnel-health.url'
if (!(Test-Path -LiteralPath $profileFile -PathType Leaf)) { throw 'Pilot tunnel profile is missing.' }
if ((Get-FileHash -LiteralPath $client).Hash -ne 'DB5A5320D34E958DF3622C10F3C5419CC87FDFCEF4D902EB242FB2649C14107D') {
    throw 'Unexpected pilot tunnel client binary.'
}
$Host.UI.RawUI.WindowTitle = 'ORRAENIX Signal Brief Pilot R01 - secure key entry'
Write-Host 'ORRAENIX Signal Brief Pilot R01'
Write-Host 'Enter the dedicated OpenAI Platform runtime key here. Input is hidden.'
Write-Host 'Leave this window open through the ChatGPT check. Ctrl+C stops the tunnel.'
$key = Read-Host 'Pilot runtime key' -AsSecureString
if ($key.Length -eq 0) { throw 'No runtime key entered.' }
$address = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($key)
try {
    $env:CONTROL_PLANE_API_KEY = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($address)
} finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($address)
    $key.Dispose()
}
try {
    & $client doctor --profile-file $profileFile --explain
    if ($LASTEXITCODE -ne 0) { throw 'Tunnel preflight failed.' }
    & $client run --profile-file $profileFile --health.listen-addr '127.0.0.1:0' --health.url-file $healthFile
    if ($LASTEXITCODE -ne 0) { throw 'Tunnel client exited with an error.' }
} finally {
    Remove-Item Env:CONTROL_PLANE_API_KEY -ErrorAction SilentlyContinue
}
