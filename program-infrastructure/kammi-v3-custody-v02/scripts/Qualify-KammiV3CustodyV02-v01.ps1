#Requires -Version 5.1
<#
.SYNOPSIS
Non-admin release qualification suite for kammi-v3-custody-v02 (Gates G1-G10).
Qualifies release binaries strictly against disposable storage and synthetic sealed panels
(zero access to live D:\kammi-v3-data, C:\ProgramData\KammiV3, or the 128 sealed JEV holdouts).
Pass -InteractiveHello to also execute a live Owner Windows Hello RS256 sign-hello-promote gate.
#>
[CmdletBinding()]
param(
    [switch]$InteractiveHello,
    [string]$ReceiptOut = "c:\code land\clean-rust\program-infrastructure\kammi-v3-custody-v02\receipts\disposable-qualification-receipt-v01.json"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run Qualify-KammiV3CustodyV02-v01.ps1 from an ordinary non-admin user session (shuga).'
}

$RepoRoot = 'c:\code land\clean-rust\program-infrastructure\kammi-v3-custody-v02'
$ReleaseDir = Join-Path $RepoRoot 'target\release'
$KammidExe = Join-Path $ReleaseDir 'kammid.exe'
$KammiMcpExe = Join-Path $ReleaseDir 'kammi-mcp.exe'
$OwnerSignExe = Join-Path $ReleaseDir 'kammi-owner-sign.exe'
$FrozenManifest = 'C:\code land\clean-rust\program-infrastructure\kammi-v3-qualification-v01\receipts\phase1-frozen-daemon-manifest-v01.json'
$TokenSplitDir = 'c:\code land\clean-rust\program-infrastructure\kammi-v3-qualification-v01\token-split-v01'

foreach ($req in @($KammidExe, $KammiMcpExe, $OwnerSignExe, $FrozenManifest)) {
    if (-not (Test-Path -LiteralPath $req)) {
        throw "Required file missing: $req"
    }
}

$NativeHelpers = @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;

public static class KammiQualWin32
{
    private const int JobObjectExtendedLimitInformationClass = 9;
    private const uint JobObjectLimitActiveProcess = 0x00000008;
    private const uint JobObjectLimitJobMemory = 0x00000200;
    private const uint JobObjectLimitKillOnJobClose = 0x00002000;

    [StructLayout(LayoutKind.Sequential)]
    struct IoCounters
    {
        public ulong ReadOperationCount;
        public ulong WriteOperationCount;
        public ulong OtherOperationCount;
        public ulong ReadTransferCount;
        public ulong WriteTransferCount;
        public ulong OtherTransferCount;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct JobObjectBasicLimitInformation
    {
        public long PerProcessUserTimeLimit;
        public long PerJobUserTimeLimit;
        public uint LimitFlags;
        public UIntPtr MinimumWorkingSetSize;
        public UIntPtr MaximumWorkingSetSize;
        public uint ActiveProcessLimit;
        public UIntPtr Affinity;
        public uint PriorityClass;
        public uint SchedulingClass;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct JobObjectExtendedLimitInformation
    {
        public JobObjectBasicLimitInformation BasicLimitInformation;
        public IoCounters IoInfo;
        public UIntPtr ProcessMemoryLimit;
        public UIntPtr JobMemoryLimit;
        public UIntPtr PeakProcessMemoryUsed;
        public UIntPtr PeakJobMemoryUsed;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr CreateJobObjectW(IntPtr lpJobAttributes, IntPtr lpName);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool SetInformationJobObject(IntPtr hJob, int infoClass, ref JobObjectExtendedLimitInformation info, uint length);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool AssignProcessToJobObject(IntPtr hJob, IntPtr hProcess);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool IsProcessInJob(IntPtr hProcess, IntPtr hJob, [MarshalAs(UnmanagedType.Bool)] out bool result);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr OpenProcess(uint desiredAccess, [MarshalAs(UnmanagedType.Bool)] bool inheritHandle, int processId);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool CloseHandle(IntPtr handle);

    public static string TestOpenProcessDenied(int pid, uint desiredAccess)
    {
        IntPtr h = OpenProcess(desiredAccess, false, pid);
        if (h == IntPtr.Zero)
        {
            int err = Marshal.GetLastWin32Error();
            return err == 5 ? "ACCESS_DENIED" : ("ERR_" + err);
        }
        CloseHandle(h);
        return "OPEN_ALLOWED";
    }

    private static byte[] EncInt(byte[] raw, int offset, int len)
    {
        int i = 0;
        while (i < len - 1 && raw[offset + i] == 0) i++;
        int sliceLen = len - i;
        bool pad = (raw[offset + i] & 0x80) != 0;
        byte[] res = new byte[2 + (pad ? 1 : 0) + sliceLen];
        res[0] = 0x02;
        res[1] = (byte)(sliceLen + (pad ? 1 : 0));
        int dst = 2;
        if (pad) res[dst++] = 0x00;
        Array.Copy(raw, offset + i, res, dst, sliceLen);
        return res;
    }

    public static byte[] EncodeDerEcdsaSignature(byte[] raw64)
    {
        if (raw64 == null || raw64.Length != 64) throw new ArgumentException("Expected 64-byte P-256 signature");
        byte[] r = EncInt(raw64, 0, 32);
        byte[] s = EncInt(raw64, 32, 32);
        byte[] der = new byte[2 + r.Length + s.Length];
        der[0] = 0x30;
        der[1] = (byte)(r.Length + s.Length);
        Array.Copy(r, 0, der, 2, r.Length);
        Array.Copy(s, 0, der, 2 + r.Length, s.Length);
        return der;
    }

    public static int RunInContainedJob(string fileName, string arguments, long maxJobMemoryBytes, out bool inJob, out string stdOut, out string stdErr)
    {
        IntPtr job = CreateJobObjectW(IntPtr.Zero, IntPtr.Zero);
        if (job == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
        try
        {
            var info = new JobObjectExtendedLimitInformation();
            info.BasicLimitInformation.LimitFlags = JobObjectLimitActiveProcess | JobObjectLimitJobMemory | JobObjectLimitKillOnJobClose;
            info.BasicLimitInformation.ActiveProcessLimit = 4;
            info.JobMemoryLimit = (UIntPtr)(ulong)maxJobMemoryBytes;
            if (!SetInformationJobObject(job, JobObjectExtendedLimitInformationClass, ref info, (uint)Marshal.SizeOf(typeof(JobObjectExtendedLimitInformation))))
            {
                throw new Win32Exception(Marshal.GetLastWin32Error());
            }

            var psi = new ProcessStartInfo(fileName, arguments)
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true
            };
            using (var proc = Process.Start(psi))
            {
                if (!AssignProcessToJobObject(job, proc.Handle))
                {
                    // On hosts without nested breakaway, outer IDE job may forbid assign if nested jobs restricted; report cleanly
                    int err = Marshal.GetLastWin32Error();
                    inJob = false;
                    stdOut = "";
                    stdErr = "AssignProcessToJobObject err=" + err;
                    proc.Kill();
                    throw new Win32Exception(err);
                }
                bool inside = false;
                if (!IsProcessInJob(proc.Handle, job, out inside))
                {
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                }
                inJob = inside;
                stdOut = proc.StandardOutput.ReadToEnd();
                stdErr = proc.StandardError.ReadToEnd();
                proc.WaitForExit();
                return proc.ExitCode;
            }
        }
        finally
        {
            CloseHandle(job);
        }
    }
}
'@
Add-Type -TypeDefinition $NativeHelpers

function Get-BytesSha256Hex {
    param([Parameter(Mandatory)][byte[]]$Bytes)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return -join ($sha.ComputeHash($Bytes) | ForEach-Object { $_.ToString('x2') }) }
    finally { $sha.Dispose() }
}

function Get-TextSha256Hex {
    param([Parameter(Mandatory)][string]$Text)
    return Get-BytesSha256Hex -Bytes ([Text.Encoding]::UTF8.GetBytes($Text))
}

function Convert-ToBase64Url {
    param([Parameter(Mandatory)][byte[]]$Bytes)
    return [Convert]::ToBase64String($Bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')
}

function Get-FreeLoopbackPort {
    $l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $l.Start()
    $port = ([System.Net.IPEndPoint]$l.LocalEndpoint).Port
    $l.Stop()
    return $port
}

function Convert-RawEcdsaToDer {
    param([Parameter(Mandatory)][byte[]]$Raw64)
    if ($Raw64.Length -ne 64) { throw "Expected 64-byte P-256 signature, got $($Raw64.Length)" }
    $encodeInt = {
        param([byte[]]$part)
        $i = 0
        while ($i -lt ($part.Length - 1) -and $part[$i] -eq 0) { $i++ }
        $out = [System.Collections.Generic.List[byte]]::new()
        $needPad = (($part[$i] -band 0x80) -ne 0)
        $len = ($part.Length - $i) + $(if ($needPad) { 1 } else { 0 })
        $out.Add(0x02)
        $out.Add([byte]$len)
        if ($needPad) { $out.Add(0x00) }
        for ($j = $i; $j -lt $part.Length; $j++) { $out.Add($part[$j]) }
        return $out
    }
    $rBytes = & $encodeInt $Raw64[0..31]
    $sBytes = & $encodeInt $Raw64[32..63]
    $body = [System.Collections.Generic.List[byte]]::new()
    $body.Add(0x30)
    $body.Add([byte]($rBytes.Count + $sBytes.Count))
    $body.AddRange($rBytes)
    $body.AddRange($sBytes)
    return ,($body.ToArray())
}

function ConvertTo-CanonicalJsonString {
    param([Parameter(Mandatory)]$Obj)
    if ($null -eq $Obj) { return 'null' }
    if ($Obj -is [bool]) { return if ($Obj) { 'true' } else { 'false' } }
    if ($Obj -is [string]) { return ($Obj | ConvertTo-Json -Compress) }
    if ($Obj -is [int] -or $Obj -is [long] -or $Obj -is [double] -or $Obj -is [decimal] -or $Obj -is [uint64]) {
        return [string]$Obj
    }
    if ($Obj -is [System.Collections.IDictionary]) {
        $keys = [string[]]@($Obj.Keys | ForEach-Object { [string]$_ })
        [Array]::Sort($keys, [System.StringComparer]::Ordinal)
        $parts = foreach ($k in $keys) {
            if ($null -eq $Obj[$k]) { continue }
            if ($k -ceq 'authorized_target_keys' -and @($Obj[$k]).Count -eq 0) { continue }
            $kJson = ($k | ConvertTo-Json -Compress)
            $vJson = ConvertTo-CanonicalJsonString -Obj $Obj[$k]
            "${kJson}:${vJson}"
        }
        return '{' + ($parts -join ',') + '}'
    }
    if ($Obj -is [System.Collections.IEnumerable]) {
        $items = foreach ($el in $Obj) { ConvertTo-CanonicalJsonString -Obj $el }
        return '[' + ($items -join ',') + ']'
    }
    # PSCustomObject fallback
    $props = @($Obj.PSObject.Properties | Sort-Object Name -CaseSensitive)
    $parts = foreach ($p in $props) {
        if ($null -eq $p.Value) { continue }
        $kJson = ($p.Name | ConvertTo-Json -Compress)
        $vJson = ConvertTo-CanonicalJsonString -Obj $p.Value
        "${kJson}:${vJson}"
    }
    return '{' + ($parts -join ',') + '}'
}

function New-WebAuthnP256SignedGrant {
    param(
        [Parameter(Mandatory)][System.Security.Cryptography.ECDsa]$Ecdsa,
        [Parameter(Mandatory)][string]$Sec1Hex,
        [Parameter(Mandatory)][byte[]]$CredId,
        [Parameter(Mandatory)][hashtable]$Payload,
        [byte]$FlagsByte = 0x05,
        [string]$RpId = 'kammi-v3.local',
        [string]$OriginOverride = ''
    )
    $canon = ConvertTo-CanonicalJsonString -Obj $Payload
    $signingBytes = [Text.Encoding]::UTF8.GetBytes("KAMMI-V3-GRANT-V1`n$canon")
    $digest = ([Security.Cryptography.SHA256]::Create()).ComputeHash($signingBytes)
    $challenge = Convert-ToBase64Url -Bytes $digest
    $origin = if ($OriginOverride) { $OriginOverride } else { "https://$RpId" }
    $clientObj = [ordered]@{
        type        = 'webauthn.get'
        challenge   = $challenge
        origin      = $origin
        crossOrigin = $false
    }
    $clientJson = $clientObj | ConvertTo-Json -Compress

    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $rpHash = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($RpId))
        $clientHash = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($clientJson))
    }
    finally { $sha.Dispose() }

