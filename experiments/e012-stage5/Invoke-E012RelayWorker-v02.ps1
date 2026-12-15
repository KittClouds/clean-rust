#Requires -Version 5.1
param(
    [Parameter(Mandatory)][string]$RunRoot,
    [Parameter(Mandatory)][string]$ToolsRoot,
    [Parameter(Mandatory)][string]$WorkRoot,
    [Parameter(Mandatory)][string]$WorkerSid,
    [Parameter(Mandatory)][ValidateRange(120, 1800)][int]$TimeoutSeconds
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($identity.User.Value -cne $WorkerSid -or $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'WORKER_IDENTITY_MISMATCH'
}

$inputs = Join-Path $RunRoot 'input'
$work = $WorkRoot
if ([IO.Path]::GetPathRoot($work) -ne 'D:\') { throw 'WORKER_TARGET_DRIVE_MISMATCH' }
$result = Join-Path $RunRoot 'worker-result'
$custody = Join-Path $RunRoot 'custody'
$runner = Join-Path $PSScriptRoot 'label_matrix.py'
$confine = Join-Path $PSScriptRoot 'run_confined_job.py'
if ((Get-FileHash -LiteralPath $runner).Hash -cne 'DB319F36F02377D24CD341374CF29756EBBECD0C8E9B80B7D8D2A2ED6335B977' -or
    (Get-FileHash -LiteralPath $confine).Hash -cne '701AA9117F625274995BAA306390B701C702194EC33CBB5D54EC759C48674959') {
    throw 'FROZEN_WORKER_DIGEST_MISMATCH'
}

function Assert-Denied([string]$Path, [IO.FileAccess]$Access) {
    try {
        $stream = [IO.File]::Open($Path, 'Open', $Access, 'ReadWrite')
        $stream.Dispose()
        throw 'WORKER_ACCESS_ALLOWED'
    } catch [UnauthorizedAccessException] {}
}

$binding = Join-Path $inputs 'relay-binding.json'
Assert-Denied (Join-Path $custody 'private-canary.txt') 'Read'
Assert-Denied $binding 'Write'
Assert-Denied $runner 'Write'
Assert-Denied (Join-Path $result 'preexisting-canary.txt') 'Write'

$blocked = $false
$tcp = [Net.Sockets.TcpClient]::new()
try {
    $connect = $tcp.ConnectAsync('1.1.1.1',443)
    try {
        if (!$connect.Wait(3000)) { throw 'WORKER_NETWORK_PROBE_TIMEOUT' }
    } catch {
        $reason = $_.Exception.GetBaseException()
        if ($reason -is [Net.Sockets.SocketException] -and $reason.NativeErrorCode -eq 10013) { $blocked = $true }
        else { throw }
    }
} finally { $tcp.Dispose() }
if (!$blocked) { throw 'WORKER_OUTBOUND_POLICY_NOT_VERIFIED' }

$python = Join-Path $ToolsRoot 'python\python.exe'
$cargoHome = Join-Path $work 'cargo-home'
$temporary = Join-Path $work 'tmp'
foreach ($path in $cargoHome, $temporary) {
    if (Test-Path -LiteralPath $path) { throw 'WORKER_SCRATCH_ALREADY_EXISTS' }
    $null = [IO.Directory]::CreateDirectory($path)
}
$systemRoot = [Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)
$child = [Diagnostics.ProcessStartInfo]::new()
$child.FileName = $python
$child.WorkingDirectory = $work
$child.CreateNoWindow = $true
$child.UseShellExecute = $false
$child.EnvironmentVariables.Clear()
foreach ($name in @('SystemRoot','WINDIR')) { $child.EnvironmentVariables[$name] = $systemRoot }
$child.EnvironmentVariables['SystemDrive'] = [IO.Path]::GetPathRoot($systemRoot).TrimEnd('\')
$child.EnvironmentVariables['ComSpec'] = Join-Path $systemRoot 'System32\cmd.exe'
$child.EnvironmentVariables['Path'] = "$(Join-Path $ToolsRoot 'cargo\bin');$(Join-Path $ToolsRoot 'msvc\bin');$(Join-Path $ToolsRoot 'sdk\bin');$systemRoot\System32;$systemRoot"
$child.EnvironmentVariables['LIB'] = "$(Join-Path $ToolsRoot 'msvc\lib');$(Join-Path $ToolsRoot 'sdk\lib\ucrt');$(Join-Path $ToolsRoot 'sdk\lib\um')"
$child.EnvironmentVariables['INCLUDE'] = "$(Join-Path $ToolsRoot 'msvc\include');$(Join-Path $ToolsRoot 'sdk\include\ucrt');$(Join-Path $ToolsRoot 'sdk\include\um');$(Join-Path $ToolsRoot 'sdk\include\shared')"
$child.EnvironmentVariables['RUSTUP_HOME'] = Join-Path $ToolsRoot 'rustup'
$child.EnvironmentVariables['CARGO_HOME'] = $cargoHome
$child.EnvironmentVariables['CARGO_NET_OFFLINE'] = 'true'
$child.EnvironmentVariables['CARGO_BUILD_JOBS'] = '1'
$child.EnvironmentVariables['TEMP'] = $temporary
$child.EnvironmentVariables['TMP'] = $temporary
$arguments = @('-I', '-B', $confine, '--cwd', $work, '--timeout-seconds', "$TimeoutSeconds", '--max-processes', '64',
    '--max-job-memory-mb', '4096', '--log', (Join-Path $result 'matrix-runner.log'), '--receipt',
    (Join-Path $result 'matrix-job-receipt.json'), '--', $python, '-I', '-B', $runner, $binding, $inputs,
    (Join-Path $work 'matrix-work'), (Join-Path $result 'matrix-output'))
foreach ($arg in $arguments) {
    if ($arg.Contains('"') -or $arg -match '[\r\n]' -or $arg.EndsWith('\')) { throw 'INVALID_WORKER_ARGUMENT' }
}
$child.Arguments = ($arguments | ForEach-Object { '"' + $_ + '"' }) -join ' '
$process = [Diagnostics.Process]::Start($child)
try {
    if (!$process.WaitForExit(($TimeoutSeconds + 15) * 1000)) {
        $process.Kill()
        throw 'WORKER_WRAPPER_TIMEOUT'
    }
    $ret = $process.ExitCode
} finally { $process.Dispose() }

$summary = [ordered]@{
    schema='kammi.e012.stage5-relay-worker-receipt.v1'; worker_sid=$identity.User.Value
    administrative=$false; private_canary_read_denied=$true; inputs_read_only=$true
    existing_receipt_write_denied=$true; outbound_blocked_by_policy=$blocked
    launcher_child_environment_names=@($child.EnvironmentVariables.Keys | Sort-Object)
    worker_private_work_root=$work
    binding_sha256=(Get-FileHash -LiteralPath $binding).Hash.ToLowerInvariant(); exit_code=$ret
}
$stream = [IO.File]::Open((Join-Path $result 'worker-identity.json'), 'CreateNew', 'Write', 'None')
try {
    $encoded = [Text.UTF8Encoding]::new($false).GetBytes(($summary | ConvertTo-Json -Depth 5) + "`n")
    $stream.Write($encoded,0,$encoded.Length)
    $stream.Flush($true)
} finally { $stream.Dispose() }
exit $ret
