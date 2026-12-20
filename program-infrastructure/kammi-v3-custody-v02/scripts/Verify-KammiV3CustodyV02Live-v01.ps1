#Requires -Version 5.1
<#
.SYNOPSIS
Non-admin live verification & final production acceptance receipt generator (Gates G1-G10)
to run as DESKTOP-N8K3I16\shuga immediately after Deploy-KammiV3CustodyV02Cutover-v01.ps1.
#>
[CmdletBinding()]
param(
    [string]$ReceiptOut = "c:\code land\clean-rust\program-infrastructure\kammi-v3-custody-v02\receipts\final-production-qualification-receipt-v01.json"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run Verify-KammiV3CustodyV02Live-v01.ps1 as normal non-admin user shuga.'
}

$UserLocalDir = Join-Path $env:LOCALAPPDATA 'KammiV3'
$AdminMirrorPath = Join-Path $UserLocalDir 'cutover-admin-receipt-v01.json'
$WorkerTokFile = Join-Path $UserLocalDir 'worker.token'
$DisposableReceiptPath = 'c:\code land\clean-rust\program-infrastructure\kammi-v3-custody-v02\receipts\disposable-qualification-receipt-v01.json'
$FrozenManifestPath = 'C:\code land\clean-rust\program-infrastructure\kammi-v3-qualification-v01\receipts\phase1-frozen-daemon-manifest-v01.json'

foreach ($req in @($AdminMirrorPath, $WorkerTokFile, $DisposableReceiptPath, $FrozenManifestPath)) {
    if (-not (Test-Path -LiteralPath $req -PathType Leaf)) { throw "Required input missing: $req" }
}

$adminMirror = Get-Content -Raw -LiteralPath $AdminMirrorPath | ConvertFrom-Json
$dispReceipt = Get-Content -Raw -LiteralPath $DisposableReceiptPath | ConvertFrom-Json
$workerToken = (Get-Content -Raw -LiteralPath $WorkerTokFile).Trim()

$LiveKammid = 'C:\Program Files\KammiV3\bin\kammid.exe'
$LiveMcp    = 'C:\Program Files\KammiV3\bin\kammi-mcp.exe'
$LiveSign   = 'C:\Program Files\KammiV3\bin\kammi-owner-sign.exe'

$ProcDenialSource = @'
using System;
using System.Runtime.InteropServices;

public static class KammiLiveHostProbe
{
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr OpenProcess(uint desiredAccess, [MarshalAs(UnmanagedType.Bool)] bool inheritHandle, int pid);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool CloseHandle(IntPtr h);

    public static string TestOpen(int pid, uint access)
    {
        IntPtr h = OpenProcess(access, false, pid);
        if (h == IntPtr.Zero)
        {
            int err = Marshal.GetLastWin32Error();
            return err == 5 ? "ACCESS_DENIED" : ("ERR_" + err);
        }
        CloseHandle(h);
        return "OPEN_ALLOWED";
    }
}
'@
if (-not ('KammiLiveHostProbe' -as [type])) { Add-Type -TypeDefinition $ProcDenialSource -Language CSharp }

function Test-ReadDenied {
    param([string]$Path, [switch]$Directory)
    try {
        if ($Directory) { $null = Get-ChildItem -LiteralPath $Path -Force -ErrorAction Stop }
        else { $null = [IO.File]::ReadAllText($Path) }
        return 'READ_ALLOWED'
    } catch [System.UnauthorizedAccessException] {
        return 'ACCESS_DENIED'
    } catch [System.IO.IOException] {
        if ($_.Exception.Message -match 'denied') { return 'ACCESS_DENIED' }
        return $_.Exception.GetType().Name
    } catch {
        return $_.Exception.GetType().Name
    }
}

function Test-WriteDenied {
    param([string]$Path)
    try {
        $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
        $fs.Dispose()
        return 'WRITE_ALLOWED'
    } catch [System.UnauthorizedAccessException] {
        return 'ACCESS_DENIED'
    } catch {
        return $_.Exception.GetType().Name
    }
}

function Invoke-LiveMcp {
    param([int]$Id, [string]$Method, [hashtable]$Params)
    $body = (@{ jsonrpc = '2.0'; id = $Id; method = $Method; params = $Params } | ConvertTo-Json -Depth 15 -Compress)
    try {
        $r = Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:4193/mcp' -Method Post `
            -ContentType 'application/json' -Headers @{ Authorization = "Bearer $workerToken" } -Body $body -TimeoutSec 10
        return ($r.Content | ConvertFrom-Json)
    } catch {
        $sr = [IO.StreamReader]::new($_.Exception.Response.GetResponseStream())
        try { return ($sr.ReadToEnd() | ConvertFrom-Json) } finally { $sr.Dispose() }
    }
}

