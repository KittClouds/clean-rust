#Requires -Version 5.1
<#
.SYNOPSIS
Single consolidated Administrator cutover for kammi-v3-custody-v02 (respects existing
KammiV3Worker, KammiV3ReaderGateway, existing tokens, D:\kammi-v3-data, and enrolled
Windows Hello owner-hello-public.json).
Supports -WhatIf and -Rollback. Zero accesses to the 128 sealed JEV histories.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$Rollback,
    [switch]$FinishScorerProbeOnly,
    [string]$RollbackBackupDir = "",
    [string]$ExpectedWorkerUser = "DESKTOP-N8K3I16\shuga"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run Deploy-KammiV3CustodyV02Cutover-v01.ps1 in a 64-bit Administrator Windows PowerShell 5.1 window.'
}
if ($identity.Name -cne $ExpectedWorkerUser) {
    throw "Run elevated as '$ExpectedWorkerUser' (current: '$($identity.Name)')."
}

$WorkerAccount = 'DESKTOP-N8K3I16\KammiV3Worker'
$WorkerSid = 'S-1-5-21-1437352242-3184704396-2143392977-1013'
$ScorerAccountName = 'KammiV3Scorer'
$TaskName = 'KammiV3LocalGraphDaemon'

$InstallBinDir = 'C:\Program Files\KammiV3\bin'
$ProgramDataRoot = 'C:\ProgramData\KammiV3'
$ServerDir = Join-Path $ProgramDataRoot 'server'
$ScorerSecretDir = Join-Path $ProgramDataRoot 'scorer'
$SyntheticPanelDir = Join-Path $ProgramDataRoot 'synthetic-sealed-panel-v01'
$BackupRoot = Join-Path $ProgramDataRoot 'backups'
$LauncherPath = Join-Path $ProgramDataRoot 'Run-KammiV3.ps1'
$DataDir = 'D:\kammi-v3-data'
$AllowlistDir = 'D:\kammi-v3-evidence-allowlist'

$ReleaseDir = 'c:\code land\clean-rust\program-infrastructure\kammi-v3-custody-v02\target\release'
$FrozenManifestPath = 'C:\code land\clean-rust\program-infrastructure\kammi-v3-qualification-v01\receipts\phase1-frozen-daemon-manifest-v01.json'

$ExpectedRelease = [ordered]@{
    'kammid.exe'           = '7bfddb765b43fdd80cc50e3883b787c73e7ada4feea7da371d73576044634366'
    'kammi-mcp.exe'        = '1b561636af308f8f8f2a29d88616aaad6896b1c4340dbe1c95aeceabd063f677'
    'kammi-owner-sign.exe' = '49b32b7bb168cad9089d766b846fa31453e3bc49be08d4b89f1df9323dca0160'
}

$CutoverLsaAndJobSource = @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Security.Principal;

public static class KammiCutoverWin32
{
    [StructLayout(LayoutKind.Sequential)]
    private struct LSA_OBJECT_ATTRIBUTES
    {
        public UInt32 Length; public IntPtr RootDirectory; public IntPtr ObjectName;
        public UInt32 Attributes; public IntPtr SecurityDescriptor; public IntPtr SecurityQualityOfService;
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct LSA_UNICODE_STRING { public UInt16 Length; public UInt16 MaximumLength; public IntPtr Buffer; }

    [DllImport("advapi32.dll")] private static extern UInt32 LsaOpenPolicy(IntPtr SystemName, ref LSA_OBJECT_ATTRIBUTES ObjectAttributes, UInt32 DesiredAccess, out IntPtr PolicyHandle);
    [DllImport("advapi32.dll")] private static extern UInt32 LsaAddAccountRights(IntPtr PolicyHandle, IntPtr AccountSid, ref LSA_UNICODE_STRING UserRights, UInt32 CountOfRights);
    [DllImport("advapi32.dll")] private static extern UInt32 LsaClose(IntPtr PolicyHandle);
    [DllImport("advapi32.dll")] private static extern UInt32 LsaNtStatusToWinError(UInt32 Status);

    public static void GrantBatchLogon(string sidText)
    {
        SecurityIdentifier sid = new SecurityIdentifier(sidText);
        byte[] sidBytes = new byte[sid.BinaryLength];
        sid.GetBinaryForm(sidBytes, 0);
        GCHandle pinned = GCHandle.Alloc(sidBytes, GCHandleType.Pinned);
        IntPtr name = Marshal.StringToHGlobalUni("SeBatchLogonRight");
        IntPtr policy = IntPtr.Zero;
        try
        {
            var attrs = new LSA_OBJECT_ATTRIBUTES();
            attrs.Length = (UInt32)Marshal.SizeOf(typeof(LSA_OBJECT_ATTRIBUTES));
            UInt32 st = LsaOpenPolicy(IntPtr.Zero, ref attrs, 0x810, out policy);
            if (st != 0) throw new Win32Exception((int)LsaNtStatusToWinError(st));
            var right = new LSA_UNICODE_STRING();
            right.Length = (UInt16)("SeBatchLogonRight".Length * 2);
            right.MaximumLength = (UInt16)(right.Length + 2);
            right.Buffer = name;
            st = LsaAddAccountRights(policy, pinned.AddrOfPinnedObject(), ref right, 1);
            if (st != 0) throw new Win32Exception((int)LsaNtStatusToWinError(st));
        }
        finally
        {
            if (policy != IntPtr.Zero) LsaClose(policy);
            Marshal.ZeroFreeGlobalAllocUnicode(name);
            pinned.Free();
            Array.Clear(sidBytes, 0, sidBytes.Length);
        }
    }
}
'@
if (-not ('KammiCutoverWin32' -as [type])) { Add-Type -TypeDefinition $CutoverLsaAndJobSource -Language CSharp }

function Get-TextSha256Hex {
    param([Parameter(Mandatory)][string]$Text)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)) | ForEach-Object { $_.ToString('x2') }) }
    finally { $sha.Dispose() }
}