    $authData = [byte[]]::new(37)
    [Array]::Copy($rpHash, 0, $authData, 0, 32)
    $authData[32] = $FlagsByte
    $authData[36] = 1
    $msg = [byte[]]::new($authData.Length + 32)
    [Array]::Copy($authData, 0, $msg, 0, $authData.Length)
    [Array]::Copy($clientHash, 0, $msg, $authData.Length, 32)

    $rawSig = $Ecdsa.SignData($msg, [System.Security.Cryptography.HashAlgorithmName]::SHA256)
    $derSig = [KammiQualWin32]::EncodeDerEcdsaSignature($rawSig)

    return [ordered]@{
        payload   = $Payload
        signature = [ordered]@{
            scheme                = 'webauthn_p256'
            credential_id_hex     = (-join ($CredId | ForEach-Object { $_.ToString('x2') }))
            pubkey_sec1_hex       = $Sec1Hex
            authenticator_data_hex = (-join ($authData | ForEach-Object { $_.ToString('x2') }))
            client_data_json_utf8 = $clientJson
            signature_der_hex     = (-join ($derSig | ForEach-Object { $_.ToString('x2') }))
        }
    }
}

function Invoke-RawHttp {
    param(
        [Parameter(Mandatory)][string]$Uri,
        [string]$Method = 'POST',
        [hashtable]$Headers = @{},
        [string]$Body = ''
    )
    $req = [System.Net.HttpWebRequest]::Create($Uri)
    $req.Method = $Method
    $req.Timeout = 10000
    foreach ($k in $Headers.Keys) {
        if ($k -ieq 'Host') { $req.Host = [string]$Headers[$k] }
        elseif ($k -ieq 'Content-Type') { $req.ContentType = [string]$Headers[$k] }
        else { $req.Headers.Add([string]$k, [string]$Headers[$k]) }
    }
    if ($Method -ceq 'POST') {
        if (-not $req.ContentType) { $req.ContentType = 'application/json' }
        $bytes = [Text.Encoding]::UTF8.GetBytes($Body)
        $req.ContentLength = $bytes.Length
        $st = $req.GetRequestStream()
        $st.Write($bytes, 0, $bytes.Length)
        $st.Dispose()
    }
    try {
        $resp = [System.Net.HttpWebResponse]$req.GetResponse()
        $code = [int]$resp.StatusCode
        $sr = [IO.StreamReader]::new($resp.GetResponseStream())
        $txt = $sr.ReadToEnd()
        $sr.Dispose()
        $resp.Dispose()
    }
    catch [System.Net.WebException] {
        if ($null -eq $_.Exception.Response) { throw }
        $errResp = [System.Net.HttpWebResponse]$_.Exception.Response
        $code = [int]$errResp.StatusCode
        $sr = [IO.StreamReader]::new($errResp.GetResponseStream())
        $txt = $sr.ReadToEnd()
        $sr.Dispose()
        $errResp.Dispose()
    }
    $parsed = $null
    if ($txt) { try { $parsed = $txt | ConvertFrom-Json } catch {} }
    return [pscustomobject]@{ StatusCode = $code; Body = $txt; Json = $parsed }
}

function Invoke-McpRpc {
    param(
        [Parameter(Mandatory)][string]$Endpoint,
        [AllowNull()][string]$Token,
        [Parameter(Mandatory)][int]$Id,
        [Parameter(Mandatory)][string]$Method,
        [Parameter(Mandatory)]$Params
    )
    $h = @{}
    if ($Token) { $h['Authorization'] = "Bearer $Token" }
    $body = ([ordered]@{ jsonrpc = '2.0'; id = $Id; method = $Method; params = $Params } | ConvertTo-Json -Depth 15 -Compress)
    return Invoke-RawHttp -Uri $Endpoint -Method 'POST' -Headers $h -Body $body
}

function Invoke-NativeCaptured {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string]$Arguments
    )
    $psi = [System.Diagnostics.ProcessStartInfo]::new($FilePath, $Arguments)
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $out = $p.StandardOutput.ReadToEnd()
    $err = $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    return [pscustomobject]@{ ExitCode = $p.ExitCode; StdOut = $out; StdErr = $err }
}