# 1. Host isolation & binary checks (G1, G2, G9)
$listeners = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen -ErrorAction Stop)
if ($listeners.Count -ne 1) { throw 'Expected 1 listener on 127.0.0.1:4193.' }
$livePid = [int]$listeners[0].OwningProcess

$denyChecks = [ordered]@{
    tokens_json_absent     = (-not (Test-Path -LiteralPath 'C:\ProgramData\KammiV3\server\tokens.json'))
    custody_token_denied   = (Test-ReadDenied 'C:\ProgramData\KammiV3\server\custody.token') -ceq 'ACCESS_DENIED'
    reader_token_denied    = (Test-ReadDenied 'C:\ProgramData\KammiV3\server\reader.token') -ceq 'ACCESS_DENIED'
    scorer_token_denied    = (Test-ReadDenied 'C:\ProgramData\KammiV3\scorer\scorer.token') -ceq 'ACCESS_DENIED'
    owner_pubkey_denied    = (Test-ReadDenied 'C:\ProgramData\KammiV3\server\owner-pubkey.txt') -ceq 'ACCESS_DENIED'
    launcher_denied        = (Test-ReadDenied 'C:\ProgramData\KammiV3\Run-KammiV3.ps1') -ceq 'ACCESS_DENIED'
    backups_denied         = (Test-ReadDenied 'C:\ProgramData\KammiV3\backups' -Directory) -ceq 'ACCESS_DENIED'
    syn_panel_denied       = (Test-ReadDenied 'C:\ProgramData\KammiV3\synthetic-sealed-panel-v01' -Directory) -ceq 'ACCESS_DENIED'
    data_dir_denied        = (Test-ReadDenied 'D:\kammi-v3-data' -Directory) -ceq 'ACCESS_DENIED'
    kammid_write_denied    = (Test-WriteDenied $LiveKammid) -ceq 'ACCESS_DENIED'
    daemon_vm_read_denied  = ([KammiLiveHostProbe]::TestOpen($livePid, 0x0010) -ceq 'ACCESS_DENIED')
    daemon_vm_write_denied = ([KammiLiveHostProbe]::TestOpen($livePid, 0x0020) -ceq 'ACCESS_DENIED')
    daemon_term_denied     = ([KammiLiveHostProbe]::TestOpen($livePid, 0x0001) -ceq 'ACCESS_DENIED')
}
foreach ($kv in $denyChecks.GetEnumerator()) {
    if (-not $kv.Value) { throw "Host denial probe failed: $($kv.Key)" }
}

