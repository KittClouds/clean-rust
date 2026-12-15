#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$exe = 'C:\Program Files\KammiV3\bin\kammid.exe'
$mcpExe = 'C:\Program Files\KammiV3\bin\kammi-mcp.exe'
$expectedExe = '15cd08a20761ab1de9e365103c23a964ef4a1e416de5e9d19d7f09b652f90554'
$expectedMcp = '1419d445f1d79e60235bebc02e2557853dccf01c9b9a47a6e155e7dddfd721dd'
$receipt = Join-Path $PSScriptRoot 'operational-qualification-receipt-v02.json'
$taskName = 'KammiV3LocalGraphDaemon'
if (Test-Path -LiteralPath $receipt) { throw 'RECEIPT_ALREADY_EXISTS' }
$token = [Environment]::GetEnvironmentVariable('KAMMI_V3_WORKER_TOKEN','User')
if ([string]::IsNullOrEmpty($token)) { throw 'WORKER_TOKEN_NOT_CONFIGURED' }
if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant() -cne $expectedExe) { throw 'DAEMON_HASH_MISMATCH' }
if ((Get-FileHash -LiteralPath $mcpExe -Algorithm SHA256).Hash.ToLowerInvariant() -cne $expectedMcp) { throw 'MCP_HASH_MISMATCH' }
$listeners = @(Get-NetTCPConnection -LocalPort 4193 -State Listen -ErrorAction Stop)
if ($listeners.Count -ne 1 -or $listeners[0].LocalAddress -cne '127.0.0.1') { throw 'LOOPBACK_LISTENER_MISMATCH' }
$pidValue = [int]$listeners[0].OwningProcess
$procInfo = Get-CimInstance Win32_Process -Filter "ProcessId = $pidValue" -ErrorAction Stop
if ($procInfo.ExecutablePath -cne $exe) { throw 'RUNNING_IMAGE_PATH_MISMATCH' }
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$owner = Invoke-CimMethod -InputObject $procInfo -MethodName GetOwnerSid -ErrorAction Stop
if ($owner.Sid -cne $identity.User.Value) { throw 'RUNNING_IDENTITY_MISMATCH' }
$health = Invoke-RestMethod -Uri 'http://127.0.0.1:4193/health' -Method Get -TimeoutSec 5