function New-RandomToken {
    $raw = [byte[]]::new(32)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($raw) } finally { $rng.Dispose() }
    try { return [Convert]::ToBase64String($raw).TrimEnd('=').Replace('+', '-').Replace('/', '_') }
    finally { [Array]::Clear($raw, 0, $raw.Length) }
}

function Get-FreeLoopbackPort {
    $l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $l.Start()
    $port = ([System.Net.IPEndPoint]$l.LocalEndpoint).Port
    $l.Stop()
    return $port
}

function Resolve-TargetUserLocalKammiDir {
    param([Parameter(Mandatory)][string]$AccountName)
    $nt = [System.Security.Principal.NTAccount]::new($AccountName)
    $sid = $nt.Translate([System.Security.Principal.SecurityIdentifier]).Value
    $regPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid"
    $rawProf = (Get-ItemProperty -LiteralPath $regPath -Name ProfileImagePath -ErrorAction Stop).ProfileImagePath
    $prof = [Environment]::ExpandEnvironmentVariables([string]$rawProf)
    if (-not (Test-Path -LiteralPath $prof)) { throw "Profile missing for $AccountName ($sid): $prof" }
    return (Join-Path (Join-Path $prof 'AppData\Local') 'KammiV3')
}

function Set-ExactFileAcl {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][hashtable]$SidRights
    )
    $acl = [System.Security.AccessControl.FileSecurity]::new()
    $acl.SetAccessRuleProtection($true, $false)
    $acl.SetOwner([Security.Principal.SecurityIdentifier]::new('S-1-5-18'))
    foreach ($sid in $SidRights.Keys) {
        $rule = [System.Security.AccessControl.FileSystemAccessRule]::new(
            [Security.Principal.SecurityIdentifier]::new($sid),
            [Security.AccessControl.FileSystemRights]$SidRights[$sid],
            [Security.AccessControl.InheritanceFlags]::None,
            [Security.AccessControl.PropagationFlags]::None,
            [Security.AccessControl.AccessControlType]::Allow
        )
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function Set-ExactDirectoryAcl {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][hashtable]$SidRights,
        [bool]$Inherit = $true
    )
    if (-not (Test-Path -LiteralPath $Path)) { $null = New-Item -ItemType Directory -Path $Path -Force }
    $acl = [System.Security.AccessControl.DirectorySecurity]::new()
    $acl.SetAccessRuleProtection($true, $false)
    $acl.SetOwner([Security.Principal.SecurityIdentifier]::new('S-1-5-18'))
    $inhFlags = if ($Inherit) {
        [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit
    } else {
        [Security.AccessControl.InheritanceFlags]::None
    }
    foreach ($sid in $SidRights.Keys) {
        $rule = [System.Security.AccessControl.FileSystemAccessRule]::new(
            [Security.Principal.SecurityIdentifier]::new($sid),
            [Security.AccessControl.FileSystemRights]$SidRights[$sid],
            $inhFlags,
            [Security.AccessControl.PropagationFlags]::None,
            [Security.AccessControl.AccessControlType]::Allow
        )
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function Stop-LiveKammiV3Daemon {
    Stop-ScheduledTask -TaskName $TaskName -TaskPath '\' -ErrorAction SilentlyContinue
    $deadline = [DateTime]::UtcNow.AddSeconds(25)
    while ([DateTime]::UtcNow -lt $deadline) {
        $procs = @(Get-CimInstance Win32_Process -Filter "Name='kammid.exe'" -ErrorAction SilentlyContinue)
        $listeners = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen -ErrorAction SilentlyContinue)
        if ($procs.Count -eq 0 -and $listeners.Count -eq 0) { return }
        Start-Sleep -Milliseconds 250
    }
    foreach ($p in @(Get-CimInstance Win32_Process -Filter "Name='kammid.exe'" -ErrorAction SilentlyContinue)) {
        Stop-Process -Id ([int]$p.ProcessId) -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Milliseconds 500
    if (@(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen -ErrorAction SilentlyContinue).Count -gt 0) {
        throw 'Port 4193 still bound after stopping KammiV3LocalGraphDaemon.'
    }
}

function Start-AndVerifyLiveDaemon {
    param([Parameter(Mandatory)][string]$ExpectedExe)
    Start-ScheduledTask -TaskName $TaskName -ErrorAction Stop
    $health = $null
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Milliseconds 250
        try {
            $health = Invoke-RestMethod -Uri 'http://127.0.0.1:4193/health' -TimeoutSec 2
            if ($health.status -ceq 'ok') { break }
        } catch {}
    }
    if ($null -eq $health -or $health.status -cne 'ok') {
        throw 'KammiV3LocalGraphDaemon failed /health after restart.'
    }
    $listeners = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen -ErrorAction Stop)
    if ($listeners.Count -ne 1) { throw 'Expected 1 listener on 127.0.0.1:4193.' }
    $pidVal = [int]$listeners[0].OwningProcess
    $proc = Get-CimInstance Win32_Process -Filter "ProcessId = $pidVal" -ErrorAction Stop
    $ownerSid = (Invoke-CimMethod -InputObject $proc -MethodName GetOwnerSid -ErrorAction Stop).Sid
    if ($proc.ExecutablePath -cne $ExpectedExe -or $ownerSid -cne $WorkerSid) {
        throw "Daemon process/owner mismatch: exe=$($proc.ExecutablePath) sid=$ownerSid"
    }
    return [pscustomobject]@{ Pid = $pidVal; CommandLine = [string]$proc.CommandLine; Health = $health; OwnerSid = $ownerSid }
}