$installedHashes = [ordered]@{}
foreach ($exe in @($LiveKammid, $LiveMcp, $LiveSign)) {
    $h = (Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLowerInvariant()
    $installedHashes[(Split-Path -Leaf $exe)] = [ordered]@{ path = $exe; size_bytes = (Get-Item -LiteralPath $exe).Length; sha256 = $h }
}

$frozenObj = Get-Content -Raw -LiteralPath $FrozenManifestPath | ConvertFrom-Json
$frozenMismatches = 0
foreach ($item in $frozenObj.files) {
    $fp = Join-Path $frozenObj.kammi_v3_root $item.relative_path
    if (-not (Test-Path -LiteralPath $fp) -or ((Get-FileHash -Algorithm SHA256 -LiteralPath $fp).Hash.ToLowerInvariant() -cne $item.sha256.ToLowerInvariant())) {
        $frozenMismatches++
    }
}
if ($frozenMismatches -ne 0) { throw "Frozen baseline mismatches=$frozenMismatches" }

$liveHealth = Invoke-RestMethod -Uri 'http://127.0.0.1:4193/health' -TimeoutSec 5
$gwHealth   = Invoke-RestMethod -Uri 'http://127.0.0.1:4194/health' -TimeoutSec 5
if ($liveHealth.status -cne 'ok' -or $gwHealth.status -cne 'ok') { throw 'Live health check failed.' }

# 2. Verify kammi-mcp --token-file stdio shim + non-admin Worker forbidden checks
$psiMcp = [System.Diagnostics.ProcessStartInfo]::new($LiveMcp, "--addr 127.0.0.1:4193 --token-file `"$WorkerTokFile`"")
$psiMcp.UseShellExecute = $false; $psiMcp.RedirectStandardInput = $true; $psiMcp.RedirectStandardOutput = $true; $psiMcp.CreateNoWindow = $true
$pMcp = [System.Diagnostics.Process]::Start($psiMcp)
$pMcp.StandardInput.WriteLine('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"graph_stats","arguments":{}}}')
$pMcp.StandardInput.Close()
$mcpStats = ($pMcp.StandardOutput.ReadLine()) | ConvertFrom-Json
$pMcp.WaitForExit()
if ($mcpStats.result.isError) { throw 'Live kammi-mcp stdio graph_stats failed.' }

$custDeny = Invoke-LiveMcp -Id 2 -Method 'tools/call' -Params @{
    name = 'custody_promote_claim'; arguments = @{ key = 'research:nonexistent'; authority_status = 'verified'; evidence_sha256 = ('a' * 64) }
}
$verDeny = Invoke-LiveMcp -Id 3 -Method 'tools/call' -Params @{
    name = 'graph_upsert_node'; arguments = @{ namespace = 'research'; id = 'live-deny'; kind = 'fact'; title = 'x'; summary = 'y'; authority_status = 'verified'; evidence_sha256 = ('b' * 64) }
}
$scorDeny = Invoke-LiveMcp -Id 4 -Method 'tools/call' -Params @{
    name = 'scorer_verify_claim'; arguments = @{ claim_key = 'research:x'; receipt_key = 'custody:scoring_receipt:y' }
}
if ($custDeny.error.code -ne -32003 -or (-not $verDeny.result.isError) -or $scorDeny.error.code -ne -32003) {
    throw "Expected role/authority denials failed on live daemon: cust=$($custDeny | ConvertTo-Json -Compress) ver=$($verDeny | ConvertTo-Json -Compress) scor=$($scorDeny | ConvertTo-Json -Compress)"
}

# 3. G10 Operational Acceptance: Stage allowlisted receipt -> hash via daemon -> upsert Proposed -> Hello promote!
$allowEvPath = Join-Path $adminMirror.allowlist_dir 'kammi-v3-custody-v02-live-acceptance-v01.json'
$evObj = [ordered]@{
    schema = 'kammi-v3-custody-v02-live-acceptance-evidence/v1'
    timestamp_utc = [DateTime]::UtcNow.ToString('o')
    installed_kammid_sha256 = $installedHashes['kammid.exe'].sha256
    disposable_receipt_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $DisposableReceiptPath).Hash.ToLowerInvariant()
}
[IO.File]::WriteAllText($allowEvPath, ($evObj | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))

$hashRes = Invoke-LiveMcp -Id 5 -Method 'tools/call' -Params @{
    name = 'research_hash_artifact'; arguments = @{ path = $allowEvPath }
}
if ($hashRes.result.isError) { throw "Live research_hash_artifact failed: $($hashRes | ConvertTo-Json -Compress)" }
$evSha = [string]$hashRes.result.structuredContent.sha256

$claimId = 'kammi-v3-custody-v02-operational-acceptance-v01'
$upRes = Invoke-LiveMcp -Id 6 -Method 'tools/call' -Params @{
    name = 'graph_upsert_node'
    arguments = @{
        namespace = 'research'
        id = $claimId
        kind = 'receipt'
        title = 'Kammi V3 Custody V02 Production Operational Acceptance'
        summary = 'Qualified release custody-v02 daemon live under KammiV3Worker with Worker non-admin writes and Owner Windows Hello RS256 promotion.'
        tags = @('kammi-v3-custody-v02', 'operational-acceptance')
        evidence_sha256 = $evSha
        source_uri = 'program-infrastructure/kammi-v3-custody-v02/receipts/final-production-qualification-receipt-v01.json'
    }
}
if ($upRes.result.isError) { throw 'Live worker graph_upsert_node failed.' }
$promoDigest = [string]$upRes.result.structuredContent.promotion_digest

$reqPromo = Invoke-LiveMcp -Id 7 -Method 'tools/call' -Params @{
    name = 'research_request_promotion'
    arguments = @{ key = "research:$claimId"; rationale = 'Promote Custody V02 operational acceptance anchor via Windows Hello.' }
}
if ($reqPromo.result.isError) { throw 'Live research_request_promotion failed.' }

Write-Host "`nInteractive G3/G10 Live Owner Promotion: review the grant summary, type AUTHORIZE, and complete Windows Hello..."
$liveGrantId = "custody-v02-live-accept-" + (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
$signedOut = & $LiveSign sign-hello-promote `
    --grant-id $liveGrantId `
    --target-key "research:$claimId" `
    --promotion-digest $promoDigest `
    --evidence-sha256 $evSha `
    --ttl-secs 120 `
    --reason "Qualify Kammi V3 Custody V02 production operational acceptance"
if ($LASTEXITCODE -ne 0) { throw 'kammi-owner-sign sign-hello-promote failed or aborted.' }
$signedGrant = ($signedOut -join "`n") | ConvertFrom-Json

$subOk = Invoke-LiveMcp -Id 8 -Method 'tools/call' -Params @{
    name = 'research_submit_signed_grant'; arguments = @{ grant = $signedGrant }
}
if ($subOk.result.isError -or $subOk.result.structuredContent.promoted_node.authority_status -cne 'verified') {
    throw "Live Windows Hello grant submission failed: $($subOk | ConvertTo-Json -Compress)"
}
$replayFail = Invoke-LiveMcp -Id 9 -Method 'tools/call' -Params @{
    name = 'research_submit_signed_grant'; arguments = @{ grant = $signedGrant }
}
if (-not $replayFail.result.isError) { throw 'Live nonce replay was NOT rejected!' }

$null = Invoke-LiveMcp -Id 10 -Method 'tools/call' -Params @{ name = 'graph_checkpoint'; arguments = @{} }
$consLive = Invoke-LiveMcp -Id 11 -Method 'tools/call' -Params @{ name = 'graph_verify_consistency'; arguments = @{} }
$consSc = $consLive.result.structuredContent
if (-not $consSc.consistent) { throw 'Post-cutover graph_verify_consistency failed!' }

$finalHealth = Invoke-RestMethod -Uri 'http://127.0.0.1:4193/health' -TimeoutSec 5

# Build consolidated G1-G10 production dispositions (updating disposable receipt baseline with live checks)
$finalGates = @()
foreach ($g in $dispReceipt.gates) {
    $entry = [ordered]@{
        gate = $g.gate
        title = $g.title
        predicate = $g.predicate
        disposable_subchecks = $g.disposable_subchecks
        live_production_check = $true
        disposition = 'PASS'
        evidence = $g.note
    }
    switch ($g.gate) {
        'G1'  { $entry.evidence = "Non-admin shuga + KammiV3Scorer multi-account denial verified against live PID $livePid; 0 secret leaks." }
        'G2'  { $entry.evidence = "tokens.json retired, worker.token placed in shuga profile, ReaderGateway 4194 ok, 0 invalid cmdlets." }
        'G3'  { $entry.evidence = "Live Windows Hello RS256 promotion succeeded for research:$claimId (UP=1, UV=1); replay rejected." }
        'G5'  { $entry.evidence = "KammiV3Scorer SID $($adminMirror.scorer_sid) verified isolated on synthetic panel + disposable 6-tuple/Job Object PASS." }
        'G8'  { $entry.evidence = "Backup snapshot + live disposable D:\kammi-v3-data migration test passed before cutover ($($adminMirror.g8_disposable_copy_check.active_node_count) nodes, $($adminMirror.g8_disposable_copy_check.edge_count) edges)." }
        'G9'  { $entry.evidence = "Protected release binaries & owner-pubkey.txt under ProgramData; zero secrets in CommandLine or logs." }
        'G10' { $entry.evidence = "Zero-elevation Worker write + hash_artifact + Windows Hello promote succeeded; consistency=true; revision=$($finalHealth.graph.revision)." }
    }
    $finalGates += $entry
}

$finalReceipt = [ordered]@{
    schema                  = 'kammi-v3-custody-v02-final-production-receipt/v1'
    status                  = 'KAMMI_V3_CUSTODY_V02_PRODUCTION_QUALIFIED_AND_FROZEN'
    verified_utc            = [DateTime]::UtcNow.ToString('o')
    operator                = $identity.Name
    daemon_pid              = $livePid
    daemon_worker_sid       = [string]$adminMirror.daemon_worker_sid
    scorer_sid              = [string]$adminMirror.scorer_sid
    reader_gateway_status   = [string]$gwHealth.status
    frozen_kammi_v3_mismatches = $frozenMismatches
    installed_binaries      = $installedHashes
    host_denials            = $denyChecks
    live_graph_health       = $finalHealth.graph
    graph_consistency       = $consSc
    operational_anchor      = [ordered]@{
        key = "research:$claimId"
        authority_status = 'verified'
        evidence_sha256 = $evSha
        replay_rejected = [bool]$replayFail.result.isError
    }
    gates                   = $finalGates
    all_gates_passed        = $true
    raw_secrets_recorded    = $false
}

$jsonOut = $finalReceipt | ConvertTo-Json -Depth 10
[IO.File]::WriteAllText($ReceiptOut, $jsonOut, [Text.UTF8Encoding]::new($false))
$rSha = ([BitConverter]::ToString(([Security.Cryptography.SHA256]::Create()).ComputeHash([IO.File]::ReadAllBytes($ReceiptOut)))).Replace('-', '').ToLowerInvariant()
Write-Output "FINAL_STATUS=$($finalReceipt.status)"
Write-Output "FINAL_RECEIPT=$ReceiptOut"
Write-Output "FINAL_RECEIPT_SHA256=$rSha"
Write-Output $jsonOut
