[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Worker', 'AuthorProbe')][string]$Role,
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$TargetRoot,
    [Parameter(Mandatory)][string]$ExpectedSid
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Write-NewJson($Path, $Value) {
    $file = [IO.File]::Open($Path, 'CreateNew', 'Write', 'None')
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($Value | ConvertTo-Json -Depth 5) + "`n")
        $file.Write($bytes, 0, $bytes.Length)
    } finally { $file.Dispose() }
}

function Test-OpenDenied($Path, $Access) {
    try {
        $file = [IO.File]::Open($Path, 'Open', $Access, 'ReadWrite')
        $file.Dispose()
        return $false
    } catch [UnauthorizedAccessException] { return $true }
}

function Invoke-Tool($Path, [string[]]$Arguments) {
    $ErrorActionPreference = 'Continue'
    $output = & $Path @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Synthetic tool failed: $([IO.Path]::GetFileName($Path)) ($LASTEXITCODE)" }
    ($output | Out-String).Trim()
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($identity.User.Value -ne $ExpectedSid -or
    $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Unexpected scheduled task identity.'
}

if ($Role -eq 'AuthorProbe') {
    $probe = Join-Path $Root 'probe'
    $allow = Join-Path $probe 'control.txt'
    [IO.File]::WriteAllText($allow, 'synthetic positive control')
    if ([IO.File]::ReadAllText($allow) -ne 'synthetic positive control') { throw 'Author positive control failed.' }
    $checks = [ordered]@{
        input_read_denied = Test-OpenDenied (Join-Path $Root 'inputs\canary.txt') 'Read'
        input_write_denied = Test-OpenDenied (Join-Path $Root 'inputs\canary.txt') 'Write'
        work_read_denied = Test-OpenDenied (Join-Path $Root 'work\canary.txt') 'Read'
        receipt_read_denied = Test-OpenDenied (Join-Path $Root 'results\canary.txt') 'Read'
        receipt_write_denied = Test-OpenDenied (Join-Path $Root 'results\canary.txt') 'Write'
        worker_code_write_denied = Test-OpenDenied (Join-Path $Root 'runtime\Invoke-Synthetic.ps1') 'Write'
        target_read_denied = Test-OpenDenied (Join-Path $TargetRoot 'canary.txt') 'Read'
    }
    # Check actual task read access. A separate administrator verifies that the task exists.
    $taskService = New-Object -ComObject 'Schedule.Service'
    $taskService.Connect()
    try {
        $null = $taskService.GetFolder('\').GetTask('E012-Stage5-Local-Synthetic-v01')
        $checks.task_access_denied = $false
    } catch [System.Runtime.InteropServices.COMException] {
        # Task Scheduler can hide inaccessible tasks from a caller entirely.
        if (($_.Exception.HResult -band [int64]4294967295) -notin @(2147942402,2147942405)) { throw }
        $checks.task_access_denied = $true
    }
    $pass = @($checks.Values | Where-Object { -not $_ }).Count -eq 0
    Write-NewJson (Join-Path $probe 'author.json') @{ pass = $pass; identity = $ExpectedSid; checks = $checks }
    if (-not $pass) { exit 1 }
    exit 0
}

$work = Join-Path $Root 'work'
$tools = Join-Path $Root 'runtime\tools'
$env:RUSTUP_HOME = Join-Path $tools 'rustup'
$env:CARGO_HOME = Join-Path $work 'cargo-home'
$env:CARGO_TARGET_DIR = $TargetRoot
$env:CARGO_NET_OFFLINE = 'true'
$env:CARGO_BUILD_JOBS = '1'
$env:TEMP = $work
$env:TMP = $work
$env:Path = "$(Join-Path $tools 'msvc\bin');$(Join-Path $tools 'sdk\bin');$env:SystemRoot\System32;$env:SystemRoot"
$env:LIB = "$(Join-Path $tools 'msvc\lib');$(Join-Path $tools 'sdk\lib\ucrt');$(Join-Path $tools 'sdk\lib\um')"
$env:INCLUDE = "$(Join-Path $tools 'msvc\include');$(Join-Path $tools 'sdk\include\ucrt');$(Join-Path $tools 'sdk\include\um');$(Join-Path $tools 'sdk\include\shared')"
$env:RUSTC = Join-Path $tools 'rustup\toolchains\1.98.1-x86_64-pc-windows-msvc\bin\rustc.exe'
$cargo = Join-Path $tools 'cargo\bin\cargo.exe'
$python = Join-Path $tools 'python\python.exe'
$git = Join-Path $tools 'git\cmd\git.exe'
$null = [IO.File]::ReadAllText((Join-Path $Root 'inputs\canary.txt'))
$workerCannotWriteInput = Test-OpenDenied (Join-Path $Root 'inputs\canary.txt') 'Write'
$workerCannotWriteRunner = Test-OpenDenied (Join-Path $Root 'runtime\Invoke-Synthetic.ps1') 'Write'
if (-not ($workerCannotWriteInput -and $workerCannotWriteRunner)) { throw 'Worker read-only binding failed.' }

$manifest = Join-Path $work 'Cargo.toml'
@('[package]', 'name = "e012_synthetic"', 'version = "0.1.0"', 'edition = "2024"') |
    Set-Content -LiteralPath $manifest -Encoding Ascii
$null = New-Item -Path (Join-Path $work 'src') -ItemType Directory
'#[test] fn synthetic_sum() { assert_eq!(2 + 2, 4); }' | Set-Content -LiteralPath (Join-Path $work 'src\lib.rs') -Encoding Ascii
Set-Location -LiteralPath $work
$cargoVersion = Invoke-Tool $cargo @('+1.98.1', '--version')
$rustVersion = Invoke-Tool $env:RUSTC @('--version')
if ($cargoVersion -notmatch '^cargo 1\.98\.1 ' -or $rustVersion -notmatch '^rustc 1\.98\.1 ') {
    throw 'Synthetic toolchain mismatch.'
}
$null = Invoke-Tool $cargo @('+1.98.1', 'generate-lockfile', '--offline', '--manifest-path', $manifest)
$null = Invoke-Tool $cargo @('+1.98.1', 'test', '--offline', '--locked', '--no-run', '--manifest-path', $manifest)
$binary = @(Get-ChildItem -LiteralPath (Join-Path $TargetRoot 'debug\deps') -Filter 'e012_synthetic-*.exe' -File)
if ($binary.Count -ne 1) { throw 'Unexpected synthetic executable count.' }
$linkedTest = Join-Path $work 'e012-synthetic-test.exe'
Copy-Item -LiteralPath $binary[0].FullName -Destination $linkedTest
if ((Get-FileHash -LiteralPath $binary[0].FullName).Hash -ne (Get-FileHash -LiteralPath $linkedTest).Hash) {
    throw 'Synthetic copy hash mismatch.'
}
$rustTest = Invoke-Tool $linkedTest @()
$pythonTests = Invoke-Tool $python @('-I', '-B', (Join-Path $tools 'test_label_matrix.py'))
Write-NewJson (Join-Path $Root 'results\worker.json') @{
    status = 'SYNTHETIC_SMOKE_PASS'; identity = $ExpectedSid
    read_only_input = $workerCannotWriteInput; read_only_runner = $workerCannotWriteRunner
    cargo = $cargoVersion; rustc = $rustVersion
    python = Invoke-Tool $python @('--version'); git = Invoke-Tool $git @('--version')
    rust_test = $rustTest; python_tests = $pythonTests
    protected_input_delivered = $false; stage5_executed = $false
}