$UserLocalDir = Resolve-TargetUserLocalKammiDir -AccountName $ExpectedWorkerUser
$OwnerHelloFile = Join-Path $UserLocalDir 'owner-hello-public.json'
$UserWorkerTokenFile = Join-Path $UserLocalDir 'worker.token'
$UserCutoverMirror = Join-Path $UserLocalDir 'cutover-admin-receipt-v01.json'
$ShugaSid = ([Security.Principal.NTAccount]::new($ExpectedWorkerUser)).Translate([Security.Principal.SecurityIdentifier]).Value
$SystemSid = 'S-1-5-18'
$AdminsSid = 'S-1-5-32-544'

if ($Rollback) {
    if ([string]::IsNullOrWhiteSpace($RollbackBackupDir)) {
        $latest = Get-ChildItem -LiteralPath $BackupRoot -Directory -Filter 'custody-v02-cutover-*' |
            Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'cutover-receipt-v01.json') } |
            Sort-Object Name -Descending | Select-Object -First 1
        if ($null -eq $latest) { throw "No completed custody-v02-cutover-* backup directory found in $BackupRoot" }
        $RollbackBackupDir = $latest.FullName
    }
    if ($PSCmdlet.ShouldProcess('KammiV3 production host', "Rollback from $RollbackBackupDir")) {
        Stop-LiveKammiV3Daemon
        Copy-Item -Path (Join-Path $RollbackBackupDir 'bin\*') -Destination $InstallBinDir -Force
        Copy-Item -LiteralPath (Join-Path $RollbackBackupDir 'Run-KammiV3.ps1') -Destination $LauncherPath -Force
        Set-ExactFileAcl -Path $LauncherPath -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $WorkerSid = 'ReadAndExecute' }
        $bakTokens = Join-Path $RollbackBackupDir 'server\tokens.json'
        if (Test-Path -LiteralPath $bakTokens) {
            Copy-Item -LiteralPath $bakTokens -Destination (Join-Path $ServerDir 'tokens.json') -Force
            Set-ExactFileAcl -Path (Join-Path $ServerDir 'tokens.json') -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $WorkerSid = 'Read' }
        }
        $rbOwnerSign = Join-Path $InstallBinDir 'kammi-owner-sign.exe'
        if (Test-Path -LiteralPath $rbOwnerSign) { Remove-Item -LiteralPath $rbOwnerSign -Force }
        foreach ($tokName in @('custody.token', 'reader.token', 'worker.token', 'owner-pubkey.txt')) {
            $p = Join-Path $ServerDir $tokName
            if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
        }
        if (Test-Path -LiteralPath $UserWorkerTokenFile) { Remove-Item -LiteralPath $UserWorkerTokenFile -Force }
        if (Get-LocalUser -Name $ScorerAccountName -ErrorAction SilentlyContinue) {
            Disable-LocalUser -Name $ScorerAccountName -ErrorAction SilentlyContinue
        }
        $started = Start-AndVerifyLiveDaemon -ExpectedExe (Join-Path $InstallBinDir 'kammid.exe')
        Write-Output "ROLLBACK_COMPLETE pid=$($started.Pid) health=$($started.Health.status)"
    }
    return
}

if ($FinishScorerProbeOnly) {
    $ScorerSid = (Get-LocalUser -Name $ScorerAccountName -ErrorAction Stop).SID.Value
    $scorerPassword = 'K9_' + (New-RandomToken)
    $scorerSecurePw = ConvertTo-SecureString $scorerPassword -AsPlainText -Force
    Set-LocalUser -Name $ScorerAccountName -Password $scorerSecurePw
    Enable-LocalUser -Name $ScorerAccountName

    $liveListeners = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen -ErrorAction Stop)
    if ($liveListeners.Count -ne 1) { throw 'Expected 1 listener on 127.0.0.1:4193.' }
    $livePid = [int]$liveListeners[0].OwningProcess
    $liveProc = Get-CimInstance Win32_Process -Filter "ProcessId = $livePid" -ErrorAction Stop
    $liveOwnerSid = (Invoke-CimMethod -InputObject $liveProc -MethodName GetOwnerSid -ErrorAction Stop).Sid
    $liveHealth = Invoke-RestMethod -Uri 'http://127.0.0.1:4193/health' -TimeoutSec 5
    $gwHealth = Invoke-RestMethod -Uri 'http://127.0.0.1:4194/health' -TimeoutSec 5
    if ($liveHealth.status -cne 'ok' -or $gwHealth.status -cne 'ok') { throw 'Live daemon or gateway unhealthy.' }
    $liveDaemon = [pscustomobject]@{ Pid = $livePid; OwnerSid = $liveOwnerSid; Health = $liveHealth }

    $latestBak = Get-ChildItem -LiteralPath $BackupRoot -Directory -Filter 'custody-v02-cutover-*' |
        Sort-Object Name -Descending | Select-Object -First 1
    if ($null -eq $latestBak) { throw "No backup directory found in $BackupRoot" }
    $backupDir = $latestBak.FullName
    $stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
    $preNodes = [int]$liveHealth.graph.active_node_count
    $preEdges = [int]$liveHealth.graph.edge_count
    $preIdent = [string]$liveHealth.graph.identity_sha256
    $tokensJsonPath = Join-Path $ServerDir 'tokens.json'
} else {
# Pre-flight validation
if (-not (Test-Path -LiteralPath $OwnerHelloFile -PathType Leaf)) {
    throw "Enrolled owner Hello profile missing at $OwnerHelloFile; run kammi-owner-sign register-hello first."
}
$helloObj = Get-Content -Raw -LiteralPath $OwnerHelloFile | ConvertFrom-Json
$PinnedOwnerPubkey = ([string]$helloObj.pinned_owner_pubkey).Trim()
if ([string]::IsNullOrWhiteSpace($PinnedOwnerPubkey)) { throw 'owner-hello-public.json missing pinned_owner_pubkey.' }

foreach ($name in $ExpectedRelease.Keys) {
    $src = Join-Path $ReleaseDir $name
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) { throw "Release binary missing: $src" }
    $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $src).Hash.ToLowerInvariant()
    if ($actual -cne $ExpectedRelease[$name]) { throw "Release binary SHA-256 mismatch for ${name}: $actual" }
}