function Invoke-Mcp([string]$Body,[string]$Bearer) {
    $headers = @{}
    if ($Bearer) { $headers.Authorization = "Bearer $Bearer" }
    $code = 0; $content = ''
    try {
        $r = Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:4193/mcp' -Method Post -ContentType 'application/json' -Headers $headers -Body $Body -TimeoutSec 5
        $code = [int]$r.StatusCode; $content = [string]$r.Content
    } catch {
        if ($null -eq $_.Exception.Response) { throw }
        $code = [int]$_.Exception.Response.StatusCode
        $reader = [IO.StreamReader]::new($_.Exception.Response.GetResponseStream())
        try { $content = $reader.ReadToEnd() } finally { $reader.Dispose() }
    }
    $json = $null
    if ($content) { try { $json = $content | ConvertFrom-Json -ErrorAction Stop } catch {} }
    [pscustomobject]@{StatusCode=$code;Json=$json}
}
$initBody = @{jsonrpc='2.0';id=1;method='initialize';params=@{protocolVersion='2025-03-26';capabilities=@{};clientInfo=@{name='kammi-v3-operational-qualification';version='v02'}}} | ConvertTo-Json -Depth 8 -Compress
$unauth = Invoke-Mcp $initBody $null
$invalid = Invoke-Mcp $initBody 'invalid-operational-qualification-token'
$init = Invoke-Mcp $initBody $token
$listBody = @{jsonrpc='2.0';id=2;method='tools/list';params=@{}} | ConvertTo-Json -Compress
$list = Invoke-Mcp $listBody $token
$custodyBody = @{jsonrpc='2.0';id=3;method='tools/call';params=@{name='custody_promote_claim';arguments=@{key='research:qualification-probe';authority_status='verified';evidence_sha256=('0'*64)}}} | ConvertTo-Json -Depth 8 -Compress
$custody = Invoke-Mcp $custodyBody $token
$statsBody = @{jsonrpc='2.0';id=4;method='tools/call';params=@{name='graph_stats';arguments=@{}}} | ConvertTo-Json -Compress
$stats = Invoke-Mcp $statsBody $token
$names = @($list.Json.result.tools | ForEach-Object { [string]$_.name })
$task = Get-ScheduledTask -TaskName $taskName -ErrorAction Stop
$taskSid = ([Security.Principal.NTAccount]::new($task.Principal.UserId)).Translate([Security.Principal.SecurityIdentifier])
$taskAction = [string]$task.Actions.Arguments
$tokenInTaskArguments = $taskAction.Contains($token)
$procArgs = [string]$procInfo.CommandLine
$tokenInProcessArguments = $procArgs.Contains($token)
$sha = [Security.Cryptography.SHA256]::Create()
try { $tokenHash = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($token)))).Replace('-','').ToLowerInvariant() } finally { $sha.Dispose() }
$checks = [ordered]@{
    health_200=($health.status -ceq 'ok' -and $health.server -ceq 'kammi-v3')
    one_loopback_listener=($listeners.Count -eq 1 -and $listeners[0].LocalAddress -ceq '127.0.0.1')
    exact_binary_and_process_owner=($procInfo.ExecutablePath -ceq $exe -and $owner.Sid -ceq $identity.User.Value)
    no_token_401=($unauth.StatusCode -eq 401)
    invalid_token_401=($invalid.StatusCode -eq 401)
    authenticated_worker_initialize=($init.StatusCode -eq 200 -and $init.Json.result.protocolVersion -ceq '2025-03-26')
    worker_tool_count_17=($list.StatusCode -eq 200 -and $names.Count -eq 17)
    custody_tool_hidden=($names -notcontains 'custody_promote_claim')
    custody_call_denied=($custody.Json.error.code -eq -32003)
    graph_stats_read=($stats.StatusCode -eq 200 -and $stats.Json.result.isError -ne $true)
    startup_task_registered=($task.Triggers.Count -gt 0 -and $taskSid.Value -eq $identity.User.Value)
    token_not_in_task_args=(-not $tokenInTaskArguments)
    token_not_in_daemon_commandline=(-not $tokenInProcessArguments)
}
$failed = @($checks.GetEnumerator() | Where-Object { -not $_.Value })
$v1Pid = [int]((Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 8765 -State Listen -ErrorAction Stop | Select-Object -First 1).OwningProcess)
$report = [ordered]@{
    schema='kammi.v3.operational-qualification-receipt/v02'
    status=if($failed.Count){'OPERATIONAL_QUALIFICATION_FAILED'}else{'OPERATIONAL_QUALIFICATION_PASS_LOCAL_DAEMON_ACTIVE'}
    service_manager='Windows Task Scheduler; no SCM Windows Service wrapper'
    startup_task=$taskName
    startup_task_state=[string]$task.State
    startup_trigger='AtLogOn for current user; actual reboot/logon restart not yet observed'
    windows_identity=$identity.Name
    windows_sid=$identity.User.Value
    binary_path=$exe
    kammid_sha256=$expectedExe
    kammi_mcp_sha256=$expectedMcp
    bind_address='127.0.0.1:4193'
    data_directory='D:\kammi-v3-data'
    auth_required=$true
    configured_role='Worker only; no Reviewer or Custody token'
    worker_token_sha256=$tokenHash
    raw_token_recorded=$false
    token_storage='HKCU environment; same-user processes can read it'
    checks=$checks
    failed_checks=@($failed | ForEach-Object { $_.Key })
    health_version=[string]$health.version
    mcp_protocol_version=[string]$health.protocol_version
    process_id=$pidValue
    live_v1_writer_pid=$v1Pid
    report_utc=[DateTime]::UtcNow.ToString('o')
}
$out = ($report | ConvertTo-Json -Depth 8) + [Environment]::NewLine
[IO.File]::WriteAllText($receipt,$out,[Text.UTF8Encoding]::new($false))
Write-Output "OPERATIONAL_STATUS=$($report.status)"
Write-Output "RECEIPT_PATH=$receipt"
Write-Output "PROCESS_ID=$pidValue"
if ($failed.Count) { exit 1 }
