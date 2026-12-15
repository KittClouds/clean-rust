$ErrorActionPreference = 'Stop'
$root = 'D:\orraenix-workbench-r02'
$client = 'D:\orraenix-signal-brief-pilot-r01\tunnel-client-v0.0.22\tunnel-client.exe'
$profile = Join-Path $root 'profiles\orraenix-workbench-r02.yaml'
$sha256 = [System.Security.Cryptography.SHA256]::Create()
$stream = [System.IO.File]::OpenRead($client)
try {
    $clientHash = [System.BitConverter]::ToString($sha256.ComputeHash($stream)).Replace('-', '')
} finally {
    $stream.Dispose()
    $sha256.Dispose()
}
if ($clientHash -ne 'DB5A5320D34E958DF3622C10F3C5419CC87FDFCEF4D902EB242FB2649C14107D') {
    throw 'Unexpected OpenAI tunnel executable.'
}
if (!(Test-Path -LiteralPath $profile -PathType Leaf)) { throw 'Workbench tunnel profile is missing.' }
$Host.UI.RawUI.WindowTitle = 'ORRAENIX Workbench R02 - secure key entry'
Write-Host 'ORRAENIX Workbench R02. Enter its Platform tunnel runtime key at the masked prompt.'
Write-Host 'Keep this window open to serve ChatGPT. Ctrl+C stops the Workbench tunnel.'
$key = Read-Host 'Workbench runtime key' -AsSecureString
if ($key.Length -eq 0) { throw 'No runtime key entered.' }
$address = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($key)
try {
    $env:CONTROL_PLANE_API_KEY = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($address)
} finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($address)
    $key.Dispose()
}
try {
    & $client doctor --profile-file $profile --mcp.stdio-send-initialized-notification --explain
    if ($LASTEXITCODE -ne 0) { throw 'Workbench tunnel preflight failed.' }
    & $client run --profile-file $profile --mcp.stdio-send-initialized-notification --health.listen-addr '127.0.0.1:0' --health.url-file (Join-Path $root 'workbench-tunnel-health.url')
    if ($LASTEXITCODE -ne 0) { throw 'Workbench tunnel exited with an error.' }
} finally {
    Remove-Item Env:CONTROL_PLANE_API_KEY -ErrorAction SilentlyContinue
}
