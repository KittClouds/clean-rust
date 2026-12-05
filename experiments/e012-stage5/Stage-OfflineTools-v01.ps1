[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$destination = 'D:\codex-runs\e012-stage5-offline-tools-v01'
$rust = 'C:\pc-rust\repo0-rustup\toolchains\1.98.1-x86_64-pc-windows-msvc'
$proxy = 'C:\pc-rust\repo0-cargo\bin'
$python = Join-Path $env:LOCALAPPDATA 'Programs\Python\Python313'
$git = 'C:\Program Files\Git'
$msvc = 'C:\Program Files\Microsoft Visual Studio\18\Community\VC\Tools\MSVC\14.52.36328'
$sdk = 'C:\Program Files (x86)\Windows Kits\10'
$sdkVersion = '10.0.28000.0'

$pins = @{
    (Join-Path $rust 'bin\rustc.exe') = 'CA9988AF88B1463F6857FDFE909299FEE50A63260B3E5F7DBCB5B4D3318B27BC'
    (Join-Path $rust 'bin\cargo.exe') = 'C37545EC61D48D31BDEFCE53280ECAB61C4EA54EAACE372FAC6A0316C6E165D9'
    (Join-Path $proxy 'cargo.exe') = '6F4BEF66261261FCB43131BE8720BAB817D403A09EDEC7455C371974B90BDB7E'
}
foreach ($path in $pins.Keys) {
    if ((Get-FileHash -LiteralPath $path).Hash -ne $pins[$path]) { throw 'Rust pin mismatch.' }
}
if (Test-Path -LiteralPath $destination) { throw 'Staging directory already exists.' }
$null = New-Item -Path $destination -ItemType Directory
$payload = Join-Path $destination 'payload'
$null = New-Item -Path $payload -ItemType Directory

function Copy-ToolTree {
    param([string]$Source, [string]$RelativeTarget, [string[]]$Extra = @())
    if (-not (Test-Path -LiteralPath $Source -PathType Container)) { throw "Missing tool directory: $Source" }
    & robocopy.exe $Source (Join-Path $payload $RelativeTarget) /E /XJ /SL /R:0 /W:0 /MT:8 /NFL /NDL /NJH /NJS /NP @Extra
    if ($LASTEXITCODE -ge 8) { throw "Tool copy failed: $RelativeTarget" }
}
Copy-ToolTree $rust 'rustup\toolchains\1.98.1-x86_64-pc-windows-msvc' @('/XD', 'share')
Copy-ToolTree $proxy 'cargo\bin'
Copy-ToolTree (Join-Path $python 'DLLs') 'python\DLLs'
Copy-ToolTree (Join-Path $python 'Lib') 'python\Lib' @('/XD', 'site-packages', '__pycache__')
foreach ($file in 'python.exe','python3.dll','python313.dll','vcruntime140.dll','vcruntime140_1.dll') {
    Copy-Item -LiteralPath (Join-Path $python $file) -Destination (Join-Path $payload 'python')
}
foreach ($part in 'cmd','mingw64','usr','etc') {
    Copy-ToolTree (Join-Path $git $part) "git\$part"
}
Copy-ToolTree (Join-Path $msvc 'bin\Hostx64\x64') 'msvc\bin'
Copy-ToolTree (Join-Path $msvc 'lib\x64') 'msvc\lib'
Copy-ToolTree (Join-Path $msvc 'include') 'msvc\include'
Copy-ToolTree (Join-Path $sdk "Lib\$sdkVersion\ucrt\x64") 'sdk\lib\ucrt'
Copy-ToolTree (Join-Path $sdk "Lib\$sdkVersion\um\x64") 'sdk\lib\um'
Copy-ToolTree (Join-Path $sdk "Include\$sdkVersion") 'sdk\include'
Copy-ToolTree (Join-Path $sdk "bin\$sdkVersion\x64") 'sdk\bin'
foreach ($file in 'label_matrix.py','test_label_matrix.py') {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $file) -Destination $payload
}
if (Get-ChildItem -LiteralPath $payload -Recurse -Force -Attributes ReparsePoint | Select-Object -First 1) {
    throw 'A staged tool is a reparse point.'
}
$archive = Join-Path $destination 'tools.tar'
& "$env:SystemRoot\System32\tar.exe" -cf $archive -C $payload .
if ($LASTEXITCODE) { throw 'Tool archive failed.' }
$receipt = [ordered]@{
    schema = 'e012.stage5.synthetic-tools.v1'
    sha256 = (Get-FileHash -LiteralPath $archive).Hash.ToLowerInvariant()
    bytes = (Get-Item -LiteralPath $archive).Length
    toolchain = '1.98.1-x86_64-pc-windows-msvc'
    msvc = '14.52.36328'
    sdk = $sdkVersion
    tools_only = $true
}
$receipt | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $destination 'archive-receipt.json') -Encoding utf8
$receipt | ConvertTo-Json
