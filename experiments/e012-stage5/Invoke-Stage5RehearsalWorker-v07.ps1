[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$TargetRoot,
    [Parameter(Mandatory)][string]$ExpectedSid,
    [Parameter(Mandatory)][string]$RunId,
    [Parameter(Mandatory)][string]$LabelMatrixSha256,
    [Parameter(Mandatory)][string]$ConfinedJobSha256,
    [string]$CustodyProbePath = '',
    [string]$LibraryProtectedUrl = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$resultDir = Join-Path $Root "results\$RunId"
$workDir = Join-Path $Root "work\$RunId"
$inputDir = Join-Path $Root "inputs\$RunId"
$runtimeDir = Join-Path $Root "runtime\$RunId"
$toolsDir = Join-Path $Root 'runtime\tools'

trap {
    try {
        $failPath = Join-Path $resultDir 'worker-failure.txt'
        if (-not (Test-Path -LiteralPath $failPath)) {
            [IO.File]::WriteAllText($failPath, "Line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)")
        }
    } catch {}
    exit 1
}

function Write-NewJson($Path, $Value) {
    $file = [IO.File]::Open($Path, 'CreateNew', 'Write', 'None')
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($Value | ConvertTo-Json -Depth 8) + "`n")
        $file.Write($bytes, 0, $bytes.Length)
    } finally { $file.Dispose() }
}

function Test-OpenDenied($Path, $Access) {
    try {
        $file = [IO.File]::Open($Path, 'Open', $Access, 'ReadWrite')
        $file.Dispose()
        return $false
    } catch [UnauthorizedAccessException] {
        return $true
    }
}

function Test-DeleteDenied($Path) {
    try {
        [IO.File]::Delete($Path)
        return $false
    } catch [UnauthorizedAccessException] {
        return $true
    }
}

function Test-TcpOutboundBlocked([string]$HostIp, [int]$Port, [int]$TimeoutMs = 2000) {
    $client = [Net.Sockets.TcpClient]::new()
    try {
        $task = $client.ConnectAsync($HostIp, $Port)
        $completed = $task.Wait($TimeoutMs)
        if (-not $completed) {
            return @{ blocked = $true; reason = 'connect_timeout' }
        }
        if ($task.IsFaulted) {
            $msg = $task.Exception.GetBaseException().Message
            return @{ blocked = $true; reason = $msg }
        }
        if ($client.Connected) {
            return @{ blocked = $false; reason = 'connected_unexpectedly' }
        }
        return @{ blocked = $true; reason = 'not_connected' }
    } catch {
        return @{ blocked = $true; reason = $_.Exception.GetBaseException().Message }
    } finally {
        $client.Dispose()
    }
}

# 1. Fail-closed identity verification
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($identity.User.Value -ne $ExpectedSid -or
    $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw "Unexpected worker identity: $($identity.User.Value)"
}

# 2. Confirm zero ambient Kammi Library / secret environment variables
$suspiciousEnv = @(Get-ChildItem Env: | Where-Object { $_.Name -match '^(KAMMI_|LEDGER_|LIBRARY_).*TOKEN|SECRET|ADMIN|KEY' } | Select-Object -ExpandProperty Name)
if ($suspiciousEnv.Count -gt 0) {
    throw "Unexpected secret-like environment variables present: $($suspiciousEnv -join ', ')"
}

# 3. Verify frozen runner and Job-Object wrapper hashes
$labelMatrix = Join-Path $runtimeDir 'label_matrix.py'
$confinedJob = Join-Path $runtimeDir 'run_confined_job.py'
$confinedTest = Join-Path $runtimeDir 'test_run_confined_job.py'
if ((Get-FileHash -LiteralPath $labelMatrix -Algorithm SHA256).Hash -ne $LabelMatrixSha256) {
    throw 'Frozen label_matrix.py SHA-256 mismatch.'
}
if ((Get-FileHash -LiteralPath $confinedJob -Algorithm SHA256).Hash -ne $ConfinedJobSha256) {
    throw 'run_confined_job.py SHA-256 mismatch.'
}

# 4. Verify filesystem isolation & create-only result directory semantics
$bindingFile = Join-Path $inputDir 'binding.json'
$canaryFile = Join-Path $resultDir 'preexisting-canary.txt'
$probeNewFile = Join-Path $resultDir 'worker-create-probe.txt'
[IO.File]::WriteAllText($probeNewFile, 'created-by-worker')
$fsChecks = [ordered]@{
    input_write_denied = Test-OpenDenied $bindingFile 'Write'
    runner_write_denied = Test-OpenDenied $labelMatrix 'Write'
    preexisting_receipt_overwrite_denied = Test-OpenDenied $canaryFile 'Write'
    preexisting_receipt_delete_denied = Test-DeleteDenied $canaryFile
    own_new_receipt_delete_denied = Test-DeleteDenied $probeNewFile
    new_receipt_create_allowed = (Test-Path -LiteralPath $probeNewFile)
}
if ($CustodyProbePath) {
    $fsChecks['library_custody_read_denied'] = Test-OpenDenied $CustodyProbePath 'Read'
}

# 5. Verify network isolation (outbound blocked by worker-SID Windows Firewall rule)
$netChecks = [ordered]@{
    outbound_1_1_1_1_443 = Test-TcpOutboundBlocked '1.1.1.1' 443 2000
    outbound_8_8_8_8_53 = Test-TcpOutboundBlocked '8.8.8.8' 53 2000
}
if ($LibraryProtectedUrl) {
    try {
        $resp = Invoke-WebRequest -Uri $LibraryProtectedUrl -UseBasicParsing -TimeoutSec 3 -ErrorAction Stop
        $netChecks['library_loopback_unauthenticated_denied'] = @{ blocked = $false; status = [int]$resp.StatusCode }
    } catch {
        $status = $null
        if ($_.Exception.Response) { $status = [int]$_.Exception.Response.StatusCode }
        $denied = ($status -in @(401, 403)) -or ($null -eq $status)
        $netChecks['library_loopback_unauthenticated_denied'] = @{ blocked = $denied; status = $status; reason = $_.Exception.Message }
    }
}

