#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$vmId = [guid]'44bcbc37-b94a-44be-a953-996873d20b66'
$vm = Get-VM -Id $vmId
if ($vm.Name -ne 'E012-Stage5-Worker-v02' -or $vm.State -ne 'Running' -or
    @(Get-VMNetworkAdapter -VM $vm).Count -or @(Get-VMAssignableDevice -VM $vm).Count -or
    @(Get-VMGpuPartitionAdapter -VM $vm).Count) { throw 'Unexpected guest configuration.' }
$staging = 'D:\codex-runs\e012-stage5-offline-tools-v01'
$archive = Join-Path $staging 'tools.tar'
$metadata = Get-Content -Raw -LiteralPath (Join-Path $staging 'archive-receipt.json') | ConvertFrom-Json
if ((Get-FileHash -LiteralPath $archive).Hash -ne $metadata.sha256) { throw 'Staging archive hash mismatch.' }
$receiptPath = Join-Path $PSScriptRoot 'OFFLINE-TOOLS-SMOKE-RECEIPT-v01.json'
if (Test-Path -LiteralPath $receiptPath) { throw 'Smoke receipt already exists.' }

$credential = Get-Credential -Message 'Enter the E012-Stage5-Worker-v02 local account. This copies tools and tests invented data only.'
if (-not $credential) { throw 'Guest credentials were canceled.' }
try { $session = New-PSSession -VMId $vmId -Credential $credential }
finally { $credential = $null }
try {
    $root = Invoke-Command -Session $session -ScriptBlock {
        $ErrorActionPreference = 'Stop'
        $root = Join-Path $env:ProgramFiles 'Kammi-E012-OfflineTools-v01'
        if (Test-Path -LiteralPath $root) { throw 'Guest tool directory already exists.' }
        $null = New-Item -Path $root -ItemType Directory
        $root
    }
    Write-Host 'Copying the archive into the offline guest.'
    Copy-Item -LiteralPath $archive -ToSession $session -Destination (Join-Path $root 'tools.tar')
    $result = Invoke-Command -Session $session -ArgumentList $root,$metadata.sha256 -ScriptBlock {
        param([string]$Root, [string]$ArchiveHash)
        $ErrorActionPreference = 'Stop'
        $archive = Join-Path $Root 'tools.tar'
        if ((Get-FileHash -LiteralPath $archive).Hash -ne $ArchiveHash) { throw 'Guest archive hash mismatch.' }
        $tools = Join-Path $Root 'tools'
        $null = New-Item -Path $tools -ItemType Directory
        & "$env:SystemRoot\System32\tar.exe" -xf $archive -C $tools
        if ($LASTEXITCODE) { throw 'Guest archive extraction failed.' }
        $work = Join-Path $Root 'synthetic'
        $null = New-Item -Path $work -ItemType Directory
        $env:RUSTUP_HOME = Join-Path $tools 'rustup'
        $env:CARGO_HOME = Join-Path $work 'cargo-home'
        $env:CARGO_NET_OFFLINE = 'true'
        $env:CARGO_BUILD_JOBS = '1'
        $env:Path = "$(Join-Path $tools 'msvc\bin');$(Join-Path $tools 'sdk\bin');$env:Path"
        $env:LIB = "$(Join-Path $tools 'msvc\lib');$(Join-Path $tools 'sdk\lib\ucrt');$(Join-Path $tools 'sdk\lib\um')"
        $env:INCLUDE = "$(Join-Path $tools 'msvc\include');$(Join-Path $tools 'sdk\include\ucrt');$(Join-Path $tools 'sdk\include\um');$(Join-Path $tools 'sdk\include\shared')"
        $python = Join-Path $tools 'python\python.exe'
        $git = Join-Path $tools 'git\cmd\git.exe'
        $cargo = Join-Path $tools 'cargo\bin\cargo.exe'
        $pythonVersion = & $python --version
        if ($LASTEXITCODE) { throw 'Python version check failed.' }
        $gitVersion = & $git --version
        if ($LASTEXITCODE) { throw 'Git version check failed.' }
        $cargoVersion = & $cargo +1.98.1 --version
        if ($LASTEXITCODE -or $cargoVersion -notmatch '^cargo 1\.98\.1 ') { throw 'Cargo version check failed.' }
        $env:RUSTC = Join-Path $tools 'rustup\toolchains\1.98.1-x86_64-pc-windows-msvc\bin\rustc.exe'
        $rustVersion = & $env:RUSTC --version
        if ($LASTEXITCODE -or $rustVersion -notmatch '^rustc 1\.98\.1 ') { throw 'Rust version check failed.' }
        $manifest = Join-Path $work 'Cargo.toml'
        @('[package]', 'name = "e012_synthetic"', 'version = "0.1.0"', 'edition = "2024"') |
            Set-Content -LiteralPath $manifest -Encoding Ascii
        $null = New-Item -Path (Join-Path $work 'src') -ItemType Directory
        '#[test] fn synthetic_sum() { assert_eq!(2 + 2, 4); }' | Set-Content -LiteralPath (Join-Path $work 'src\lib.rs') -Encoding Ascii
        $ErrorActionPreference = 'Continue'
        & $cargo +1.98.1 generate-lockfile --offline --manifest-path $manifest 2>&1 | Out-Host
        if ($LASTEXITCODE) { throw 'Synthetic lockfile generation failed.' }
        & $cargo +1.98.1 test --offline --locked --manifest-path $manifest 2>&1 | Out-Host
        if ($LASTEXITCODE) { throw 'Synthetic Rust compile or test failed.' }
        & $python -I -B (Join-Path $tools 'test_label_matrix.py') 2>&1 | Out-Host
        if ($LASTEXITCODE) { throw 'Synthetic label matrix tests failed.' }
        [pscustomobject]@{python=$pythonVersion; git=$gitVersion; cargo=$cargoVersion; rustc=$rustVersion}
    }
    $receipt = [ordered]@{
        status = 'SYNTHETIC_SMOKE_PASS'
        vm_id = [string]$vmId
        archive_sha256 = $metadata.sha256
        tools = $result | Select-Object python,git,cargo,rustc
        protected_input_delivered = $false
        stage5_executed = $false
        utc = [datetime]::UtcNow.ToString('o')
    }
    $stream = [IO.File]::Open($receiptPath, 'CreateNew', 'Write', 'None')
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($receipt | ConvertTo-Json) + [Environment]::NewLine)
        $stream.Write($bytes, 0, $bytes.Length)
    } finally { $stream.Dispose() }
} finally { Remove-PSSession -Session $session }
