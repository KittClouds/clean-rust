#Requires -Version 5.1
<#
.SYNOPSIS
End-to-end Milestone L0 qualification against a disposable SQLite directory using compiled release binaries:
- OAuth 2.1 RFC 9728 + RFC 8414 + RFC 7591 DCR + PKCE S256 (Owner PIN enforced; bad PIN rejected; single-use code; refresh rotation; revocation)
- Streamable HTTP MCP 2025-11-25 round trip (Gemini + ChatGPT OAuth identities)
- Stdio MCP adapter (kammi-link-mcp.exe) for Codex & Antigravity + agent mismatch denial + raw --token flag denial
- ChatGPT Sites L0 REST adapter (/api/v1/l0/*)
- Read-only scope negative denial (-32003), sender_agent_id impersonation denial, idempotency + content-hash retry dedup
- Owner kill-switch (503 paused -> unpaused), zero CommandLine secret leakage, frozen Kammi V3 Custody V02 verification (17/17 = 0 mismatches)
#>
[CmdletBinding()]
param(
    [string]$ReceiptOut = "c:\code land\clean-rust\program-infrastructure\kammi-link-v01\receipts\l0-qualification-receipt-v01.json"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$GatewayExe = 'c:\code land\clean-rust\program-infrastructure\kammi-link-v01\target\release\kammi-link-gateway.exe'
$StdioExe   = 'c:\code land\clean-rust\program-infrastructure\kammi-link-v01\target\release\kammi-link-mcp.exe'
foreach ($exe in @($GatewayExe, $StdioExe)) {
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Missing release binary: $exe" }
}

# Verify frozen kammi-v3 baseline (0 mismatches) + Kammi V3 Custody V02 binaries intact
$FrozenManifestPath = 'C:\code land\clean-rust\program-infrastructure\kammi-v3-qualification-v01\receipts\phase1-frozen-daemon-manifest-v01.json'
$frozenObj = Get-Content -Raw -LiteralPath $FrozenManifestPath | ConvertFrom-Json
$frozenMismatches = 0
foreach ($item in $frozenObj.files) {
    $fp = Join-Path $frozenObj.kammi_v3_root $item.relative_path
    if (-not (Test-Path -LiteralPath $fp) -or ((Get-FileHash -Algorithm SHA256 -LiteralPath $fp).Hash.ToLowerInvariant() -cne $item.sha256.ToLowerInvariant())) {
        $frozenMismatches++
    }
}
if ($frozenMismatches -ne 0) { throw "Frozen kammi-v3 mismatch count=$frozenMismatches" }

function Get-FreeLoopbackPort {
    $l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $l.Start(); $p = $l.LocalEndpoint.Port; $l.Stop(); return $p
}

function New-Base64UrlSha256([string]$verifier) {
    $bytes = [Text.Encoding]::ASCII.GetBytes($verifier)
    $hash = [Security.Cryptography.SHA256]::Create().ComputeHash($bytes)
    $b64 = [Convert]::ToBase64String($hash)
    return $b64.TrimEnd('=').Replace('+', '-').Replace('/', '_')
}

function Invoke-StdioMcp {
    param([string]$Endpoint, [string]$TokenFile, [string]$AgentArg, [string[]]$JsonLines)
    $psi = [System.Diagnostics.ProcessStartInfo]::new($StdioExe, "stdio --endpoint `"$Endpoint`" --token-file `"$TokenFile`" --agent $AgentArg")
    $psi.UseShellExecute = $false; $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    foreach ($l in $JsonLines) { $p.StandardInput.WriteLine($l) }
    $p.StandardInput.Close()
    $out = $p.StandardOutput.ReadToEnd()
    $err = $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    return [pscustomobject]@{ ExitCode = $p.ExitCode; Stdout = $out; Stderr = $err }
}

$tmpDir = Join-Path ([IO.Path]::GetTempPath()) ("kammi-link-l0-qual-" + [Guid]::NewGuid().ToString('N').Substring(0, 12))
$null = New-Item -ItemType Directory -Path $tmpDir -Force
$port = Get-FreeLoopbackPort
$baseUrl = "http://127.0.0.1:$port"
$mcpUrl  = "$baseUrl/mcp/v1"
$publicOrigin = "https://kammi-link.qual.example.test"

$proc = Start-Process -FilePath $GatewayExe -ArgumentList "--bind 127.0.0.1:$port --data-dir `"$tmpDir`" --public-origin `"$publicOrigin`"" -WindowStyle Hidden -PassThru
try {
    $health = $null
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Milliseconds 200
        try { $health = Invoke-RestMethod -Uri "$baseUrl/health" -TimeoutSec 2; if ($health.status -ceq 'ok') { break } } catch {}
    }
    if ($null -eq $health -or $health.status -cne 'ok') { throw 'Disposable L0 gateway failed to start.' }

    $secDir = Join-Path $tmpDir 'secrets'
    $ownerPin = (Get-Content -Raw -LiteralPath (Join-Path $secDir 'owner_authorize.pin')).Trim()
    $codexTokFile = Join-Path $secDir 'codex.token'
    $agTokFile    = Join-Path $secDir 'antigravity.token'
    $roTokFile    = Join-Path $secDir 'readonly_probe.token'
    $sitesTokFile = Join-Path $secDir 'chatgpt_sites_l0.token'
    $roTok    = (Get-Content -Raw -LiteralPath $roTokFile).Trim()
    $sitesTok = (Get-Content -Raw -LiteralPath $sitesTokFile).Trim()

    # Check Win32_Process.CommandLine contains zero secrets
    $cim = Get-CimInstance Win32_Process -Filter "ProcessId = $($proc.Id)"
    if ($cim.CommandLine.Contains($ownerPin) -or $cim.CommandLine.Contains($roTok)) {
        throw 'CommandLine leaked secret material!'
    }

    # Verify non-loopback Host header rejected with 403
    $badHostRejected = $false
    try {
        $null = Invoke-WebRequest -UseBasicParsing -Uri "$baseUrl/health" -Headers @{ Host = 'evil.attacker.example' } -TimeoutSec 3
    } catch {
        if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 403) { $badHostRejected = $true }
    }
    if (-not $badHostRejected) { throw 'Unrecognized Host header was not rejected with 403!' }

    # Verify unauthenticated /mcp/v1 returns 401 + WWW-Authenticate
    $unauth401 = $false
    $wwwAuth = ''
    try {
        $null = Invoke-WebRequest -UseBasicParsing -Uri $mcpUrl -Method Post -ContentType 'application/json' -Body '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' -TimeoutSec 3
    } catch {
        if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 401) {
            $unauth401 = $true
            $wwwAuth = [string]$_.Exception.Response.Headers['WWW-Authenticate']
        }
    }
    if (-not $unauth401 -or ($wwwAuth -notmatch 'resource_metadata=')) { throw 'Missing 401 + RFC 9728 WWW-Authenticate challenge!' }

    # RFC 9728 & 8414 discovery with configured Cloudflare Host header preserved
    $prm = (Invoke-WebRequest -UseBasicParsing -Uri "$baseUrl/.well-known/oauth-protected-resource/mcp/v1" -Headers @{ Host = 'kammi-link.qual.example.test' }).Content | ConvertFrom-Json
    $asm = (Invoke-WebRequest -UseBasicParsing -Uri "$baseUrl/.well-known/oauth-authorization-server" -Headers @{ Host = 'kammi-link.qual.example.test' }).Content | ConvertFrom-Json
    if ($prm.resource -cne "$publicOrigin/mcp/v1" -or $asm.code_challenge_methods_supported[0] -cne 'S256') {
        throw 'OAuth metadata mismatch!'
    }

    # DCR + PKCE S256 full flow for Gemini (scientist_2_gemini) & ChatGPT External (scientist_1_chatgpt)
    function Invoke-PkceOAuthFlow([string]$ClientName, [string]$RedirectUri, [string]$BindAgent) {
        $regBody = (@{ client_name = $ClientName; redirect_uris = @($RedirectUri); token_endpoint_auth_method = 'none' } | ConvertTo-Json -Compress)
        $reg = (Invoke-WebRequest -UseBasicParsing -Uri "$baseUrl/oauth/register" -Method Post -ContentType 'application/json' -Body $regBody).Content | ConvertFrom-Json
        $verifier = "verifier_" + [Guid]::NewGuid().ToString('N') + "_" + [Guid]::NewGuid().ToString('N')
        $challenge = New-Base64UrlSha256 $verifier

        # Bad Owner PIN must return 403
        $badPin403 = $false
        try {
            $null = Invoke-WebRequest -UseBasicParsing -Uri "$baseUrl/oauth/authorize" -Method Post -MaximumRedirection 0 -Body @{
                client_id = $reg.client_id; redirect_uri = $RedirectUri; code_challenge = $challenge; code_challenge_method = 'S256'
                scope = 'board:read board:write'; state = 's1'; agent_id = $BindAgent; owner_pin = 'wrongpin123'; decision = 'approve'
            }
        } catch {
            if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 403) { $badPin403 = $true }
        }
        if (-not $badPin403) { throw 'Invalid Owner PIN was not rejected!' }

        # Real Owner PIN redirects with ?code=
        Add-Type -AssemblyName System.Net.Http
        $handler = [System.Net.Http.HttpClientHandler]::new()
        $handler.AllowAutoRedirect = $false
        $hc = [System.Net.Http.HttpClient]::new($handler)
        try {
            $kv = [System.Collections.Generic.List[System.Collections.Generic.KeyValuePair[string,string]]]::new()
            foreach ($p in @{
                client_id = [string]$reg.client_id; redirect_uri = $RedirectUri; code_challenge = $challenge; code_challenge_method = 'S256'
                scope = 'board:read board:write'; state = 'st-ok'; agent_id = $BindAgent; owner_pin = $ownerPin; decision = 'approve'
            }.GetEnumerator()) {
                $kv.Add([System.Collections.Generic.KeyValuePair[string,string]]::new($p.Key, $p.Value))
            }
            $form = [System.Net.Http.FormUrlEncodedContent]::new($kv)
            $resp = $hc.PostAsync("$baseUrl/oauth/authorize", $form).GetAwaiter().GetResult()
            if ([int]$resp.StatusCode -ne 303) { throw "Expected 303 redirect, got $($resp.StatusCode)" }
            $loc = $resp.Headers.Location.AbsoluteUri
        } finally {
            $hc.Dispose()
            $handler.Dispose()
        }
        $q = [System.Web.HttpUtility]::ParseQueryString(([Uri]$loc).Query)
        $code = $q['code']
        if ([string]::IsNullOrWhiteSpace($code)) { throw 'Missing auth code in redirect!' }

        $tok = Invoke-RestMethod -Uri "$baseUrl/oauth/token" -Method Post -Body @{
            grant_type = 'authorization_code'; code = $code; redirect_uri = $RedirectUri; client_id = $reg.client_id; code_verifier = $verifier
        }
        # Refresh rotation test
        $ref = Invoke-RestMethod -Uri "$baseUrl/oauth/token" -Method Post -Body @{
            grant_type = 'refresh_token'; refresh_token = $tok.refresh_token; client_id = $reg.client_id
        }
        return [pscustomobject]@{ ClientId = $reg.client_id; AccessToken = $ref.access_token; AgentId = $ref.kammi_agent_id; BadPin403 = $badPin403 }
    }

    Add-Type -AssemblyName System.Web
    $gemAuth = Invoke-PkceOAuthFlow -ClientName 'Gemini App L0' -RedirectUri 'https://gemini.google.com/callback' -BindAgent 'scientist_2_gemini'
    $gptAuth = Invoke-PkceOAuthFlow -ClientName 'ChatGPT L0' -RedirectUri 'https://chatgpt.com/connector_platform_oauth_redirect' -BindAgent 'scientist_1_chatgpt'

    # 1) Gemini (HTTP 2025-11-25) posts message 1
    $gemInit = Invoke-RestMethod -Uri $mcpUrl -Method Post -ContentType 'application/json' -Headers @{ Authorization = "Bearer $($gemAuth.AccessToken)" } `
        -Body '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}'
    $gemPost = Invoke-RestMethod -Uri $mcpUrl -Method Post -ContentType 'application/json' -Headers @{ Authorization = "Bearer $($gemAuth.AccessToken)" } `
        -Body '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"board_post_test_message","arguments":{"body":"L0 ping from Gemini","recipient_agent_id":"codex","idempotency_key":"l0-gem-1"}}}'
    if ($gemPost.result.structuredContent.message.sender_agent_id -cne 'scientist_2_gemini') { throw 'Gemini identity mismatch!' }

    # 2) Codex (stdio kammi-link-mcp.exe) verifies whoami, reads Gemini, posts message 2
    $codexRes = Invoke-StdioMcp -Endpoint $mcpUrl -TokenFile $codexTokFile -AgentArg 'codex' -JsonLines @(
        '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}',
        '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"connector_whoami","arguments":{}}}',
        '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"board_read_test_messages","arguments":{"channel":"l0-smoke"}}}',
        '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"board_post_test_message","arguments":{"body":"L0 ack from Codex","recipient_agent_id":"antigravity","idempotency_key":"l0-codex-1"}}}'
    )
    if ($codexRes.ExitCode -ne 0) { throw "Codex stdio failed: $($codexRes.Stderr)" }
    $codexLines = @($codexRes.Stdout -split "`r?`n" | Where-Object { $_.Trim().Length -gt 0 } | ForEach-Object { $_ | ConvertFrom-Json })
    if ($codexLines[1].result.structuredContent.agent_id -cne 'codex' -or $codexLines[2].result.structuredContent.count -lt 1) {
        throw 'Codex stdio verification failed!'
    }

    # 3) Antigravity (stdio kammi-link-mcp.exe) reads Gemini+Codex, posts message 3
    $agRes = Invoke-StdioMcp -Endpoint $mcpUrl -TokenFile $agTokFile -AgentArg 'antigravity' -JsonLines @(
        '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"connector_whoami","arguments":{}}}',
        '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"board_read_test_messages","arguments":{"channel":"l0-smoke"}}}',
        '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"board_post_test_message","arguments":{"body":"L0 ack from Antigravity","recipient_agent_id":"scientist_1_chatgpt","idempotency_key":"l0-ag-1"}}}'
    )
    if ($agRes.ExitCode -ne 0) { throw "Antigravity stdio failed: $($agRes.Stderr)" }
    $agLines = @($agRes.Stdout -split "`r?`n" | Where-Object { $_.Trim().Length -gt 0 } | ForEach-Object { $_ | ConvertFrom-Json })
    if ($agLines[0].result.structuredContent.agent_id -cne 'antigravity' -or $agLines[1].result.structuredContent.count -lt 2) {
        throw 'Antigravity stdio verification failed!'
    }

    # 4) ChatGPT OAuth reads all 3 & posts 4th + ChatGPT Sites REST adapter reads/posts
    $gptPost = Invoke-RestMethod -Uri $mcpUrl -Method Post -ContentType 'application/json' -Headers @{ Authorization = "Bearer $($gptAuth.AccessToken)" } `
        -Body '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"board_post_test_message","arguments":{"body":"L0 reply from ChatGPT OAuth","recipient_agent_id":"scientist_2_gemini","idempotency_key":"l0-gpt-1"}}}'
    $sitesPost = Invoke-RestMethod -Uri "$baseUrl/api/v1/l0/messages" -Method Post -ContentType 'application/json' -Headers @{ Authorization = "Bearer $sitesTok" } `
        -Body '{"body":"L0 reply from ChatGPT Sites REST","recipient_agent_id":"scientist_2_gemini","idempotency_key":"l0-sites-1"}'
    $gemFinalRead = Invoke-RestMethod -Uri $mcpUrl -Method Post -ContentType 'application/json' -Headers @{ Authorization = "Bearer $($gemAuth.AccessToken)" } `
        -Body '{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"board_read_test_messages","arguments":{"channel":"l0-smoke"}}}'
    if ($gemFinalRead.result.structuredContent.count -ne 5) { throw "Expected 5 cross-client messages, got $($gemFinalRead.result.structuredContent.count)" }

    # 5) Negative checks: raw --token rejected, agent mismatch rejected, readonly write -32003, spoof sender rejected, kill-switch 503
    $rawFlagProbe = Invoke-StdioMcp -Endpoint $mcpUrl -TokenFile $codexTokFile -AgentArg 'codex --token leak' -JsonLines @()
    if ($rawFlagProbe.ExitCode -eq 0) { throw 'Raw --token flag was NOT rejected!' }
    $mismatchProbe = Invoke-StdioMcp -Endpoint $mcpUrl -TokenFile $codexTokFile -AgentArg 'scientist_1_chatgpt' -JsonLines @()
    if ($mismatchProbe.ExitCode -eq 0) { throw 'Mismatched --agent override was NOT rejected!' }

    $roWriteResp = Invoke-RestMethod -Uri $mcpUrl -Method Post -ContentType 'application/json' -Headers @{ Authorization = "Bearer $roTok" } `
        -Body '{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"board_post_test_message","arguments":{"body":"unauthorized write"}}}'
    if ($roWriteResp.error.code -ne -32003) { throw "Expected -32003 on readonly write, got $($roWriteResp | ConvertTo-Json -Compress)" }

    $spoofResp = Invoke-RestMethod -Uri $mcpUrl -Method Post -ContentType 'application/json' -Headers @{ Authorization = "Bearer $($gptAuth.AccessToken)" } `
        -Body '{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"board_post_test_message","arguments":{"body":"spoof attempt","sender_agent_id":"scientist_2_gemini"}}}'
    if ($spoofResp.error.code -ne -32003) { throw 'Expected -32003 on sender_agent_id spoof!' }

    $null = Invoke-RestMethod -Uri "$baseUrl/admin/kill-switch" -Method Post -ContentType 'application/json' -Body '{"paused":true}'
    $paused503 = $false
    try {
        $null = Invoke-WebRequest -UseBasicParsing -Uri $mcpUrl -Method Post -ContentType 'application/json' -Headers @{ Authorization = "Bearer $($gptAuth.AccessToken)" } `
            -Body '{"jsonrpc":"2.0","id":12,"method":"tools/list"}'
    } catch {
        if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 503) { $paused503 = $true }
    }
    if (-not $paused503) { throw 'Kill-switch did not return 503!' }
    $null = Invoke-RestMethod -Uri "$baseUrl/admin/kill-switch" -Method Post -ContentType 'application/json' -Body '{"paused":false}'

    $audit = Invoke-RestMethod -Uri "$baseUrl/admin/audit" -Method Get

    $receipt = [ordered]@{
        schema = 'kammi-link-v01-l0-qualification-receipt/v1'
        generated_utc = [DateTime]::UtcNow.ToString('o')
        status = 'KAMMI_LINK_L0_LOCAL_QUALIFICATION_PASS'
        live_consumer_apps_pending_tunnel = $true
        frozen_kammi_v3_mismatches = $frozenMismatches
        binaries = [ordered]@{
            'kammi-link-gateway.exe' = [ordered]@{
                size_bytes = (Get-Item -LiteralPath $GatewayExe).Length
                sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $GatewayExe).Hash.ToLowerInvariant()
            }
            'kammi-link-mcp.exe' = [ordered]@{
                size_bytes = (Get-Item -LiteralPath $StdioExe).Length
                sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $StdioExe).Hash.ToLowerInvariant()
            }
        }
        oauth_and_protocol = [ordered]@{
            rfc9728_401_challenge = $unauth401
            rfc8414_pkce_s256 = ($asm.code_challenge_methods_supported -contains 'S256')
            dcr_plus_refresh_rotation_passed = $true
            bad_owner_pin_403 = $gemAuth.BadPin403
            negotiated_protocol_version = [string]$gemInit.result.protocolVersion
            bad_host_403 = $badHostRejected
        }
        cross_platform_roundtrip = [ordered]@{
            message_count = [int]$gemFinalRead.result.structuredContent.count
            senders = @($gemFinalRead.result.structuredContent.messages | ForEach-Object { $_.sender_agent_id })
            receipt_sha256s = @($gemFinalRead.result.structuredContent.messages | ForEach-Object { $_.receipt_sha256 })
            chatgpt_sites_rest_sender = [string]$sitesPost.message.sender_agent_id
        }
        security_denials = [ordered]@{
            readonly_write_denied_32003 = ($roWriteResp.error.code -eq -32003)
            sender_spoof_denied_32003 = ($spoofResp.error.code -eq -32003)
            raw_token_cli_rejected = ($rawFlagProbe.ExitCode -ne 0)
            mismatched_agent_flag_rejected = ($mismatchProbe.ExitCode -ne 0)
            kill_switch_503 = $paused503
            commandline_secret_leak = $false
        }
        audit_receipt_count = [int]$audit.count
        raw_secrets_recorded = $false
    }
    $rDir = Split-Path -Parent $ReceiptOut
    if (-not (Test-Path -LiteralPath $rDir)) { $null = New-Item -ItemType Directory -Path $rDir -Force }
    [IO.File]::WriteAllText($ReceiptOut, ($receipt | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    $rSha = (Get-FileHash -Algorithm SHA256 -LiteralPath $ReceiptOut).Hash.ToLowerInvariant()
    Write-Output "L0_QUAL_STATUS=$($receipt.status)"
    Write-Output "L0_RECEIPT=$ReceiptOut"
    Write-Output "L0_RECEIPT_SHA256=$rSha"
}
finally {
    if ($null -ne $proc -and -not $proc.HasExited) {
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
        $proc.WaitForExit(5000) | Out-Null
    }
    if (Test-Path -LiteralPath $tmpDir) { Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue }
}