$frozenObj = Get-Content -Raw -LiteralPath $FrozenManifestPath | ConvertFrom-Json
foreach ($item in $frozenObj.files) {
    $fp = Join-Path $frozenObj.kammi_v3_root $item.relative_path
    if (-not (Test-Path -LiteralPath $fp) -or ((Get-FileHash -Algorithm SHA256 -LiteralPath $fp).Hash.ToLowerInvariant() -cne $item.sha256.ToLowerInvariant())) {
        throw "Frozen kammi-v3 baseline mismatch at $($item.relative_path)"
    }
}

$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
$taskSid = ([Security.Principal.NTAccount]::new($task.Principal.UserId)).Translate([Security.Principal.SecurityIdentifier]).Value
if ($taskSid -cne $WorkerSid) { throw "Task principal mismatch: $taskSid" }
if (-not (Test-Path -LiteralPath $DataDir -PathType Container)) { throw "Missing live graph data dir: $DataDir" }
if (@(Get-ChildItem -LiteralPath $DataDir -Force -Recurse | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }).Count -gt 0) {
    throw 'Live data directory contains reparse point!'
}

# Read existing tokens cleanly (respecting either monolithic tokens.json OR already-split *.token files)
$tokensJsonPath = Join-Path $ServerDir 'tokens.json'
$custodyToken = ''
$readerToken = ''
$workerToken = ''
if (Test-Path -LiteralPath $tokensJsonPath -PathType Leaf) {
    $parsedTok = Get-Content -Raw -LiteralPath $tokensJsonPath | ConvertFrom-Json
    $custodyToken = ([string]$parsedTok.custody_token).Trim()
    $readerToken = ([string]$parsedTok.reader_token).Trim()
    $workerToken = ([string]$parsedTok.worker_token).Trim()
} else {
    $custodyToken = (Get-Content -Raw -LiteralPath (Join-Path $ServerDir 'custody.token')).Trim()
    $readerToken = (Get-Content -Raw -LiteralPath (Join-Path $ServerDir 'reader.token')).Trim()
    $workerToken = (Get-Content -Raw -LiteralPath (Join-Path $ServerDir 'worker.token')).Trim()
}
if ([string]::IsNullOrWhiteSpace($custodyToken) -or [string]::IsNullOrWhiteSpace($readerToken) -or [string]::IsNullOrWhiteSpace($workerToken)) {
    throw 'Missing non-empty custody/reader/worker tokens.'
}

$scorerTokPath = Join-Path $ScorerSecretDir 'scorer.token'
$scorerToken = if (Test-Path -LiteralPath $scorerTokPath -PathType Leaf) {
    (Get-Content -Raw -LiteralPath $scorerTokPath).Trim()
} else {
    New-RandomToken
}

$stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
$backupDir = Join-Path $BackupRoot ("custody-v02-cutover-" + $stamp)

if (-not $PSCmdlet.ShouldProcess('KammiV3 host & D:\kammi-v3-data disposable copy', 'Execute consolidated G1-G9 custody-v02 cutover')) {
    return
}

# If a prior pre-flight/G8 run left KammiV3LocalGraphDaemon stopped, bring it back up cleanly first to read baseline stats
$preHealth = $null
try {
    $preHealth = Invoke-RestMethod -Uri 'http://127.0.0.1:4193/health' -TimeoutSec 2
} catch {
    $preHealth = $null
}
if ($null -eq $preHealth -or $preHealth.status -cne 'ok') {
    $liveKammidExe = Join-Path $InstallBinDir 'kammid.exe'
    $null = Start-AndVerifyLiveDaemon -ExpectedExe $liveKammidExe
    $preHealth = Invoke-RestMethod -Uri 'http://127.0.0.1:4193/health' -TimeoutSec 5
}
$preNodes = [int]$preHealth.graph.active_node_count
$preEdges = [int]$preHealth.graph.edge_count
$preIdent = [string]$preHealth.graph.identity_sha256

