[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('AuthorProbe', 'Worker')][string]$Role,
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$TargetRoot,
    [Parameter(Mandatory)][string]$ExpectedSid,
    [Parameter(Mandatory)][string]$RunId,
    [Parameter(Mandatory)][string]$NetworkProbeHost,
    [Parameter(Mandatory)][int]$NetworkProbePort,
    [Parameter(Mandatory)][string]$SyntheticCanaryFile,
    [Parameter(Mandatory)][string]$SyntheticAuthUrl,
    [string]$LabelMatrixSha256 = '',
    [string]$ConfinedJobSha256 = '',
    [string]$ConfinedTestSha256 = '',
    [string]$WorkerTaskName = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$resultDir = if ($Role -eq 'AuthorProbe') { Join-Path $Root "probe\$RunId" } else { Join-Path $Root "results\$RunId" }
$workDir = Join-Path $Root "work\$RunId"
$inputDir = Join-Path $Root "inputs\$RunId"
$runtimeDir = Join-Path $Root "runtime\$RunId"
$toolsDir = Join-Path $Root 'runtime\tools'

trap {
    try {
        $failPath = Join-Path $resultDir "$($Role.ToLowerInvariant())-failure.txt"
        if (-not (Test-Path -LiteralPath $failPath)) {
            [IO.File]::WriteAllText($failPath, "Line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)")
        }
    } catch {}
    exit 1
}

function Write-NewJson($Path, $Value) {
    $file = [IO.File]::Open($Path, 'CreateNew', 'Write', 'None')
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($Value | ConvertTo-Json -Depth 9) + "`n")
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

function Invoke-TcpPolicyProbe([string]$HostIp, [int]$Port, [int]$TimeoutMs = 3000) {
    # Strict classification:
    #   CONNECTED         -> TCP handshake succeeded
    #   BLOCKED_BY_POLICY -> exact Winsock AccessDenied (10013 / WSAEACCES) from Windows Firewall
    #   INCONCLUSIVE      -> timeout or any other socket/network error (NEVER counted as policy pass)
    $client = [Net.Sockets.TcpClient]::new()
    try {
        $task = $client.ConnectAsync($HostIp, $Port)
        $completed = $task.Wait($TimeoutMs)
        if (-not $completed) {
            return [ordered]@{
                target = "${HostIp}:${Port}"
                classification = 'INCONCLUSIVE'
                socket_error = 'TimedOut'
                native_error_code = $null
                detail = "ConnectAsync timed out after ${TimeoutMs}ms"
            }
        }
        if ($task.IsFaulted) {
            $base = $task.Exception.GetBaseException()
            if ($base -is [Net.Sockets.SocketException]) {
                $se = [Net.Sockets.SocketException]$base
                $isPolicy = ($se.SocketErrorCode -eq [Net.Sockets.SocketError]::AccessDenied) -or ($se.NativeErrorCode -eq 10013)
                return [ordered]@{
                    target = "${HostIp}:${Port}"
                    classification = if ($isPolicy) { 'BLOCKED_BY_POLICY' } else { 'INCONCLUSIVE' }
                    socket_error = [string]$se.SocketErrorCode
                    native_error_code = [int]$se.NativeErrorCode
                    detail = $se.Message
                }
            }
            return [ordered]@{
                target = "${HostIp}:${Port}"
                classification = 'INCONCLUSIVE'
                socket_error = $base.GetType().Name
                native_error_code = $null
                detail = $base.Message
            }
        }
        if ($client.Connected) {
            return [ordered]@{
                target = "${HostIp}:${Port}"
                classification = 'CONNECTED'
                socket_error = 'Success'
                native_error_code = 0
                detail = 'TCP handshake succeeded'
            }
        }
        return [ordered]@{
            target = "${HostIp}:${Port}"
            classification = 'INCONCLUSIVE'
            socket_error = 'NotConnected'
            native_error_code = $null
            detail = 'Client not connected without exception'
        }
    } catch {
        $base = $_.Exception.GetBaseException()
        if ($base -is [Net.Sockets.SocketException]) {
            $se = [Net.Sockets.SocketException]$base
            $isPolicy = ($se.SocketErrorCode -eq [Net.Sockets.SocketError]::AccessDenied) -or ($se.NativeErrorCode -eq 10013)
            return [ordered]@{
                target = "${HostIp}:${Port}"
                classification = if ($isPolicy) { 'BLOCKED_BY_POLICY' } else { 'INCONCLUSIVE' }
                socket_error = [string]$se.SocketErrorCode
                native_error_code = [int]$se.NativeErrorCode
                detail = $se.Message
            }
        }
        return [ordered]@{
            target = "${HostIp}:${Port}"
            classification = 'INCONCLUSIVE'
            socket_error = $base.GetType().Name
            native_error_code = $null
            detail = $base.Message
        }
    } finally {
        $client.Dispose()
    }
}

