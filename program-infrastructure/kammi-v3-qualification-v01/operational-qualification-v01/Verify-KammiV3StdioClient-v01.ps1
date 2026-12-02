#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$exe = 'C:\Program Files\KammiV3\bin\kammi-mcp.exe'
$expected = '1419d445f1d79e60235bebc02e2557853dccf01c9b9a47a6e155e7dddfd721dd'
$receipt = Join-Path $PSScriptRoot 'stdio-client-qualification-receipt-v01.json'
if (Test-Path -LiteralPath $receipt) { throw 'RECEIPT_ALREADY_EXISTS' }
if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant() -cne $expected) { throw 'MCP_BINARY_HASH_MISMATCH' }
$token = [Environment]::GetEnvironmentVariable('KAMMI_V3_TOKEN','User')
if ([string]::IsNullOrEmpty($token)) { throw 'CLIENT_TOKEN_NOT_CONFIGURED' }
$old = [Environment]::GetEnvironmentVariable('KAMMI_V3_TOKEN','Process')
$env:KAMMI_V3_TOKEN = $token
try {
    $initialize = @{jsonrpc='2.0';id=1;method='initialize';params=@{protocolVersion='2025-03-26';capabilities=@{};clientInfo=@{name='kammi-v3-stdio-live-check';version='v01'}}} | ConvertTo-Json -Depth 8 -Compress
    $list = @{jsonrpc='2.0';id=2;method='tools/list';params=@{}} | ConvertTo-Json -Compress
    $lines = @($initialize,$list) | & $exe --addr 127.0.0.1:4193
    $exit = $LASTEXITCODE
    $responses = @($lines | ForEach-Object { $_ | ConvertFrom-Json -ErrorAction Stop })
    $ok = $exit -eq 0 -and $responses.Count -eq 2 -and $responses[0].result.protocolVersion -ceq '2025-03-26' -and $responses[0].result.serverInfo.name -ceq 'kammi-v3' -and $responses[1].result.tools.Count -eq 17 -and @($responses[1].result.tools | Where-Object name -eq 'custody_promote_claim').Count -eq 0
    $record = [ordered]@{
        schema='kammi.v3.live-stdio-client-qualification/v01'
        status=if($ok){'LIVE_STDIO_CLIENT_PASS'}else{'LIVE_STDIO_CLIENT_FAIL'}
        client_binary_path=$exe
        client_binary_sha256=$expected
        server='127.0.0.1:4193'
        auth_source='KAMMI_V3_TOKEN process environment; no token argument'
        checks=[ordered]@{initialize=($responses.Count -ge 1 -and $responses[0].result.serverInfo.name -ceq 'kammi-v3');protocol_2025_03_26=($responses.Count -ge 1 -and $responses[0].result.protocolVersion -ceq '2025-03-26');worker_tools_17=($responses.Count -eq 2 -and $responses[1].result.tools.Count -eq 17);custody_tool_hidden=($responses.Count -eq 2 -and @($responses[1].result.tools | Where-Object name -eq 'custody_promote_claim').Count -eq 0);process_exit_zero=($exit -eq 0)}
        raw_token_recorded=$false
        receipt_utc=[DateTime]::UtcNow.ToString('o')
    }
    [IO.File]::WriteAllText($receipt,(($record|ConvertTo-Json -Depth 6)+[Environment]::NewLine),[Text.UTF8Encoding]::new($false))
    Write-Output "STDIO_STATUS=$($record.status)"
    Write-Output "RECEIPT_PATH=$receipt"
    if(-not $ok){exit 1}
} finally {
    if($old){$env:KAMMI_V3_TOKEN=$old}else{Remove-Item Env:KAMMI_V3_TOKEN -ErrorAction SilentlyContinue}
}