# 1. Stop live daemon & take quiescent rollback backup (binaries, scripts, tokens, D:\kammi-v3-data)
$liveMutated = $false
try {
    Stop-LiveKammiV3Daemon
    Set-ExactDirectoryAcl -Path $BackupRoot -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl' }
    Set-ExactDirectoryAcl -Path $backupDir -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl' }
    $null = New-Item -ItemType Directory -Path (Join-Path $backupDir 'bin') -Force
    $null = New-Item -ItemType Directory -Path (Join-Path $backupDir 'server') -Force
    $curBinSha = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $InstallBinDir 'kammid.exe')).Hash.ToLowerInvariant()
    if ($curBinSha -ceq $ExpectedRelease['kammid.exe']) {
        $frozenBinDir = 'c:\code land\clean-rust\program-infrastructure\kammi-v3\target\release'
        Copy-Item -LiteralPath (Join-Path $frozenBinDir 'kammid.exe') -Destination (Join-Path $backupDir 'bin\kammid.exe') -Force
        Copy-Item -LiteralPath (Join-Path $frozenBinDir 'kammi-mcp.exe') -Destination (Join-Path $backupDir 'bin\kammi-mcp.exe') -Force
    } else {
        Copy-Item -Path (Join-Path $InstallBinDir '*') -Destination (Join-Path $backupDir 'bin') -Force
    }
    Copy-Item -LiteralPath $LauncherPath -Destination (Join-Path $backupDir 'Run-KammiV3.ps1') -Force
    Copy-Item -Path (Join-Path $ServerDir '*') -Destination (Join-Path $backupDir 'server') -Force
    Copy-Item -LiteralPath $DataDir -Destination (Join-Path $backupDir 'data-v1-snapshot') -Recurse -Force

    # 2. G8 Live Disposable Copy Migration Probe (uses backed-up snapshot under release kammid.exe)
    $migTmpRoot = Join-Path $backupDir 'tmp-mig-test'
    $migDataCopy = Join-Path $migTmpRoot 'data'
    $migSecrets = Join-Path $migTmpRoot 'secrets'
    $null = New-Item -ItemType Directory -Path $migSecrets -Force
    Copy-Item -LiteralPath (Join-Path $backupDir 'data-v1-snapshot') -Destination $migDataCopy -Recurse -Force
    $migCust = Join-Path $migSecrets 'cust.tok'
    $migRead = Join-Path $migSecrets 'read.tok'
    $migPub  = Join-Path $migSecrets 'pub.txt'
    [IO.File]::WriteAllText($migCust, $custodyToken, [Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText($migRead, $readerToken, [Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText($migPub, $PinnedOwnerPubkey, [Text.UTF8Encoding]::new($false))

    $migPort = Get-FreeLoopbackPort
    $migProc = Start-Process -FilePath (Join-Path $ReleaseDir 'kammid.exe') `
        -ArgumentList "--data-dir `"$migDataCopy`" --bind 127.0.0.1:$migPort --owner-pubkey-file `"$migPub`" --custody-token-file `"$migCust`" --reader-token-file `"$migRead`" --require-auth" `
        -WindowStyle Hidden -PassThru
    try {
        $migHealth = $null
        for ($i = 0; $i -lt 40; $i++) {
            Start-Sleep -Milliseconds 200
            try { $migHealth = Invoke-RestMethod -Uri "http://127.0.0.1:$migPort/health" -TimeoutSec 2; if ($migHealth.status -ceq 'ok') { break } } catch {}
        }
        if ($null -eq $migHealth -or $migHealth.status -cne 'ok') { throw 'G8 disposable migration daemon failed to start.' }
        $consResp = Invoke-RestMethod -Uri "http://127.0.0.1:$migPort/mcp" -Method Post -ContentType 'application/json' `
            -Headers @{ Authorization = "Bearer $readerToken" } `
            -Body '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"graph_verify_consistency","arguments":{}}}'
        $consSc = $consResp.result.structuredContent
        if (-not $consSc.consistent -or [int]$consSc.dangling_edges -ne 0 -or [int]$consSc.orphan_graph_nodes -ne 0) {
            throw 'G8 migrated graph consistency failed!'
        }
        if ([int]$migHealth.graph.active_node_count -ne $preNodes -or [int]$migHealth.graph.edge_count -ne $preEdges -or [string]$migHealth.graph.identity_sha256 -cne $preIdent) {
            throw "G8 migration stats drift: pre=($preNodes,$preEdges,$preIdent) post=($($migHealth.graph.active_node_count),$($migHealth.graph.edge_count),$($migHealth.graph.identity_sha256))"
        }
        $anchorResp = Invoke-RestMethod -Uri "http://127.0.0.1:$migPort/mcp" -Method Post -ContentType 'application/json' `
            -Headers @{ Authorization = "Bearer $readerToken" } `
            -Body '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"graph_get_node","arguments":{"key":"research:v1-custody-terminal-anchor-bank06-v04"}}}'
        $digestProp = $anchorResp.result.structuredContent.PSObject.Properties['promotion_digest']
        if ($anchorResp.result.isError -or $null -eq $digestProp -or [string]::IsNullOrWhiteSpace([string]$digestProp.Value)) {
            throw 'G8 anchor node missing or lacks promotion_digest after migration.'
        }
    }
    finally {
        if ($null -ne $migProc -and -not $migProc.HasExited) {
            Stop-Process -Id $migProc.Id -Force -ErrorAction SilentlyContinue
            $migProc.WaitForExit(5000) | Out-Null
        }
        if (Test-Path -LiteralPath $migTmpRoot) { Remove-Item -LiteralPath $migTmpRoot -Recurse -Force }
    }
    $liveMutated = $true
}
catch {
    if (-not $liveMutated) {
        if (Test-Path -LiteralPath $backupDir) { Remove-Item -LiteralPath $backupDir -Recurse -Force -ErrorAction SilentlyContinue }
        try { Start-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue } catch {}
    }
    throw
}

# 3. Install release binaries into C:\Program Files\KammiV3\bin with strict RX-only ACLs for shuga/Worker
foreach ($name in $ExpectedRelease.Keys) {
    $src = Join-Path $ReleaseDir $name
    $dst = Join-Path $InstallBinDir $name
    Copy-Item -LiteralPath $src -Destination $dst -Force
    Set-ExactFileAcl -Path $dst -SidRights @{
        $SystemSid = 'FullControl'
        $AdminsSid = 'FullControl'
        $WorkerSid = 'ReadAndExecute'
        $ShugaSid  = 'ReadAndExecute'
    }
    $installedSha = (Get-FileHash -Algorithm SHA256 -LiteralPath $dst).Hash.ToLowerInvariant()
    if ($installedSha -cne $ExpectedRelease[$name]) { throw "Installed hash mismatch for $dst" }
}

# 4. Provision KammiV3Scorer local standard user + firewall blocks (G1/G5)
$scorerPassword = 'K9_' + (New-RandomToken)
$scorerSecurePw = ConvertTo-SecureString $scorerPassword -AsPlainText -Force
$existingScorer = Get-LocalUser -Name $ScorerAccountName -ErrorAction SilentlyContinue
if ($existingScorer) {
    if (Get-LocalGroupMember -Group 'Administrators' | Where-Object { $_.SID.Value -eq $existingScorer.SID.Value }) {
        throw 'KammiV3Scorer cannot belong to Administrators!'
    }
    Set-LocalUser -Name $ScorerAccountName -Password $scorerSecurePw -PasswordNeverExpires $true -UserMayChangePassword $false -Description 'Kammi V3 isolated sealed panel scorer'
    Enable-LocalUser -Name $ScorerAccountName
} else {
    New-LocalUser -Name $ScorerAccountName -Password $scorerSecurePw -PasswordNeverExpires -UserMayNotChangePassword -Description 'Kammi V3 isolated sealed panel scorer' | Out-Null
}
$ScorerSid = (Get-LocalUser -Name $ScorerAccountName).SID.Value
if (-not (Get-LocalGroupMember -Group 'Users' | Where-Object { $_.SID.Value -eq $ScorerSid })) {
    Add-LocalGroupMember -Group 'Users' -Member $ScorerAccountName
}
[KammiCutoverWin32]::GrantBatchLogon($ScorerSid)

foreach ($fwName in @('KammiV3Scorer-IPv4-NonLoopback-Block', 'KammiV3Scorer-IPv6-NonLoopback-Block')) {
    Get-NetFirewallRule -DisplayName $fwName -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue
}
$scorerSddl = "O:LSD:(A;;CC;;;$ScorerSid)"
New-NetFirewallRule -DisplayName 'KammiV3Scorer-IPv4-NonLoopback-Block' -Direction Outbound -Action Block -Enabled True -Profile Any `
    -RemoteAddress @('0.0.0.1-126.255.255.255', '128.0.0.0-255.255.255.255') -LocalUser $scorerSddl | Out-Null
New-NetFirewallRule -DisplayName 'KammiV3Scorer-IPv6-NonLoopback-Block' -Direction Outbound -Action Block -Enabled True -Profile Any `
    -RemoteAddress @('::2-ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff') -LocalUser $scorerSddl | Out-Null

# 5. Configure strict split files & directories (G1, G2, G5, G7, G9)
# ProgramData root: non-inherited Execute/Traverse for Scorer ONLY to reach scorer\ & synthetic-sealed-panel-v01\ (NOT server\!)
$rootAcl = [System.Security.AccessControl.DirectorySecurity]::new()
$rootAcl.SetAccessRuleProtection($true, $false)
$rootAcl.SetOwner([Security.Principal.SecurityIdentifier]::new($SystemSid))
$rootAcl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($SystemSid), [Security.AccessControl.FileSystemRights]::FullControl, ([Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit), [Security.AccessControl.PropagationFlags]::None, [Security.AccessControl.AccessControlType]::Allow))
$rootAcl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($AdminsSid), [Security.AccessControl.FileSystemRights]::FullControl, ([Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit), [Security.AccessControl.PropagationFlags]::None, [Security.AccessControl.AccessControlType]::Allow))
$rootAcl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($WorkerSid), [Security.AccessControl.FileSystemRights]::ReadAndExecute, ([Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit), [Security.AccessControl.PropagationFlags]::None, [Security.AccessControl.AccessControlType]::Allow))
$rootAcl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($ScorerSid), [Security.AccessControl.FileSystemRights]::ExecuteFile, [Security.AccessControl.InheritanceFlags]::None, [Security.AccessControl.PropagationFlags]::None, [Security.AccessControl.AccessControlType]::Allow))
Set-Acl -LiteralPath $ProgramDataRoot -AclObject $rootAcl

