#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$exe = 'C:\Program Files\KammiV3\bin\kammid.exe'
$mcpExe = 'C:\Program Files\KammiV3\bin\kammi-mcp.exe'
$expectedExe = '15cd08a20761ab1de9e365103c23a964ef4a1e416de5e9d19d7f09b652f90554'
$expectedMcp = '1419d445f1d79e60235bebc02e2557853dccf01c9b9a47a6e155e7dddfd721dd'
$dataDir = 'D:\kammi-v3-data'
$logDir = 'D:\kammi-preservation\kammi-v3-operational-qualification-v01'
$receipt = Join-Path $logDir 'operational-qualification-receipt-v01.json'
$taskName = 'KammiV3LocalGraphDaemon'

if (Test-Path -LiteralPath $receipt) { throw 'RECEIPT_ALREADY_EXISTS' }
if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant() -cne $expectedExe) { throw 'DAEMON_HASH_MISMATCH' }
if ((Get-FileHash -LiteralPath $mcpExe -Algorithm SHA256).Hash.ToLowerInvariant() -cne $expectedMcp) { throw 'MCP_HASH_MISMATCH' }
try {
    $probe = [IO.File]::Open($exe,[IO.FileMode]::Open,[IO.FileAccess]::Write,[IO.FileShare]::ReadWrite)
    $probe.Dispose()
    throw 'INSTALL_BINARY_WRITABLE_TO_CURRENT_USER'
} catch {
    if ($_.Exception.Message -eq 'INSTALL_BINARY_WRITABLE_TO_CURRENT_USER') { throw }
    $installWriteDenied = $true
}
if (Get-NetTCPConnection -LocalPort 4193 -State Listen -ErrorAction SilentlyContinue) { throw 'PORT_4193_ALREADY_IN_USE' }
if (-not (Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 8765 -State Listen -ErrorAction SilentlyContinue)) { throw 'V1_WRITER_NOT_PRESENT' }
if (Test-Path -LiteralPath $dataDir) { throw 'DATA_DIRECTORY_ALREADY_EXISTS' }
if (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue) { throw 'STARTUP_TASK_ALREADY_EXISTS' }

$clientToken = [Environment]::GetEnvironmentVariable('KAMMI_V3_TOKEN','User')
$workerToken = [Environment]::GetEnvironmentVariable('KAMMI_V3_WORKER_TOKEN','User')
if ($clientToken -and $workerToken -and $clientToken -cne $workerToken) { throw 'EXISTING_TOKEN_BINDINGS_DISAGREE' }
$token = $workerToken
if (-not $token) { $token = $clientToken }
$tokenCreated = $false
if (-not $token) {
    $raw = [byte[]]::new(32)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($raw) } finally { $rng.Dispose() }
    $token = [Convert]::ToBase64String($raw).TrimEnd('=').Replace('+','-').Replace('/','_')
    [Array]::Clear($raw,0,$raw.Length)
    $tokenCreated = $true
}
[Environment]::SetEnvironmentVariable('KAMMI_V3_TOKEN',$token,'User')
[Environment]::SetEnvironmentVariable('KAMMI_V3_WORKER_TOKEN',$token,'User')
$oldClient = [Environment]::GetEnvironmentVariable('KAMMI_V3_TOKEN','Process')
$oldWorker = [Environment]::GetEnvironmentVariable('KAMMI_V3_WORKER_TOKEN','Process')
$env:KAMMI_V3_TOKEN = $token
$env:KAMMI_V3_WORKER_TOKEN = $token

function Invoke-Mcp([string]$Body,[string]$Bearer) {
    $headers = @{}
    if ($Bearer) { $headers.Authorization = "Bearer $Bearer" }
    $code = 0; $content = ''
    try {
        $response = Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:4193/mcp' -Method Post -ContentType 'application/json' -Headers $headers -Body $Body -TimeoutSec 5
        $code = [int]$response.StatusCode; $content = [string]$response.Content
    } catch {
        if ($null -eq $_.Exception.Response) { throw }
        $code = [int]$_.Exception.Response.StatusCode
        $reader = [IO.StreamReader]::new($_.Exception.Response.GetResponseStream())
        try { $content = $reader.ReadToEnd() } finally { $reader.Dispose() }
    }
    $json = $null
    if ($content) { try { $json = $content | ConvertFrom-Json -ErrorAction Stop } catch {} }
    return [pscustomobject]@{StatusCode=$code;Json=$json}
}