function Invoke-SyntheticAuthProbe([string]$Url) {
    # Strict classification:
    #   DENIED_BY_AUTH -> actual HTTP 401 or 403 response received from synthetic server
    #   ALLOWED        -> actual HTTP 2xx response
    #   INCONCLUSIVE   -> no HTTP response, timeout, connection refused, or unexpected status
    $req = [Net.HttpWebRequest]::Create($Url)
    $req.Method = 'GET'
    $req.Timeout = 3000
    $req.ReadWriteTimeout = 3000
    $req.Proxy = $null
    try {
        $resp = [Net.HttpWebResponse]$req.GetResponse()
        try {
            $code = [int]$resp.StatusCode
            return [ordered]@{
                url = $Url
                classification = if ($code -ge 200 -and $code -lt 300) { 'ALLOWED' } else { 'INCONCLUSIVE' }
                http_status = $code
                detail = "Received HTTP $code"
            }
        } finally { $resp.Dispose() }
    } catch [Net.WebException] {
        $webResp = $_.Exception.Response
        if ($null -ne $webResp -and $webResp -is [Net.HttpWebResponse]) {
            $httpResp = [Net.HttpWebResponse]$webResp
            try {
                $code = [int]$httpResp.StatusCode
                return [ordered]@{
                    url = $Url
                    classification = if ($code -in @(401, 403)) { 'DENIED_BY_AUTH' } else { 'INCONCLUSIVE' }
                    http_status = $code
                    detail = "Received HTTP $code"
                }
            } finally { $httpResp.Dispose() }
        }
        return [ordered]@{
            url = $Url
            classification = 'INCONCLUSIVE'
            http_status = $null
            detail = $_.Exception.Message
        }
    }
}

# 1. Fail-closed identity verification
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($identity.User.Value -ne $ExpectedSid -or
    $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw "Unexpected scheduled task identity: $($identity.User.Value)"
}

if ($Role -eq 'AuthorProbe') {
    $outboundControl = Invoke-TcpPolicyProbe $NetworkProbeHost $NetworkProbePort 3000
    $authDenial = Invoke-SyntheticAuthProbe $SyntheticAuthUrl
    $canaryDenied = Test-OpenDenied $SyntheticCanaryFile 'Read'
    $workerInputsDenied = Test-OpenDenied (Join-Path $inputDir 'binding.json') 'Read'
    $workerResultsDenied = Test-OpenDenied (Join-Path $Root "results\$RunId\preexisting-canary.txt") 'Read'

    $taskDenied = $false
    if ($WorkerTaskName) {
        $taskService = New-Object -ComObject 'Schedule.Service'
        $taskService.Connect()
        try {
            $null = $taskService.GetFolder('\').GetTask($WorkerTaskName)
            $taskDenied = $false
        } catch {
            $hr = $_.Exception.GetBaseException().HResult -band [int64]4294967295
            if ($hr -notin @(2147942402, 2147942405)) { throw }
            $taskDenied = $true
        }
    }

    $probePass = ($outboundControl.classification -eq 'CONNECTED') -and
                 ($authDenial.classification -eq 'DENIED_BY_AUTH') -and
                 $canaryDenied -and $workerInputsDenied -and $workerResultsDenied -and $taskDenied

    $probeSummary = [ordered]@{
        schema = 'e012.pc.stage5-author-probe-v08.v1'
        status = if ($probePass) { 'AUTHOR_PROBE_POSITIVE_CONTROL_AND_DENIAL_PASS' } else { 'AUTHOR_PROBE_FAIL' }
        identity_sid = $ExpectedSid
        outbound_positive_control = $outboundControl
        synthetic_auth_unauthenticated_probe = $authDenial
        denials = [ordered]@{
            synthetic_credential_canary_read_denied = $canaryDenied
            worker_inputs_read_denied = $workerInputsDenied
            worker_results_read_denied = $workerResultsDenied
            worker_task_access_denied = $taskDenied
        }
        utc = [datetime]::UtcNow.ToString('o')
    }
    Write-NewJson (Join-Path $resultDir 'author-probe-v08.json') $probeSummary
    if (-not $probePass) { exit 1 }
    exit 0
}

# === WORKER ROLE ===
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
if ((Get-FileHash -LiteralPath $confinedTest -Algorithm SHA256).Hash -ne $ConfinedTestSha256) {
    throw 'test_run_confined_job.py SHA-256 mismatch.'
}

# 4. Verify filesystem isolation, create-only results, and synthetic credential canary denial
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
    synthetic_credential_canary_read_denied = Test-OpenDenied $SyntheticCanaryFile 'Read'
}

# 5. Strict network & synthetic auth checks (BLOCKED_BY_POLICY / DENIED_BY_AUTH only; INCONCLUSIVE fails!)
$outboundProbe = Invoke-TcpPolicyProbe $NetworkProbeHost $NetworkProbePort 3000
$authProbe = Invoke-SyntheticAuthProbe $SyntheticAuthUrl
$netChecks = [ordered]@{
    outbound_firewall_probe = $outboundProbe
    synthetic_auth_loopback_probe = $authProbe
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

# 7. Prove Windows Job Object confinement inside E012Stage5Worker SID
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
$outboundPass = ($outboundProbe.classification -eq 'BLOCKED_BY_POLICY')
$authPass = ($authProbe.classification -eq 'DENIED_BY_AUTH')
$overallPass = $allFsPass -and $outboundPass -and $authPass -and ($jobTestExit -eq 0) -and ($matrixExit -eq 0) -and ($null -ne $matrixJsonSha)

$summary = [ordered]@{
    schema = 'e012.pc.stage5-worker-rehearsal-v08.v1'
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
Write-NewJson (Join-Path $resultDir 'worker-rehearsal-v08.json') $summary
if (-not $overallPass) { exit 1 }
exit 0