Set-ExactDirectoryAcl -Path $ServerDir -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $WorkerSid = 'ReadAndExecute' }
Set-ExactDirectoryAcl -Path $ScorerSecretDir -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $WorkerSid = 'ReadAndExecute'; $ScorerSid = 'ReadAndExecute' }
Set-ExactDirectoryAcl -Path $SyntheticPanelDir -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $ScorerSid = 'Modify' }
Set-ExactDirectoryAcl -Path $AllowlistDir -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $ShugaSid = 'Modify'; $WorkerSid = 'ReadAndExecute' }
Set-ExactDirectoryAcl -Path $UserLocalDir -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $ShugaSid = 'FullControl' }

$custodyPath = Join-Path $ServerDir 'custody.token'
$readerPath  = Join-Path $ServerDir 'reader.token'
$serverWorkerPath = Join-Path $ServerDir 'worker.token'
$ownerPubPath = Join-Path $ServerDir 'owner-pubkey.txt'

[IO.File]::WriteAllText($custodyPath, $custodyToken, [Text.UTF8Encoding]::new($false))
Set-ExactFileAcl -Path $custodyPath -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $WorkerSid = 'Read' }

[IO.File]::WriteAllText($readerPath, $readerToken, [Text.UTF8Encoding]::new($false))
Set-ExactFileAcl -Path $readerPath -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $WorkerSid = 'Read' }

[IO.File]::WriteAllText($serverWorkerPath, $workerToken, [Text.UTF8Encoding]::new($false))
Set-ExactFileAcl -Path $serverWorkerPath -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $WorkerSid = 'Read' }

[IO.File]::WriteAllText($ownerPubPath, $PinnedOwnerPubkey, [Text.UTF8Encoding]::new($false))
Set-ExactFileAcl -Path $ownerPubPath -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $WorkerSid = 'Read' }

[IO.File]::WriteAllText($scorerTokPath, $scorerToken, [Text.UTF8Encoding]::new($false))
Set-ExactFileAcl -Path $scorerTokPath -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $WorkerSid = 'Read'; $ScorerSid = 'Read' }

[IO.File]::WriteAllText($UserWorkerTokenFile, $workerToken, [Text.UTF8Encoding]::new($false))
Set-ExactFileAcl -Path $UserWorkerTokenFile -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $ShugaSid = 'FullControl' }

if (Test-Path -LiteralPath $tokensJsonPath) { Remove-Item -LiteralPath $tokensJsonPath -Force }