try {
    [void](New-Item -ItemType Directory -Path $dataDir)
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $acl = Get-Acl -LiteralPath $dataDir
    $acl.SetAccessRuleProtection($true,$false)
    foreach ($rule in @($acl.Access)) { [void]$acl.RemoveAccessRuleSpecific($rule) }
    $inh = [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit
    $none = [Security.AccessControl.PropagationFlags]::None
    $allow = [Security.AccessControl.AccessControlType]::Allow
    foreach ($entry in @(
        @($sid,[Security.AccessControl.FileSystemRights]::FullControl),
        @([Security.Principal.SecurityIdentifier]::new('S-1-5-18'),[Security.AccessControl.FileSystemRights]::FullControl),
        @([Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'),[Security.AccessControl.FileSystemRights]::FullControl)
    )) { $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($entry[0],$entry[1],$inh,$none,$allow)) }
    Set-Acl -LiteralPath $dataDir -AclObject $acl

    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $action = New-ScheduledTaskAction -Execute $exe -Argument "--data-dir `"$dataDir`" --bind 127.0.0.1:4193 --require-auth" -WorkingDirectory (Split-Path -Parent $exe)
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'Kammi V3 loopback graph daemon; authenticated Worker role; separate from the V1 Library writer.' | Out-Null

    $stdout = Join-Path $logDir 'kammid.stdout.log'
    $stderr = Join-Path $logDir 'kammid.stderr.log'
    $proc = Start-Process -FilePath $exe -ArgumentList "--data-dir `"$dataDir`" --bind 127.0.0.1:4193 --require-auth" -WorkingDirectory (Split-Path -Parent $exe) -WindowStyle Hidden -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru
    $health = $null
    for ($n=0; $n -lt 60; $n++) {
        Start-Sleep -Milliseconds 250
        try { $health = Invoke-RestMethod -Uri 'http://127.0.0.1:4193/health' -Method Get -TimeoutSec 2; break } catch {}
        if ($proc.HasExited) { throw "DAEMON_EXITED:$($proc.ExitCode)" }
    }
    if ($null -eq $health) { throw 'HEALTH_TIMEOUT' }
    $listeners = @(Get-NetTCPConnection -LocalPort 4193 -State Listen -ErrorAction Stop)
    if ($listeners.Count -ne 1 -or $listeners[0].LocalAddress -cne '127.0.0.1' -or [int]$listeners[0].OwningProcess -ne $proc.Id) { throw 'LISTENER_BINDING_MISMATCH' }
    $procInfo = Get-CimInstance Win32_Process -Filter "ProcessId = $($proc.Id)" -ErrorAction Stop
    if ($procInfo.ExecutablePath -cne $exe) { throw 'RUNNING_IMAGE_PATH_MISMATCH' }
    $owner = Invoke-CimMethod -InputObject $procInfo -MethodName GetOwnerSid -ErrorAction Stop
    if ($owner.Sid -cne $sid.Value) { throw 'RUNNING_IDENTITY_MISMATCH' }

    $initBody = @{jsonrpc='2.0';id=1;method='initialize';params=@{protocolVersion='2025-03-26';capabilities=@{};clientInfo=@{name='kammi-v3-operational-qualification';version='v01'}}} | ConvertTo-Json -Depth 8 -Compress
    $unauth = Invoke-Mcp $initBody $null
    $invalid = Invoke-Mcp $initBody 'invalid-operational-qualification-token'
    $init = Invoke-Mcp $initBody $token
    $listBody = @{jsonrpc='2.0';id=2;method='tools/list';params=@{}} | ConvertTo-Json -Compress
    $list = Invoke-Mcp $listBody $token
    $custodyBody = @{jsonrpc='2.0';id=3;method='tools/call';params=@{name='custody_promote_claim';arguments=@{key='research:qualification-probe';authority_status='verified';evidence_sha256=('0'*64)}}} | ConvertTo-Json -Depth 8 -Compress
    $custody = Invoke-Mcp $custodyBody $token
    $names = @($list.Json.result.tools | ForEach-Object { [string]$_.name })
    $logLeak = $false
    foreach ($path in @($stdout,$stderr)) { if (Test-Path -LiteralPath $path) { if ([IO.File]::ReadAllText($path).Contains($token)) { $logLeak = $true } } }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $tokenHash = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($token)))).Replace('-','').ToLowerInvariant() } finally { $sha.Dispose() }
    $checks = [ordered]@{
        health_200=($health.status -ceq 'ok' -and $health.server -ceq 'kammi-v3')
        loopback_only=($listeners.Count -eq 1 -and $listeners[0].LocalAddress -ceq '127.0.0.1')
        exact_binary_and_identity=($procInfo.ExecutablePath -ceq $exe -and $owner.Sid -ceq $sid.Value)
        missing_token_401=($unauth.StatusCode -eq 401)
        invalid_token_401=($invalid.StatusCode -eq 401)
        worker_initialize=($init.StatusCode -eq 200 -and $init.Json.result.protocolVersion -ceq '2025-03-26')
        worker_tools_17=($list.StatusCode -eq 200 -and $names.Count -eq 17)
        custody_hidden=($names -notcontains 'custody_promote_claim')
        custody_invocation_denied=($custody.Json.error.code -eq -32003)
        secret_absent_from_logs=(-not $logLeak)
    }
    $fail = @($checks.GetEnumerator() | Where-Object { -not $_.Value })
    $task = Get-ScheduledTask -TaskName $taskName -ErrorAction Stop
    $v1Pid = [int]((Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 8765 -State Listen -ErrorAction Stop | Select-Object -First 1).OwningProcess)
    $record = [ordered]@{
        schema='kammi.v3.operational-qualification-receipt/v01'
        status=if($fail.Count){'OPERATIONAL_QUALIFICATION_FAILED'}else{'OPERATIONAL_QUALIFICATION_PASS_LOCAL_DAEMON_ACTIVE'}
        service_manager='Windows Task Scheduler; no SCM service wrapper'
        startup_task=$taskName
        startup_task_state=[string]$task.State
        startup_trigger='AtLogOn for current user; reboot behavior not yet observed'
        windows_identity=$user
        windows_sid=$sid.Value
        binary_path=$exe
        kammid_sha256=$expectedExe
        kammi_mcp_sha256=$expectedMcp
        bind_address='127.0.0.1:4193'
        data_directory=$dataDir
        auth_required=$true
        configured_role='Worker only; no Reviewer or Custody token'
        worker_token_sha256=$tokenHash
        raw_token_recorded=$false
        user_environment_token_storage='HKCU environment; readable by processes running as this Windows user'
        checks=$checks
        failed_checks=@($fail.Name)
        health_version=[string]$health.version
        mcp_protocol_version=[string]$health.protocol_version
        process_id=$proc.Id
        live_v1_writer_pid=$v1Pid
        token_created_for_this_activation=$tokenCreated
        receipt_utc=[DateTime]::UtcNow.ToString('o')
    }
    $out = ($record | ConvertTo-Json -Depth 8) + [Environment]::NewLine
    [IO.File]::WriteAllText($receipt,$out,[Text.UTF8Encoding]::new($false))
    Write-Output "OPERATIONAL_STATUS=$($record.status)"
    Write-Output "RECEIPT=$receipt"
    Write-Output "PROCESS_ID=$($proc.Id)"
    if ($fail.Count) { exit 1 }
} finally {
    if ($oldClient) { $env:KAMMI_V3_TOKEN=$oldClient } else { Remove-Item Env:KAMMI_V3_TOKEN -ErrorAction SilentlyContinue }
    if ($oldWorker) { $env:KAMMI_V3_WORKER_TOKEN=$oldWorker } else { Remove-Item Env:KAMMI_V3_WORKER_TOKEN -ErrorAction SilentlyContinue }
}