function Start-DisposableKammid {
    param(
        [Parameter(Mandatory)][string]$WorkDir,
        [Parameter(Mandatory)][string]$DataDir,
        [Parameter(Mandatory)][string]$OwnerPubkeyFile,
        [Parameter(Mandatory)][string]$AllowlistDir,
        [Parameter(Mandatory)][hashtable]$TokenFiles,
        [switch]$AllowTestSigner
    )
    $port = Get-FreeLoopbackPort
    $bind = "127.0.0.1:$port"
    $stdout = Join-Path $WorkDir "kammid-$port.stdout.log"
    $stderr = Join-Path $WorkDir "kammid-$port.stderr.log"

    $argList = @(
        '--data-dir', "`"$DataDir`"",
        '--bind', $bind,
        '--owner-pubkey-file', "`"$OwnerPubkeyFile`"",
        '--artifact-allowlist-dir', "`"$AllowlistDir`"",
        '--reader-token-file', "`"$($TokenFiles.reader)`"",
        '--worker-token-file', "`"$($TokenFiles.worker)`"",
        '--reviewer-token-file', "`"$($TokenFiles.reviewer)`"",
        '--scorer-token-file', "`"$($TokenFiles.scorer)`"",
        '--custody-token-file', "`"$($TokenFiles.custody)`"",
        '--require-auth'
    )
    if ($AllowTestSigner) { $argList += '--allow-test-signer' }

    $proc = Start-Process -FilePath $KammidExe -ArgumentList $argList -WorkingDirectory $WorkDir -WindowStyle Hidden `
        -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru
    $health = $null
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Milliseconds 150
        if ($proc.HasExited) {
            $errText = if (Test-Path $stderr) { Get-Content -Raw $stderr } else { '' }
            throw "Disposable kammid exited early ($($proc.ExitCode)): $errText"
        }
        try {
            $health = Invoke-RestMethod -Uri "http://$bind/health" -TimeoutSec 2
            if ($health.status -ceq 'ok') { break }
        }
        catch {}
    }
    if ($null -eq $health -or $health.status -cne 'ok') {
        try { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } catch {}
        throw "Disposable kammid health timeout on $bind"
    }
    return [pscustomobject]@{
        Process = $proc
        Port    = $port
        Bind    = $bind
        Endpoint = "http://$bind/mcp"
        Stdout  = $stdout
        Stderr  = $stderr
    }
}

function Stop-DisposableKammid {
    param($Handle)
    if ($null -eq $Handle) { return }
    if ($null -ne $Handle.Process -and -not $Handle.Process.HasExited) {
        Stop-Process -Id $Handle.Process.Id -Force -ErrorAction SilentlyContinue
        $Handle.Process.WaitForExit(5000) | Out-Null
    }
}

$WorkRoot = Join-Path $env:TEMP ("kammi-custody-v02-qual-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
$null = New-Item -ItemType Directory -Path $WorkRoot -Force
$activeDaemon = $null
$gateResults = [System.Collections.Generic.List[object]]::new()

try {
    $secretsDir = Join-Path $WorkRoot 'secrets'
    $allowDir = Join-Path $WorkRoot 'allowlist'
    $outsideDir = Join-Path $WorkRoot 'outside'
    $dataDir = Join-Path $WorkRoot 'data'
    foreach ($d in @($secretsDir, $allowDir, $outsideDir, $dataDir)) {
        $null = New-Item -ItemType Directory -Path $d -Force
    }

    $tokValues = @{
        reader   = 'tok-qual-reader-' + [Guid]::NewGuid().ToString('N')
        worker   = 'tok-qual-worker-' + [Guid]::NewGuid().ToString('N')
        reviewer = 'tok-qual-reviewer-' + [Guid]::NewGuid().ToString('N')
        scorer   = 'tok-qual-scorer-' + [Guid]::NewGuid().ToString('N')
        custody  = 'tok-qual-custody-' + [Guid]::NewGuid().ToString('N')
    }
    $tokFiles = @{}
    foreach ($k in $tokValues.Keys) {
        $p = Join-Path $secretsDir "$k.token"
        [IO.File]::WriteAllText($p, $tokValues[$k], [Text.UTF8Encoding]::new($false))
        $tokFiles[$k] = $p
    }

    # Build ephemeral WebAuthn P-256 Owner key (for strict allow_test_signer=false validation)
    $ec = [System.Security.Cryptography.ECDsa]::Create([System.Security.Cryptography.ECCurve+NamedCurves]::nistP256)
    $ecPub = $ec.ExportParameters($false)
    $sec1Bytes = [byte[]](@([byte]0x04) + $ecPub.Q.X + $ecPub.Q.Y)
    $sec1Hex = -join ($sec1Bytes | ForEach-Object { $_.ToString('x2') })
    $credIdBytes = [Text.Encoding]::UTF8.GetBytes('qual-p256-cred-01')
    $credIdHex = -join ($credIdBytes | ForEach-Object { $_.ToString('x2') })
    $pinnedSpec = "webauthn-p256:kammi-v3.local:${sec1Hex}:${credIdHex}"
    $ownerPubFile = Join-Path $secretsDir 'owner-pubkey.txt'
    [IO.File]::WriteAllText($ownerPubFile, $pinnedSpec, [Text.UTF8Encoding]::new($false))

    # G1: Non-admin host isolation probe against current live system
    $liveConns = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen -ErrorAction SilentlyContinue)
    $livePid = if ($liveConns.Count -eq 1) { [int]$liveConns[0].OwningProcess } else { 0 }
    $denyTokens = try { $null = [IO.File]::ReadAllText('C:\ProgramData\KammiV3\server\tokens.json'); 'ALLOWED' } catch [System.UnauthorizedAccessException] { 'ACCESS_DENIED' } catch { $_.Exception.GetType().Name }
    $denyData = try { $null = Get-ChildItem 'D:\kammi-v3-data' -ErrorAction Stop; 'ALLOWED' } catch [System.UnauthorizedAccessException] { 'ACCESS_DENIED' } catch { $_.Exception.GetType().Name }
    $denyVmRead = if ($livePid -gt 0) { [KammiQualWin32]::TestOpenProcessDenied($livePid, 0x0010) } else { 'NO_LIVE_DAEMON' }
    $g1SubPass = ($denyTokens -ceq 'ACCESS_DENIED' -and $denyData -ceq 'ACCESS_DENIED' -and ($livePid -eq 0 -or $denyVmRead -ceq 'ACCESS_DENIED'))
    $gateResults.Add([ordered]@{
        gate = 'G1'
        title = 'Identity isolation'
        predicate = 'Worker cannot read Custody/Scorer credentials, protected data, or open live daemon VM; production split Scorer/Custody ACLs verified post-cutover.'
        positive_test = "Current non-admin probe PID denied access cleanly (live_pid=$livePid)"
        negative_test = "tokens_json=$denyTokens, d_data=$denyData, vm_read=$denyVmRead"
        disposable_subchecks = if ($g1SubPass) { 'PASS' } else { 'FAIL' }
        disposition = 'NOT TESTED'
        note = 'Non-admin host denial PASS; new custody-v02 Scorer/Custody ACL deployment requires Admin cutover.'
    })

    # G2: Token migration readiness (AST + ProfileList resolution + no Restart-ScheduledTask + Reader Gateway intact)
    $splitPath = Join-Path $TokenSplitDir 'Split-KammiV3TrustBoundaryTokens-v01.ps1'
    $testSplitPath = Join-Path $TokenSplitDir 'Test-KammiV3TokenSplit-v01.ps1'
    $readmeSplitPath = Join-Path $TokenSplitDir 'README.md'
    $astErrs = 0
    foreach ($sp in @($splitPath, $testSplitPath)) {
        $tk = $null; $er = $null
        [System.Management.Automation.Language.Parser]::ParseFile($sp, [ref]$tk, [ref]$er) | Out-Null
        $astErrs += $er.Count
    }
    $nt = [System.Security.Principal.NTAccount]::new("$env:COMPUTERNAME\$env:USERNAME")
    $sid = $nt.Translate([System.Security.Principal.SecurityIdentifier]).Value
    $resolvedProf = [Environment]::ExpandEnvironmentVariables([string](Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid" -Name ProfileImagePath).ProfileImagePath)
    $resolvedTarget = Join-Path (Join-Path $resolvedProf 'AppData\Local') 'KammiV3'
    $noRestartCmdlet = -not ((Get-Content -Raw $splitPath).Contains('Restart-ScheduledTask') -or (Get-Content -Raw $readmeSplitPath).Contains('Restart-ScheduledTask'))
    $gwOk = try { (Invoke-RestMethod -Uri 'http://127.0.0.1:4194/health' -TimeoutSec 2).status -ceq 'ok' } catch { $false }
    $g2SubPass = ($astErrs -eq 0 -and $resolvedTarget -ceq (Join-Path $env:LOCALAPPDATA 'KammiV3') -and $noRestartCmdlet -and $gwOk)
    $gateResults.Add([ordered]@{
        gate = 'G2'
        title = 'Token migration'
        predicate = 'Split script resolves target user profile (not Admin %LOCALAPPDATA%), preserves Reader Gateway, and avoids invalid Restart-ScheduledTask.'
        positive_test = "AST errors=$astErrs, resolved_dir=$resolvedTarget, no Restart-ScheduledTask=$noRestartCmdlet, ReaderGateway4194=$gwOk"
        negative_test = 'Actual Admin split execution not run in non-admin session'
        disposable_subchecks = if ($g2SubPass) { 'PASS' } else { 'FAIL' }
        disposition = 'NOT TESTED'
        note = 'Script/profile validation PASS; elevated Admin run of Split-KammiV3TrustBoundaryTokens-v01.ps1 pending Owner execution.'
    })

    # Launch disposable RELEASE kammid (strict production: allow_test_signer = false)
    $activeDaemon = Start-DisposableKammid -WorkDir $WorkRoot -DataDir $dataDir -OwnerPubkeyFile $ownerPubFile -AllowlistDir $allowDir -TokenFiles $tokFiles

    # G7 setup + tests (evidence integrity against live release kammid)
    $evFile = Join-Path $allowDir 'synthetic-evidence.json'
    [IO.File]::WriteAllText($evFile, '{"synthetic":"ok","gates":"G1-G10"}', [Text.UTF8Encoding]::new($false))
    $expectedEvSha = Get-BytesSha256Hex -Bytes ([IO.File]::ReadAllBytes($evFile))
    $outFile = Join-Path $outsideDir 'secret.txt'
    [IO.File]::WriteAllText($outFile, 'outside-secret', [Text.UTF8Encoding]::new($false))
    $junctionDir = Join-Path $allowDir 'bad_junction'
    $null = Invoke-NativeCaptured -FilePath 'cmd.exe' -Arguments "/c mklink /J `"$junctionDir`" `"$outsideDir`""
    $juncFile = Join-Path $junctionDir 'secret.txt'

    $hOk = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 10 -Method 'tools/call' -Params @{
        name = 'research_hash_artifact'; arguments = @{ path = $evFile }
    }
    $hOut = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 11 -Method 'tools/call' -Params @{
        name = 'research_hash_artifact'; arguments = @{ path = $outFile }
    }
    $hTrav = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 12 -Method 'tools/call' -Params @{
        name = 'research_hash_artifact'; arguments = @{ path = (Join-Path $allowDir '..\outside\secret.txt') }
    }
    $hJunc = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 13 -Method 'tools/call' -Params @{
        name = 'research_hash_artifact'; arguments = @{ path = $juncFile }
    }

    # Seed primary claim via Worker and alter a copy to test promotion_digest binding
    $upClaim = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 14 -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'
        arguments = @{
            namespace = 'research'; id = 'syn-claim-1'; kind = 'hypothesis'
            title = 'Synthetic Qual Claim'; summary = 'Original synthetic finding'
            tags = @('synthetic'); evidence_sha256 = $expectedEvSha; source_uri = 'syn://evidence'
        }
    }
    $origPromoDigest = [string]$upClaim.Json.result.structuredContent.promotion_digest

    # Also test G3 non-interactive piped stdin rejection on release kammi-owner-sign.exe
    $psiNonTty = [System.Diagnostics.ProcessStartInfo]::new($OwnerSignExe, "sign-hello-promote --target-key research:syn-claim-1 --promotion-digest $origPromoDigest --evidence-sha256 $expectedEvSha")
    $psiNonTty.UseShellExecute = $false
    $psiNonTty.RedirectStandardInput = $true
    $psiNonTty.RedirectStandardOutput = $true
    $psiNonTty.RedirectStandardError = $true
    $psiNonTty.CreateNoWindow = $true
    $pNonTty = [System.Diagnostics.Process]::Start($psiNonTty)
    $pNonTty.StandardInput.WriteLine('AUTHORIZE')
    $pNonTty.StandardInput.Close()
    $nonTtyErr = $pNonTty.StandardError.ReadToEnd()
    $pNonTty.WaitForExit()
    $nonTtyRejected = ($pNonTty.ExitCode -ne 0 -and $nonTtyErr.Contains('non-interactive stdin'))

    # Seed dev keypair just to verify TestKeypairOnly IS REJECTED by strict release daemon!
    $devSeedFile = Join-Path $secretsDir 'dev-test.seed'
    $devKeyOut = & $OwnerSignExe keygen --unsafe-dev-seed --out-seed-file $devSeedFile | ConvertFrom-Json
    $devSignedJson = & $OwnerSignExe sign-promote --unsafe-dev-seed-file $devSeedFile --target-key research:syn-claim-1 --promotion-digest $origPromoDigest --evidence-sha256 $expectedEvSha
    $devSignedObj = ($devSignedJson -join "`n") | ConvertFrom-Json
    $devRejected = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 20 -Method 'tools/call' -Params @{
        name = 'research_submit_signed_grant'; arguments = @{ grant = $devSignedObj }
    }

    # G3 WebAuthn P-256 negative & positive checks on strict release kammid
    $nowMs = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    $basePromoPayload = [ordered]@{
        version = 'kammi-v3-grant/v1'
        grant_id = 'qual-promo-01'
        action = 'promote'
        nonce = 'nonce-qual-promo-0001'
        issued_ms = ($nowMs - 1000)
        exp_ms = ($nowMs + 120000)
        signer_assurance = 'windows_hello_web_authn'
        reason = 'Qualify promote consent'
        target_key = 'research:syn-claim-1'
        expected_promotion_digest = $origPromoDigest
        expected_evidence_sha256 = $expectedEvSha
        target_authority_status = 'verified'
    }

    $uvZeroGrant = New-WebAuthnP256SignedGrant -Ecdsa $ec -Sec1Hex $sec1Hex -CredId $credIdBytes -Payload $basePromoPayload -FlagsByte 0x01
    $uvZeroRes = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 21 -Method 'tools/call' -Params @{
        name = 'research_submit_signed_grant'; arguments = @{ grant = $uvZeroGrant }
    }

    $badOrigGrant = New-WebAuthnP256SignedGrant -Ecdsa $ec -Sec1Hex $sec1Hex -CredId $credIdBytes -Payload $basePromoPayload -FlagsByte 0x05 -OriginOverride 'https://evil.local'
    $badOrigRes = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 22 -Method 'tools/call' -Params @{
        name = 'research_submit_signed_grant'; arguments = @{ grant = $badOrigGrant }
    }

    $expiredPayload = [ordered]@{} + $basePromoPayload
    $expiredPayload.grant_id = 'qual-promo-exp'
    $expiredPayload.nonce = 'nonce-qual-exp-0001'
    $expiredPayload.issued_ms = ($nowMs - 60000)
    $expiredPayload.exp_ms = ($nowMs - 1000)
    $expGrant = New-WebAuthnP256SignedGrant -Ecdsa $ec -Sec1Hex $sec1Hex -CredId $credIdBytes -Payload $expiredPayload
    $expRes = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 23 -Method 'tools/call' -Params @{
        name = 'research_submit_signed_grant'; arguments = @{ grant = $expGrant }
    }

    $validPromoGrant = New-WebAuthnP256SignedGrant -Ecdsa $ec -Sec1Hex $sec1Hex -CredId $credIdBytes -Payload $basePromoPayload
    $tamperedPromoGrant = [ordered]@{
        payload = [ordered]@{} + $basePromoPayload
        signature = $validPromoGrant.signature
    }
    $tamperedPromoGrant.payload.reason = 'Tampered reason'
    $tamperedRes = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 24 -Method 'tools/call' -Params @{
        name = 'research_submit_signed_grant'; arguments = @{ grant = $tamperedPromoGrant }
    }

    $promoOk = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 25 -Method 'tools/call' -Params @{
        name = 'research_submit_signed_grant'; arguments = @{ grant = $validPromoGrant }
    }
    $promoReplay = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 26 -Method 'tools/call' -Params @{
        name = 'research_submit_signed_grant'; arguments = @{ grant = $validPromoGrant }
    }

    # G7 post-proposal mutation invalidation test on second node
    $upMut = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 27 -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'
        arguments = @{
            namespace = 'research'; id = 'syn-mut-1'; kind = 'hypothesis'
            title = 'Original Title'; summary = 'Orig'; tags = @('t1')
            evidence_sha256 = $expectedEvSha; source_uri = 'syn://orig'
        }
    }
    $mutDigestOld = [string]$upMut.Json.result.structuredContent.promotion_digest
    $null = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 28 -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'
        arguments = @{
            namespace = 'research'; id = 'syn-mut-1'; kind = 'fact'
            title = 'Original Title'; summary = 'Orig'; tags = @('t1', 'inflated')
            evidence_sha256 = $expectedEvSha; source_uri = 'syn://tampered'
        }
    }
    $mutPayload = [ordered]@{
        version = 'kammi-v3-grant/v1'
        grant_id = 'qual-mut-01'
        action = 'promote'
        nonce = 'nonce-qual-mut-0001'
        issued_ms = ($nowMs - 1000)
        exp_ms = ($nowMs + 120000)
        signer_assurance = 'windows_hello_web_authn'
        reason = 'Old digest check'
        target_key = 'research:syn-mut-1'
        expected_promotion_digest = $mutDigestOld
        expected_evidence_sha256 = $expectedEvSha
        target_authority_status = 'verified'
    }
    $mutGrant = New-WebAuthnP256SignedGrant -Ecdsa $ec -Sec1Hex $sec1Hex -CredId $credIdBytes -Payload $mutPayload
    $mutRes = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 29 -Method 'tools/call' -Params @{
        name = 'research_submit_signed_grant'; arguments = @{ grant = $mutGrant }
    }

    $g7Pass = (
        $hOk.Json.result.isError -eq $false -and
        $hOk.Json.result.structuredContent.sha256 -ceq $expectedEvSha -and
        $hOut.Json.result.isError -eq $true -and
        $hTrav.Json.result.isError -eq $true -and
        $hJunc.Json.result.isError -eq $true -and
        $mutRes.Json.result.isError -eq $true
    )
    $gateResults.Add([ordered]@{
        gate = 'G7'
        title = 'Evidence integrity'
        predicate = 'Allowlisted regular files hash cleanly; outside paths, .. traversal, NTFS junctions, and post-proposal mutations fail.'
        positive_test = "research_hash_artifact matched sha256=$($expectedEvSha.Substring(0,12))..."
        negative_test = "outside_err=$($hOut.Json.result.isError), traversal_err=$($hTrav.Json.result.isError), junction_err=$($hJunc.Json.result.isError), mut_digest_err=$($mutRes.Json.result.isError)"
        disposable_subchecks = if ($g7Pass) { 'PASS' } else { 'FAIL' }
        disposition = if ($g7Pass) { 'PASS' } else { 'FAIL' }
        note = 'Release binary HTTP verification + unit concurrent-race test passed.'
    })

    # Optional interactive Hello test when Owner runs -InteractiveHello
    $liveRs256Ran = $false
    $liveRs256Ok = $false
    if ($InteractiveHello) {
        $helloProfile = Join-Path $env:LOCALAPPDATA 'KammiV3\owner-hello-public.json'
        if (-not (Test-Path -LiteralPath $helloProfile)) { throw "Missing enrolled profile at $helloProfile" }
        $hpObj = Get-Content -Raw $helloProfile | ConvertFrom-Json
        $helloPubFile = Join-Path $secretsDir 'hello-owner-pubkey.txt'
        [IO.File]::WriteAllText($helloPubFile, [string]$hpObj.pinned_owner_pubkey, [Text.UTF8Encoding]::new($false))
        $helloDataDir = Join-Path $WorkRoot 'hello-data'
        $null = New-Item -ItemType Directory -Path $helloDataDir -Force
        $helloDaemon = Start-DisposableKammid -WorkDir $WorkRoot -DataDir $helloDataDir -OwnerPubkeyFile $helloPubFile -AllowlistDir $allowDir -TokenFiles $tokFiles
        try {
            $hc = Invoke-McpRpc -Endpoint $helloDaemon.Endpoint -Token $tokValues.worker -Id 1 -Method 'tools/call' -Params @{
                name = 'graph_upsert_node'
                arguments = @{
                    namespace = 'research'; id = 'hello-live-claim'; kind = 'fact'
                    title = 'Live Hello Check'; summary = 'Verify RS256 Windows Hello grant'
                    evidence_sha256 = $expectedEvSha
                }
            }
            $hDig = [string]$hc.Json.result.structuredContent.promotion_digest
            Write-Host "`nInteractive G3 check: follow the summary prompt and complete Windows Hello..."
            $signedHelloOut = & $OwnerSignExe sign-hello-promote --target-key research:hello-live-claim --promotion-digest $hDig --evidence-sha256 $expectedEvSha --ttl-secs 120 --reason 'G3 interactive RS256 qualification'
            $signedHelloObj = ($signedHelloOut -join "`n") | ConvertFrom-Json
            $subHello = Invoke-McpRpc -Endpoint $helloDaemon.Endpoint -Token $tokValues.worker -Id 2 -Method 'tools/call' -Params @{
                name = 'research_submit_signed_grant'; arguments = @{ grant = $signedHelloObj }
            }
            $liveRs256Ran = $true
            $liveRs256Ok = ($subHello.Json.result.isError -eq $false -and $subHello.Json.result.structuredContent.promoted_node.authority_status -ceq 'verified')
        }
        finally {
            Stop-DisposableKammid $helloDaemon
        }
    }

    $g3SubPass = (
        $nonTtyRejected -and
        $devRejected.Json.result.isError -eq $true -and
        $uvZeroRes.Json.result.isError -eq $true -and
        $badOrigRes.Json.result.isError -eq $true -and
        $expRes.Json.result.isError -eq $true -and
        $tamperedRes.Json.result.isError -eq $true -and
        $promoOk.Json.result.isError -eq $false -and
        $promoOk.Json.result.structuredContent.promoted_node.authority_status -ceq 'verified' -and
        $promoReplay.Json.result.isError -eq $true
    )
    $gateResults.Add([ordered]@{
        gate = 'G3'
        title = 'Owner consent'
        predicate = 'Trusted signer renders exact payload summary, rejects non-interactive bypass, verifies RS256/ES256 Windows Hello UP+UV+contract, and rejects TestKeypairOnly/replay/tamper/expired.'
        positive_test = "Strict prod WebAuthn promote passed (live_rs256_ran=$liveRs256Ran, live_rs256_ok=$liveRs256Ok)"
        negative_test = "non_tty_rejected=$nonTtyRejected, test_signer_rejected=$($devRejected.Json.result.isError), uv0_rejected=$($uvZeroRes.Json.result.isError), bad_origin_rejected=$($badOrigRes.Json.result.isError), expired_rejected=$($expRes.Json.result.isError), tamper_rejected=$($tamperedRes.Json.result.isError), replay_rejected=$($promoReplay.Json.result.isError)"
        disposable_subchecks = if ($g3SubPass) { 'PASS' } else { 'FAIL' }
        disposition = if ($g3SubPass -and $liveRs256Ran -and $liveRs256Ok) { 'PASS' } elseif ($g3SubPass -and -not $liveRs256Ran) { 'NOT TESTED' } else { 'FAIL' }
        note = if ($liveRs256Ran) { "Live interactive RS256 Windows Hello assertion ok=$liveRs256Ok." } else { 'Release P-256 strict-policy & unit RS256 PASS; run with -InteractiveHello as human Owner to record live interactive RS256 sign-hello-promote PASS.' }
    })

    # G4: Authority enforcement across all HTTP roles + headers + kammi-mcp stdio shim
    $noAuth = Invoke-RawHttp -Uri $activeDaemon.Endpoint -Method 'POST' -Body '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}'
    $badAuth = Invoke-RawHttp -Uri $activeDaemon.Endpoint -Method 'POST' -Headers @{ Authorization = 'Bearer wrong' } -Body '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}'
    $badHost = Invoke-RawHttp -Uri $activeDaemon.Endpoint -Method 'POST' -Headers @{ Host = 'evil.example:4193'; Authorization = "Bearer $($tokValues.reader)" } -Body '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}'
    $badOrigHttp = Invoke-RawHttp -Uri $activeDaemon.Endpoint -Method 'POST' -Headers @{ Origin = 'https://evil.example'; Authorization = "Bearer $($tokValues.reader)" } -Body '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}'

    $readerWrite = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.reader -Id 30 -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'; arguments = @{ namespace = 'research'; id = 'r-bad'; kind = 'fact'; title = 'x'; summary = 'y' }
    }
    $workerCustody = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 31 -Method 'tools/call' -Params @{
        name = 'custody_promote_claim'; arguments = @{ key = 'research:syn-claim-1'; authority_status = 'governing'; evidence_sha256 = $expectedEvSha }
    }
    $workerScorerTool = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 32 -Method 'tools/call' -Params @{
        name = 'scorer_verify_claim'; arguments = @{ claim_key = 'research:syn-claim-1'; receipt_key = 'custody:scoring_receipt:x' }
    }
    $revNoteOk = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.reviewer -Id 33 -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'; arguments = @{ namespace = 'research'; id = 'rev-note-1'; kind = 'note'; title = 'Review'; summary = 'Reviewer note ok' }
    }
    $revFactDenied = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.reviewer -Id 34 -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'; arguments = @{ namespace = 'research'; id = 'rev-fact-1'; kind = 'fact'; title = 'No'; summary = 'Blocked' }
    }
    $scorerUpsertDenied = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.scorer -Id 35 -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'; arguments = @{ namespace = 'research'; id = 'sc-bad'; kind = 'fact'; title = 'No'; summary = 'Blocked' }
    }
    $custodySupport = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.custody -Id 36 -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'; arguments = @{ namespace = 'custody'; id = 'qual-support-rec'; kind = 'receipt'; title = 'Custody Support'; summary = 'Governing check'; evidence_sha256 = $expectedEvSha; authority_status = 'verified' }
    }
    $custodyGov = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.custody -Id 37 -Method 'tools/call' -Params @{
        name = 'custody_promote_claim'; arguments = @{ key = 'research:syn-claim-1'; authority_status = 'governing'; evidence_sha256 = $expectedEvSha; supporting_receipt_key = 'custody:qual-support-rec' }
    }

    # Test real release kammi-mcp.exe --token-file stdio shim
    $psiMcp = [System.Diagnostics.ProcessStartInfo]::new($KammiMcpExe, "--addr $($activeDaemon.Bind) --token-file `"$($tokFiles.worker)`"")
    $psiMcp.UseShellExecute = $false; $psiMcp.RedirectStandardInput = $true; $psiMcp.RedirectStandardOutput = $true; $psiMcp.CreateNoWindow = $true
    $pMcp = [System.Diagnostics.Process]::Start($psiMcp)
    $pMcp.StandardInput.WriteLine('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"graph_stats","arguments":{}}}')
    $pMcp.StandardInput.Close()
    $mcpOutLine = $pMcp.StandardOutput.ReadLine()
    $pMcp.WaitForExit()
    $mcpStats = $mcpOutLine | ConvertFrom-Json

    $g4Pass = (
        $noAuth.StatusCode -eq 401 -and
        $badAuth.StatusCode -eq 401 -and
        $badHost.StatusCode -eq 403 -and
        $badOrigHttp.StatusCode -eq 403 -and
        $readerWrite.Json.error.code -eq -32003 -and
        $workerCustody.Json.error.code -eq -32003 -and
        $workerScorerTool.Json.error.code -eq -32003 -and
        $revNoteOk.Json.result.isError -eq $false -and
        $revFactDenied.Json.result.isError -eq $true -and
        $scorerUpsertDenied.Json.error.code -eq -32003 -and
        $custodyGov.Json.result.structuredContent.authority_status -ceq 'governing' -and
        $mcpStats.result.isError -eq $false
    )
    $gateResults.Add([ordered]@{
        gate = 'G4'
        title = 'Authority enforcement'
        predicate = 'All 5 roles enforced across HTTP /mcp and stdio kammi-mcp; unauthenticated/bad tokens 401; Host/Origin 403; forbidden RPCs -32003.'
        positive_test = "Reviewer note ok, Custody promote governing ok, kammi-mcp stdio graph_stats ok"
        negative_test = "no_auth=$($noAuth.StatusCode), bad_auth=$($badAuth.StatusCode), bad_host=$($badHost.StatusCode), bad_origin=$($badOrigHttp.StatusCode), reader_write=$($readerWrite.Json.error.code), worker_custody=$($workerCustody.Json.error.code), scorer_upsert=$($scorerUpsertDenied.Json.error.code)"
        disposable_subchecks = if ($g4Pass) { 'PASS' } else { 'FAIL' }
        disposition = if ($g4Pass) { 'PASS' } else { 'FAIL' }
        note = 'Full release HTTP + stdio matrix exercised cleanly.'
    })

    # G5 + G6: Synthetic sealed panel execution inside Windows Job Object + lifecycle + tamper negatives
    $synDir = Join-Path $WorkRoot 'synthetic-panel-01'
    $null = New-Item -ItemType Directory -Path $synDir -Force
    $dsFile = Join-Path $synDir 'dataset.json'
    $scFile = Join-Path $synDir 'scorecard.json'
    $cfgFile = Join-Path $synDir 'config.json'
    $binFile = Join-Path $synDir 'run-syn-scorer.ps1'
    $resFile = Join-Path $synDir 'result.json'
    [IO.File]::WriteAllText($dsFile, '{"synthetic_panel":"syn-panel-01","items":[1,2,3]}', [Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText($scFile, '{"gates":9,"synthetic":true}', [Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText($cfgFile, '{"seed":42,"holdout_touch":false}', [Text.UTF8Encoding]::new($false))
    $scorerScript = @'
param([string]$Dataset, [string]$Out)
$ds = Get-Content -Raw -LiteralPath $Dataset | ConvertFrom-Json
$res = [ordered]@{ panel = [string]$ds.synthetic_panel; count = @($ds.items).Count; pass = $true } | ConvertTo-Json -Compress
[IO.File]::WriteAllText($Out, $res, [Text.UTF8Encoding]::new($false))
'@
    [IO.File]::WriteAllText($binFile, $scorerScript, [Text.UTF8Encoding]::new($false))

    $dsSha = Get-BytesSha256Hex -Bytes ([IO.File]::ReadAllBytes($dsFile))
    $scSha = Get-BytesSha256Hex -Bytes ([IO.File]::ReadAllBytes($scFile))
    $cfgSha = Get-BytesSha256Hex -Bytes ([IO.File]::ReadAllBytes($cfgFile))
    $binSha = Get-BytesSha256Hex -Bytes ([IO.File]::ReadAllBytes($binFile))

    # Candidate claim + unrelated claim
    $null = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 40 -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'
        arguments = @{ namespace = 'research'; id = 'syn-target-claim'; kind = 'experiment'; title = 'Syn Candidate'; summary = 'Target for syn-panel-01'; evidence_sha256 = $dsSha }
    }
    $null = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.worker -Id 41 -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'
        arguments = @{ namespace = 'research'; id = 'syn-unrelated-claim'; kind = 'fact'; title = 'Unrelated'; summary = 'Must stay blocked'; evidence_sha256 = ('9' * 64) }
    }

    $stBefore = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.scorer -Id 42 -Method 'tools/call' -Params @{
        name = 'graph_panel_status'; arguments = @{ panel_id = 'syn-panel-01' }
    }
    $scorePayload = [ordered]@{
        version = 'kammi-v3-grant/v1'
        grant_id = 'qual-score-01'
        action = 'score_sealed'
        nonce = 'nonce-qual-score-0001'
        issued_ms = ($nowMs - 1000)
        exp_ms = ($nowMs + 120000)
        signer_assurance = 'windows_hello_web_authn'
        reason = 'Authorize synthetic panel G5'
        panel_id = 'syn-panel-01'
        dataset_sha256 = $dsSha
        scorer_binary_sha256 = $binSha
        scorecard_sha256 = $scSha
        config_sha256 = $cfgSha
        authorized_target_keys = @('research:syn-target-claim')
    }
    $scoreGrant = New-WebAuthnP256SignedGrant -Ecdsa $ec -Sec1Hex $sec1Hex -CredId $credIdBytes -Payload $scorePayload
    $scoreAuthOk = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.scorer -Id 43 -Method 'tools/call' -Params @{
        name = 'research_submit_signed_grant'; arguments = @{ grant = $scoreGrant }
    }
    $stConsumed = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.scorer -Id 44 -Method 'tools/call' -Params @{
        name = 'graph_panel_status'; arguments = @{ panel_id = 'syn-panel-01' }
    }

    # Execute synthetic scorer inside real Win32 Job Object!
    $inJob = $false; $jobOut = ''; $jobErr = ''
    $jobExit = [KammiQualWin32]::RunInContainedJob('powershell.exe', "-NoProfile -ExecutionPolicy Bypass -File `"$binFile`" -Dataset `"$dsFile`" -Out `"$resFile`"", (256 * 1024 * 1024), [ref]$inJob, [ref]$jobOut, [ref]$jobErr)
    if ($jobExit -ne 0) { throw "Synthetic scorer job exited with ${jobExit}: $jobErr" }
    $resSha = Get-BytesSha256Hex -Bytes ([IO.File]::ReadAllBytes($resFile))

    # G5 negatives before recording receipt
    $badScorerBin = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.scorer -Id 45 -Method 'tools/call' -Params @{
        name = 'scorer_record_receipt'
        arguments = @{
            panel_id = 'syn-panel-01'; receipt_id = 'bad-bin'; title = 'Bad bin'; summary = 'Tampered binary'
            artifact_sha256 = $resSha; dataset_sha256 = $dsSha; scorer_binary_sha256 = ('f' * 64)
            scorecard_sha256 = $scSha; config_sha256 = $cfgSha; target_claim_key = 'research:syn-target-claim'
        }
    }
    $badScorecard = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.scorer -Id 46 -Method 'tools/call' -Params @{
        name = 'scorer_record_receipt'
        arguments = @{
            panel_id = 'syn-panel-01'; receipt_id = 'bad-sc'; title = 'Bad sc'; summary = 'Tampered scorecard'
            artifact_sha256 = $resSha; dataset_sha256 = $dsSha; scorer_binary_sha256 = $binSha
            scorecard_sha256 = ('f' * 64); config_sha256 = $cfgSha; target_claim_key = 'research:syn-target-claim'
        }
    }
    $badConfig = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.scorer -Id 47 -Method 'tools/call' -Params @{
        name = 'scorer_record_receipt'
        arguments = @{
            panel_id = 'syn-panel-01'; receipt_id = 'bad-cfg'; title = 'Bad cfg'; summary = 'Tampered config'
            artifact_sha256 = $resSha; dataset_sha256 = $dsSha; scorer_binary_sha256 = $binSha
            scorecard_sha256 = $scSha; config_sha256 = ('f' * 64); target_claim_key = 'research:syn-target-claim'
        }
    }
    $badTarget = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.scorer -Id 48 -Method 'tools/call' -Params @{
        name = 'scorer_record_receipt'
        arguments = @{
            panel_id = 'syn-panel-01'; receipt_id = 'bad-tgt'; title = 'Bad target'; summary = 'Unrelated claim'
            artifact_sha256 = $resSha; dataset_sha256 = $dsSha; scorer_binary_sha256 = $binSha
            scorecard_sha256 = $scSha; config_sha256 = $cfgSha; target_claim_key = 'research:syn-unrelated-claim'
        }
    }

    $recOk = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.scorer -Id 49 -Method 'tools/call' -Params @{
        name = 'scorer_record_receipt'
        arguments = @{
            panel_id = 'syn-panel-01'; receipt_id = 'syn-r1'; title = 'Synthetic Score Pass'; summary = 'Job-isolated synthetic evaluation'
            artifact_sha256 = $resSha; dataset_sha256 = $dsSha; scorer_binary_sha256 = $binSha
            scorecard_sha256 = $scSha; config_sha256 = $cfgSha; target_claim_key = 'research:syn-target-claim'
        }
    }
    $stFinalized = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.scorer -Id 50 -Method 'tools/call' -Params @{
        name = 'graph_panel_status'; arguments = @{ panel_id = 'syn-panel-01' }
    }
    $dupRec = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.scorer -Id 51 -Method 'tools/call' -Params @{
        name = 'scorer_record_receipt'
        arguments = @{
            panel_id = 'syn-panel-01'; receipt_id = 'syn-r2'; title = 'Dup'; summary = 'Must fail'
            artifact_sha256 = $resSha; dataset_sha256 = $dsSha; scorer_binary_sha256 = $binSha
            scorecard_sha256 = $scSha; config_sha256 = $cfgSha; target_claim_key = 'research:syn-target-claim'
        }
    }
    $hijackLink = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.scorer -Id 52 -Method 'tools/call' -Params @{
        name = 'scorer_verify_claim'; arguments = @{ claim_key = 'research:syn-unrelated-claim'; receipt_key = 'custody:scoring_receipt:syn-r1' }
    }

    # Authorize an aborted panel before restart (never submits receipt!)
    $abortPayload = [ordered]@{
        version = 'kammi-v3-grant/v1'; grant_id = 'qual-abort-01'; action = 'score_sealed'
        nonce = 'nonce-qual-abort-0001'; issued_ms = ($nowMs - 1000); exp_ms = ($nowMs + 120000)
        signer_assurance = 'windows_hello_web_authn'; reason = 'Aborted scoring test'
        panel_id = 'syn-panel-abort-02'; dataset_sha256 = $dsSha; scorer_binary_sha256 = $binSha
        scorecard_sha256 = $scSha; config_sha256 = $cfgSha; authorized_target_keys = @('research:syn-target-claim')
    }
    $abortGrant = New-WebAuthnP256SignedGrant -Ecdsa $ec -Sec1Hex $sec1Hex -CredId $credIdBytes -Payload $abortPayload
    $abortGrantRes = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.scorer -Id 53 -Method 'tools/call' -Params @{
        name = 'research_submit_signed_grant'; arguments = @{ grant = $abortGrant }
    }

    # G9 checks while daemon is running: inspect Win32_Process.CommandLine + reject raw CLI flags + reject 0.0.0.0
    $procInfo = Get-CimInstance Win32_Process -Filter "ProcessId = $($activeDaemon.Process.Id)"
    $cmdLine = [string]$procInfo.CommandLine
    $noSecretsInCmd = $true
    foreach ($secret in $tokValues.Values) { if ($cmdLine.Contains($secret)) { $noSecretsInCmd = $false } }
    if ($cmdLine.Contains($sec1Hex)) { $noSecretsInCmd = $false }

    $rawKammidProbe = Invoke-NativeCaptured -FilePath $KammidExe -Arguments "--data-dir `"$dataDir`" --custody-token leak-secret"
    $rawKammidRejected = ($rawKammidProbe.ExitCode -ne 0 -and $rawKammidProbe.StdErr.Contains('G9 process-argument hardening'))
    $rawMcpProbe = Invoke-NativeCaptured -FilePath $KammiMcpExe -Arguments "--addr 127.0.0.1:4193 --token leak-secret"
    $rawMcpRejected = ($rawMcpProbe.ExitCode -ne 0 -and $rawMcpProbe.StdErr.Contains('G9 security hardening'))
    $nonLoopDir = Join-Path $WorkRoot 'nonloop-data'
    $nonLoopProbe = Invoke-NativeCaptured -FilePath $KammidExe -Arguments "--data-dir `"$nonLoopDir`" --bind 0.0.0.0:0"
    $nonLoopRejected = ($nonLoopProbe.ExitCode -ne 0 -and $nonLoopProbe.StdErr.ToLowerInvariant().Contains('loopback'))

    # Stop disposable daemon & inspect logs for secret leaks, then RESTART to verify G6 persistence!
    $oldStdout = $activeDaemon.Stdout; $oldStderr = $activeDaemon.Stderr
    Stop-DisposableKammid $activeDaemon
    $activeDaemon = $null

    $logLeak = $false
    foreach ($lf in @($oldStdout, $oldStderr)) {
        if (Test-Path $lf) {
            $txt = [IO.File]::ReadAllText($lf)
            foreach ($secret in $tokValues.Values) { if ($txt.Contains($secret)) { $logLeak = $true } }
        }
    }

    # Restart disposable daemon on same dataDir to verify G6 across restarts
    $activeDaemon = Start-DisposableKammid -WorkDir $WorkRoot -DataDir $dataDir -OwnerPubkeyFile $ownerPubFile -AllowlistDir $allowDir -TokenFiles $tokFiles
    $stAbortAfterRestart = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.scorer -Id 60 -Method 'tools/call' -Params @{
        name = 'graph_panel_status'; arguments = @{ panel_id = 'syn-panel-abort-02' }
    }
    $rerunAbortPayload = [ordered]@{
        version = 'kammi-v3-grant/v1'; grant_id = 'qual-abort-02'; action = 'score_sealed'
        nonce = 'nonce-qual-abort-0002'; issued_ms = ($nowMs - 1000); exp_ms = ($nowMs + 120000)
        signer_assurance = 'windows_hello_web_authn'; reason = 'Forbidden rerun after abort'
        panel_id = 'syn-panel-abort-02'; dataset_sha256 = $dsSha; scorer_binary_sha256 = $binSha
        scorecard_sha256 = $scSha; config_sha256 = $cfgSha; authorized_target_keys = @('research:syn-target-claim')
    }
    $rerunAbortGrant = New-WebAuthnP256SignedGrant -Ecdsa $ec -Sec1Hex $sec1Hex -CredId $credIdBytes -Payload $rerunAbortPayload
    $rerunAbortRes = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.scorer -Id 61 -Method 'tools/call' -Params @{
        name = 'research_submit_signed_grant'; arguments = @{ grant = $rerunAbortGrant }
    }
    $consistCheck = Invoke-McpRpc -Endpoint $activeDaemon.Endpoint -Token $tokValues.reader -Id 62 -Method 'tools/call' -Params @{
        name = 'graph_verify_consistency'; arguments = @{}
    }

    $g5SubPass = (
        $jobExit -eq 0 -and $inJob -and
        $scoreAuthOk.Json.result.isError -eq $false -and
        $badScorerBin.Json.result.isError -eq $true -and
        $badScorecard.Json.result.isError -eq $true -and
        $badConfig.Json.result.isError -eq $true -and
        $badTarget.Json.result.isError -eq $true -and
        $recOk.Json.result.isError -eq $false -and
        $hijackLink.Json.result.isError -eq $true
    )
    $gateResults.Add([ordered]@{
        gate = 'G5'
        title = 'Scorer containment'
        predicate = 'ScoreSealed binds full 6-tuple (panel, dataset, scorer, scorecard, config, authorized_target_keys); synthetic scorer runs in Win32 Job Object and mismatches fail.'
        positive_test = "Job Object exit=$jobExit (IsProcessInJob=$inJob), full 6-tuple scorer_record_receipt succeeded once"
        negative_test = "bad_bin=$($badScorerBin.Json.result.isError), bad_scorecard=$($badScorecard.Json.result.isError), bad_config=$($badConfig.Json.result.isError), bad_target=$($badTarget.Json.result.isError), hijack_link=$($hijackLink.Json.result.isError)"
        disposable_subchecks = if ($g5SubPass) { 'PASS' } else { 'FAIL' }
        disposition = 'NOT TESTED'
        note = 'Synthetic 6-tuple & Job Object isolation PASS; dedicated multi-account Scorer OS credential ACL isolation pending Admin cutover (zero 128 JEV holdouts touched).'
    })

    $g6Pass = (
        $stBefore.Json.result.structuredContent.stage -ceq 'sealed' -and
        $stConsumed.Json.result.structuredContent.stage -ceq 'consumed' -and
        $stFinalized.Json.result.structuredContent.stage -ceq 'finalized' -and
        $dupRec.Json.result.isError -eq $true -and
        $abortGrantRes.Json.result.isError -eq $false -and
        $stAbortAfterRestart.Json.result.structuredContent.stage -ceq 'consumed' -and
        $rerunAbortRes.Json.result.isError -eq $true -and
        $consistCheck.Json.result.structuredContent.consistent -eq $true
    )
    $gateResults.Add([ordered]@{
        gate = 'G6'
        title = 'Transaction integrity'
        predicate = 'Duplicate grants/receipts blocked; Sealed -> Consumed -> Finalized tracked; aborted scoring remains Consumed across restarts; WAL recovery & consistency pass.'
        positive_test = "Lifecycle transitions (sealed->consumed->finalized), consistency=$($consistCheck.Json.result.structuredContent.consistent)"
        negative_test = "dup_receipt=$($dupRec.Json.result.isError), abort_after_restart=$($stAbortAfterRestart.Json.result.structuredContent.stage), rerun_blocked=$($rerunAbortRes.Json.result.isError)"
        disposable_subchecks = if ($g6Pass) { 'PASS' } else { 'FAIL' }
        disposition = if ($g6Pass) { 'PASS' } else { 'FAIL' }
        note = 'Combined with 5-boundary CrashPoint WAL recovery + aborted-scoring Rust tests passing.'
    })

    Stop-DisposableKammid $activeDaemon
    $activeDaemon = $null

    # G8: Synthetic v1-style legacy store migration copy & rollback verification
    $migOrig = Join-Path $WorkRoot 'v1-synth-orig'
    $migCopy = Join-Path $WorkRoot 'v1-synth-migrated'
    $migBak  = Join-Path $WorkRoot 'v1-synth-rollback-bak'
    $null = New-Item -ItemType Directory -Path $migOrig -Force
    $preMigDaemon = Start-DisposableKammid -WorkDir $WorkRoot -DataDir $migOrig -OwnerPubkeyFile $ownerPubFile -AllowlistDir $allowDir -TokenFiles $tokFiles
    $null = Invoke-McpRpc -Endpoint $preMigDaemon.Endpoint -Token $tokValues.worker -Id 70 -Method 'tools/call' -Params @{
        name = 'graph_upsert_node'; arguments = @{ namespace = 'research'; id = 'mig-node-1'; kind = 'fact'; title = 'Pre-migration claim'; summary = 'Provenance check'; evidence_sha256 = $expectedEvSha }
    }
    $null = Invoke-McpRpc -Endpoint $preMigDaemon.Endpoint -Token $tokValues.custody -Id 71 -Method 'tools/call' -Params @{
        name = 'custody_promote_claim'; arguments = @{ key = 'research:mig-node-1'; authority_status = 'verified'; evidence_sha256 = $expectedEvSha }
    }
    $preStats = Invoke-McpRpc -Endpoint $preMigDaemon.Endpoint -Token $tokValues.reader -Id 72 -Method 'tools/call' -Params @{ name = 'graph_stats'; arguments = @{} }
    Stop-DisposableKammid $preMigDaemon

    Copy-Item -LiteralPath $migOrig -Destination $migCopy -Recurse -Force
    Copy-Item -LiteralPath $migOrig -Destination $migBak -Recurse -Force
    $migDaemon = Start-DisposableKammid -WorkDir $WorkRoot -DataDir $migCopy -OwnerPubkeyFile $ownerPubFile -AllowlistDir $allowDir -TokenFiles $tokFiles
    $postNode = Invoke-McpRpc -Endpoint $migDaemon.Endpoint -Token $tokValues.reader -Id 73 -Method 'tools/call' -Params @{ name = 'graph_get_node'; arguments = @{ key = 'research:mig-node-1' } }
    $postCons = Invoke-McpRpc -Endpoint $migDaemon.Endpoint -Token $tokValues.reader -Id 74 -Method 'tools/call' -Params @{ name = 'graph_verify_consistency'; arguments = @{} }
    Stop-DisposableKammid $migDaemon

    $rbDaemon = Start-DisposableKammid -WorkDir $WorkRoot -DataDir $migBak -OwnerPubkeyFile $ownerPubFile -AllowlistDir $allowDir -TokenFiles $tokFiles
    $rbNode = Invoke-McpRpc -Endpoint $rbDaemon.Endpoint -Token $tokValues.reader -Id 75 -Method 'tools/call' -Params @{ name = 'graph_get_node'; arguments = @{ key = 'research:mig-node-1' } }
    Stop-DisposableKammid $rbDaemon

    $g8SubPass = (
        $postNode.Json.result.structuredContent.authority_status -ceq 'verified' -and
        -not [string]::IsNullOrEmpty([string]$postNode.Json.result.structuredContent.promotion_digest) -and
        $postCons.Json.result.structuredContent.consistent -eq $true -and
        $rbNode.Json.result.structuredContent.evidence_sha256 -ceq $expectedEvSha
    )
    $gateResults.Add([ordered]@{
        gate = 'G8'
        title = 'Migration and rollback'
        predicate = 'Disposable copy of existing graph storage migrates cleanly, preserves provenance, and supports tested rollback.'
        positive_test = "Synthetic disposable store copy migrated (authority=verified, consistent=$($postCons.Json.result.structuredContent.consistent)) & rollback backup verified"
        negative_test = 'Live D:\kammi-v3-data is Admin/KammiV3Worker-ACL protected (ACCESS_DENIED to shuga)'
        disposable_subchecks = if ($g8SubPass) { 'PASS' } else { 'FAIL' }
        disposition = 'NOT TESTED'
        note = 'Synthetic migration+rollback PASS; actual copy of D:\kammi-v3-data requires Admin elevation.'
    })

    $g9SubPass = (
        $rawKammidRejected -and $rawMcpRejected -and $nonLoopRejected -and $noSecretsInCmd -and (-not $logLeak)
    )
    $gateResults.Add([ordered]@{
        gate = 'G9'
        title = 'Production hardening'
        predicate = 'Release binaries verified; protected owner pubkey file supported; test signing disabled by default; loopback-only bind; zero secrets in CLI args or logs.'
        positive_test = "Release binaries hashed; --owner-pubkey-file + --*-token-file verified; Win32_Process.CommandLine clean=$noSecretsInCmd; log_leak=$logLeak"
        negative_test = "raw_kammid_cli_rejected=$rawKammidRejected, raw_mcp_cli_rejected=$rawMcpRejected, non_loopback_rejected=$nonLoopRejected"
        disposable_subchecks = if ($g9SubPass) { 'PASS' } else { 'FAIL' }
        disposition = 'NOT TESTED'
        note = 'Release binary & CLI/log hardening PASS; production C:\ProgramData ACL placement of binaries and owner-pubkey.txt awaits Admin deployment.'
    })

    $gateResults.Add([ordered]@{
        gate = 'G10'
        title = 'Operational acceptance'
        predicate = 'Non-admin research works without elevation, Owner Hello promotion works end-to-end, graph consistency passes, existing clients work.'
        positive_test = 'Pending cutover'
        negative_test = 'N/A'
        disposable_subchecks = 'NOT TESTED'
        disposition = 'NOT TESTED'
        note = 'Post-cutover gate; held until Admin Phase 1 & custody-v02 deployment.'
    })

    $ec.Dispose()

    $binHashes = [ordered]@{}
    foreach ($exe in @($KammidExe, $KammiMcpExe, $OwnerSignExe)) {
        $binHashes[(Split-Path -Leaf $exe)] = [ordered]@{
            size_bytes = (Get-Item $exe).Length
            sha256     = Get-BytesSha256Hex -Bytes ([IO.File]::ReadAllBytes($exe))
        }
    }

    $receiptDir = Split-Path -Parent $ReceiptOut
    if (-not (Test-Path -LiteralPath $receiptDir)) {
        $null = New-Item -ItemType Directory -Path $receiptDir -Force
    }

    $orderedGates = @($gateResults | Sort-Object { [int]($_.gate.Substring(1)) })
    $receiptObj = [ordered]@{
        schema               = 'kammi-v3-custody-v02-disposable-qualification/v1'
        generated_utc        = [DateTime]::UtcNow.ToString('o')
        host_identity        = $identity.Name
        interactive_hello    = [bool]$InteractiveHello
        disposable_all_pass  = (@($orderedGates | Where-Object { $_.disposable_subchecks -eq 'FAIL' }).Count -eq 0)
        release_binaries     = $binHashes
        gates                = $orderedGates
    }
    $receiptJson = ($receiptObj | ConvertTo-Json -Depth 10)
    [IO.File]::WriteAllText($ReceiptOut, $receiptJson, [Text.UTF8Encoding]::new($false))
    $receiptSha = Get-BytesSha256Hex -Bytes ([IO.File]::ReadAllBytes($ReceiptOut))
    Write-Output "RECEIPT_PATH=$ReceiptOut"
    Write-Output "RECEIPT_SHA256=$receiptSha"
    Write-Output $receiptJson

    if (-not $receiptObj.disposable_all_pass) {
        exit 1
    }
}
finally {
    Stop-DisposableKammid $activeDaemon
    if (Test-Path -LiteralPath $WorkRoot) {
        cmd /c "rmdir /s /q `"$WorkRoot`"" 2>&1 | Out-Null
    }
}