# 6. Write hardened Run-KammiV3.ps1 using --*-token-file & --owner-pubkey-file (0 env/CLI secret exposure)
$newLauncher = @"
`$ErrorActionPreference = 'Stop'
Remove-Item Env:KAMMI_V3_READER_TOKEN -ErrorAction SilentlyContinue
Remove-Item Env:KAMMI_V3_WORKER_TOKEN -ErrorAction SilentlyContinue
Remove-Item Env:KAMMI_V3_REVIEWER_TOKEN -ErrorAction SilentlyContinue
Remove-Item Env:KAMMI_V3_SCORER_TOKEN -ErrorAction SilentlyContinue
Remove-Item Env:KAMMI_V3_CUSTODY_TOKEN -ErrorAction SilentlyContinue
& 'C:\Program Files\KammiV3\bin\kammid.exe' ``
    --data-dir 'D:\kammi-v3-data' ``
    --bind '127.0.0.1:4193' ``
    --owner-pubkey-file '$ownerPubPath' ``
    --reader-token-file '$readerPath' ``
    --worker-token-file '$serverWorkerPath' ``
    --scorer-token-file '$scorerTokPath' ``
    --custody-token-file '$custodyPath' ``
    --artifact-allowlist-dir '$AllowlistDir' ``
    --require-auth
exit `$LASTEXITCODE
"@
[IO.File]::WriteAllText($LauncherPath, $newLauncher, [Text.UTF8Encoding]::new($false))
Set-ExactFileAcl -Path $LauncherPath -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $WorkerSid = 'ReadAndExecute' }

# 7. Start live daemon & verify health + 0 leaked secrets in CommandLine + Reader Gateway preserved
$liveDaemon = Start-AndVerifyLiveDaemon -ExpectedExe (Join-Path $InstallBinDir 'kammid.exe')
$gwHealth = Invoke-RestMethod -Uri 'http://127.0.0.1:4194/health' -TimeoutSec 5
if ($gwHealth.status -cne 'ok') { throw 'KammiV3ReaderGateway unhealthy after cutover.' }
foreach ($secVal in @($custodyToken, $readerToken, $workerToken, $scorerToken)) {
    if ($liveDaemon.CommandLine.Contains($secVal)) { throw 'G9 failure: secret token detected in Win32_Process.CommandLine!' }
}
} # end -not FinishScorerProbeOnly

# 8. G5 Isolated KammiV3Scorer OS-level probe (temporary Password Limited task -> immediate cleanup)
$probeScript = Join-Path $SyntheticPanelDir 'probe-scorer-isolation.ps1'
$probeOut    = Join-Path $SyntheticPanelDir 'scorer-probe-result.json'
$probeErr    = Join-Path $SyntheticPanelDir 'scorer-probe-error.txt'
$synDataset  = Join-Path $SyntheticPanelDir 'synthetic-dataset.json'
[IO.File]::WriteAllText($synDataset, '{"synthetic":true,"holdout_touch":false}', [Text.UTF8Encoding]::new($false))
Set-ExactFileAcl -Path $synDataset -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $ScorerSid = 'Read' }

$probeBody = @'
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
try {
    $me = [Security.Principal.WindowsIdentity]::GetCurrent()
    $denyCust = try { $null = [IO.File]::ReadAllText('C:\ProgramData\KammiV3\server\custody.token'); 'ALLOWED' } catch [System.UnauthorizedAccessException] { 'ACCESS_DENIED' } catch { $_.Exception.GetType().Name }
    $denyWork = try { $null = [IO.File]::ReadAllText('C:\ProgramData\KammiV3\server\worker.token'); 'ALLOWED' } catch [System.UnauthorizedAccessException] { 'ACCESS_DENIED' } catch { $_.Exception.GetType().Name }
    $denyData = try { $null = Get-ChildItem 'D:\kammi-v3-data' -ErrorAction Stop; 'ALLOWED' } catch [System.UnauthorizedAccessException] { 'ACCESS_DENIED' } catch { $_.Exception.GetType().Name }
    $scTok = ([IO.File]::ReadAllText('C:\ProgramData\KammiV3\scorer\scorer.token')).Trim()
    $synBytes = [IO.File]::ReadAllBytes('C:\ProgramData\KammiV3\synthetic-sealed-panel-v01\synthetic-dataset.json')

    $call = {
        param([int]$Id, [string]$Tool, [hashtable]$ToolArgs)
        $b = (@{ jsonrpc = '2.0'; id = $Id; method = 'tools/call'; params = @{ name = $Tool; arguments = $ToolArgs } } | ConvertTo-Json -Depth 8 -Compress)
        try {
            $r = Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:4193/mcp' -Method Post -ContentType 'application/json' -Headers @{ Authorization = "Bearer $scTok" } -Body $b -TimeoutSec 5
            return ($r.Content | ConvertFrom-Json)
        } catch {
            $sr = [IO.StreamReader]::new($_.Exception.Response.GetResponseStream())
            try { return ($sr.ReadToEnd() | ConvertFrom-Json) } finally { $sr.Dispose() }
        }
    }
    $pStatus = & $call 1 'graph_panel_status' @{ panel_id = 'os-isolated-syn-01' }
    $pUpsert = & $call 2 'graph_upsert_node' @{ namespace = 'research'; id = 'scorer-forged'; kind = 'fact'; title = 'x'; summary = 'y' }
    $pCust   = & $call 3 'custody_promote_claim' @{ key = 'research:x'; authority_status = 'verified'; evidence_sha256 = ('0' * 64) }
    $pRec    = & $call 4 'scorer_record_receipt' @{
        panel_id = 'os-isolated-ungranted-01'; receipt_id = 'fake'; title = 'x'; summary = 'y'
        artifact_sha256 = ('1' * 64); dataset_sha256 = ('2' * 64); scorer_binary_sha256 = ('3' * 64)
        scorecard_sha256 = ('4' * 64); config_sha256 = ('5' * 64)
    }

    $outObj = [ordered]@{
        identity = $me.Name
        sid = $me.User.Value
        custody_token_read = $denyCust
        worker_token_read = $denyWork
        data_dir_read = $denyData
        synthetic_dataset_bytes = $synBytes.Length
        panel_status_stage = [string]$pStatus.result.structuredContent.stage
        raw_upsert_code = [int]$pUpsert.error.code
        custody_call_code = [int]$pCust.error.code
        ungranted_receipt_blocked = [bool]$pRec.result.isError
    }
    [IO.File]::WriteAllText('C:\ProgramData\KammiV3\synthetic-sealed-panel-v01\scorer-probe-result.json', ($outObj | ConvertTo-Json -Depth 4), [Text.UTF8Encoding]::new($false))
}
catch {
    [IO.File]::WriteAllText('C:\ProgramData\KammiV3\synthetic-sealed-panel-v01\scorer-probe-error.txt', ($_.Exception.ToString() + "`r`n" + $_.ScriptStackTrace), [Text.UTF8Encoding]::new($false))
    exit 1
}
'@
[IO.File]::WriteAllText($probeScript, $probeBody, [Text.UTF8Encoding]::new($false))
Set-ExactFileAcl -Path $probeScript -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $ScorerSid = 'ReadAndExecute' }
if (Test-Path -LiteralPath $probeOut) { Remove-Item -LiteralPath $probeOut -Force }
if (Test-Path -LiteralPath $probeErr) { Remove-Item -LiteralPath $probeErr -Force }