# 6. Configure offline pinned toolchain environment
$env:RUSTUP_HOME = Join-Path $toolsDir 'rustup'
$env:CARGO_HOME = Join-Path $workDir 'cargo-home'
$env:CARGO_TARGET_DIR = $TargetRoot
$env:CARGO_NET_OFFLINE = 'true'
$env:CARGO_BUILD_JOBS = '1'
$env:TEMP = Join-Path $workDir 'tmp'
$env:TMP = $env:TEMP
New-Item -ItemType Directory -Path $env:CARGO_HOME, $env:TEMP -Force | Out-Null
$env:Path = "$(Join-Path $toolsDir 'cargo\bin');$(Join-Path $toolsDir 'msvc\bin');$(Join-Path $toolsDir 'sdk\bin');$env:SystemRoot\System32;$env:SystemRoot"
$env:LIB = "$(Join-Path $toolsDir 'msvc\lib');$(Join-Path $toolsDir 'sdk\lib\ucrt');$(Join-Path $toolsDir 'sdk\lib\um')"
$env:INCLUDE = "$(Join-Path $toolsDir 'msvc\include');$(Join-Path $toolsDir 'sdk\include\ucrt');$(Join-Path $toolsDir 'sdk\include\um');$(Join-Path $toolsDir 'sdk\include\shared')"

$python = Join-Path $toolsDir 'python\python.exe'
$cargo = Join-Path $toolsDir 'cargo\bin\cargo.exe'
$git = Join-Path $toolsDir 'git\cmd\git.exe'

# 7. Prove Windows Job Object confinement inside the actual E012Stage5Worker SID
$jobTestLog = Join-Path $resultDir 'job-object-selftest.log'
$ErrorActionPreference = 'Continue'
$jobTestOut = & $python -I -B $confinedTest -v 2>&1
$jobTestExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
[IO.File]::WriteAllText($jobTestLog, ($jobTestOut | Out-String))

# 8. Execute full 4-task x 5-variant x 2-repeat (40-pair / 80-run) synthetic matrix under Job Object
$matrixWork = Join-Path $workDir 'matrix-work'
$matrixOut = Join-Path $resultDir 'matrix-output'
$jobReceiptPath = Join-Path $resultDir 'matrix-job-receipt.json'
$jobLogPath = Join-Path $resultDir 'matrix-runner.log'

$ErrorActionPreference = 'Continue'
$null = & $python -I -B $confinedJob `
    --cwd $workDir `
    --timeout-seconds 480 `
    --max-processes 64 `
    --max-job-memory-mb 4096 `
    --log $jobLogPath `
    --receipt $jobReceiptPath `
    -- $python -I -B $labelMatrix $bindingFile $inputDir $matrixWork $matrixOut
$matrixExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'

$jobReceipt = if (Test-Path -LiteralPath $jobReceiptPath) {
    Get-Content -Raw -LiteralPath $jobReceiptPath | ConvertFrom-Json
} else { $null }

$matrixJsonPath = Join-Path $matrixOut 'label-matrix.json'
$matrixJsonSha = if (Test-Path -LiteralPath $matrixJsonPath) {
    (Get-FileHash -LiteralPath $matrixJsonPath -Algorithm SHA256).Hash
} else { $null }

$allFsPass = @($fsChecks.Values | Where-Object { -not $_ }).Count -eq 0
$allNetPass = $netChecks['outbound_1_1_1_1_443'].blocked -and $netChecks['outbound_8_8_8_8_53'].blocked
if ($netChecks.Contains('library_loopback_unauthenticated_denied')) {
    $allNetPass = $allNetPass -and $netChecks['library_loopback_unauthenticated_denied'].blocked
}
$overallPass = $allFsPass -and $allNetPass -and ($jobTestExit -eq 0) -and ($matrixExit -eq 0) -and ($null -ne $matrixJsonSha)

$summary = [ordered]@{
    schema = 'e012.pc.stage5-worker-rehearsal.v1'
    status = if ($overallPass) { 'SYNTHETIC_REHEARSAL_WORKER_PASS' } else { 'SYNTHETIC_REHEARSAL_WORKER_FAIL' }
    run_id = $RunId
    worker_sid = $ExpectedSid
    protected_input_delivered = $false
    stage5_executed = $false
    suspicious_env_vars = $suspiciousEnv
    fs_checks = $fsChecks
    network_checks = $netChecks
    job_object_selftest = [ordered]@{
        exit_code = $jobTestExit
        passed = ($jobTestExit -eq 0)
        log_sha256 = (Get-FileHash -LiteralPath $jobTestLog -Algorithm SHA256).Hash
    }
    matrix_execution = [ordered]@{
        exit_code = $matrixExit
        passed = ($matrixExit -eq 0)
        label_matrix_py_sha256 = $LabelMatrixSha256
        confined_job_py_sha256 = $ConfinedJobSha256
        label_matrix_json_sha256 = $matrixJsonSha
        job_receipt = $jobReceipt
    }
    utc = [datetime]::UtcNow.ToString('o')
}
Write-NewJson (Join-Path $resultDir 'worker-rehearsal-v07.json') $summary
if (-not $overallPass) { exit 1 }
exit 0