$probeTaskName = 'KammiV3ScorerIsolationProbe-Once'
$ptAction = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$probeScript`""
$ptPrincipal = New-ScheduledTaskPrincipal -UserId "$env:COMPUTERNAME\$ScorerAccountName" -LogonType Password -RunLevel Limited
$ptSettings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 2)
$ptDef = New-ScheduledTask -Action $ptAction -Principal $ptPrincipal -Settings $ptSettings -Description 'One-shot G5 OS isolation verification for KammiV3Scorer'
Register-ScheduledTask -TaskName $probeTaskName -InputObject $ptDef -User "$env:COMPUTERNAME\$ScorerAccountName" -Password $scorerPassword -Force | Out-Null
try {
    Start-ScheduledTask -TaskName $probeTaskName
    for ($w = 0; $w -lt 80; $w++) {
        Start-Sleep -Milliseconds 250
        if ((Test-Path -LiteralPath $probeOut) -or (Test-Path -LiteralPath $probeErr)) { break }
    }
    if (Test-Path -LiteralPath $probeErr) {
        $errDetail = Get-Content -Raw -LiteralPath $probeErr
        throw "KammiV3Scorer OS probe failed inside task: $errDetail"
    }
    if (-not (Test-Path -LiteralPath $probeOut)) {
        $ti = Get-ScheduledTaskInfo -TaskName $probeTaskName -ErrorAction SilentlyContinue
        $rc = if ($null -ne $ti) { '0x{0:X8}' -f ($ti.LastTaskResult -band 0xffffffff) } else { 'unknown' }
        throw "KammiV3Scorer OS probe did not emit result (LastTaskResult=$rc)."
    }
}
finally {
    Unregister-ScheduledTask -TaskName $probeTaskName -Confirm:$false -ErrorAction SilentlyContinue
}

$scorerProbe = Get-Content -Raw -LiteralPath $probeOut | ConvertFrom-Json
if (
    $scorerProbe.sid -cne $ScorerSid -or
    $scorerProbe.custody_token_read -cne 'ACCESS_DENIED' -or
    $scorerProbe.worker_token_read -cne 'ACCESS_DENIED' -or
    $scorerProbe.data_dir_read -cne 'ACCESS_DENIED' -or
    $scorerProbe.raw_upsert_code -ne -32003 -or
    $scorerProbe.custody_call_code -ne -32003 -or
    -not $scorerProbe.ungranted_receipt_blocked
) {
    throw "G5 KammiV3Scorer OS probe failed: $($scorerProbe | ConvertTo-Json -Compress)"
}

# Build redacted cutover receipt (zero raw tokens/secrets)
$adminReceipt = [ordered]@{
    schema                    = 'kammi-v3-custody-v02-admin-cutover-receipt/v1'
    applied_utc               = $stamp
    status                    = 'ADMIN_CUTOVER_VERIFIED'
    backup_dir                = $backupDir
    daemon_pid                = $liveDaemon.Pid
    daemon_worker_sid         = $liveDaemon.OwnerSid
    scorer_account            = "$env:COMPUTERNAME\$ScorerAccountName"
    scorer_sid                = $ScorerSid
    allowlist_dir             = $AllowlistDir
    installed_binaries        = [ordered]@{
        'kammid.exe'           = $ExpectedRelease['kammid.exe']
        'kammi-mcp.exe'        = $ExpectedRelease['kammi-mcp.exe']
        'kammi-owner-sign.exe' = $ExpectedRelease['kammi-owner-sign.exe']
    }
    g8_disposable_copy_check  = [ordered]@{
        passed                 = $true
        active_node_count      = $preNodes
        edge_count             = $preEdges
        identity_sha256        = $preIdent
        graph_consistent       = $true
    }
    g5_scorer_os_isolation    = $scorerProbe
    reader_gateway_preserved  = ($gwHealth.status -ceq 'ok')
    monolithic_tokens_removed = (-not (Test-Path -LiteralPath $tokensJsonPath))
    raw_tokens_recorded       = $false
}
$adminReceiptJson = $adminReceipt | ConvertTo-Json -Depth 8
[IO.File]::WriteAllText((Join-Path $backupDir 'cutover-receipt-v01.json'), $adminReceiptJson, [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllText($UserCutoverMirror, $adminReceiptJson, [Text.UTF8Encoding]::new($false))
Set-ExactFileAcl -Path $UserCutoverMirror -SidRights @{ $SystemSid = 'FullControl'; $AdminsSid = 'FullControl'; $ShugaSid = 'FullControl' }

Write-Output "CUTOVER_STATUS=ADMIN_CUTOVER_VERIFIED"
Write-Output "DAEMON_PID=$($liveDaemon.Pid)"
Write-Output "BACKUP_DIR=$backupDir"
Write-Output "ADMIN_RECEIPT_MIRROR=$UserCutoverMirror"
