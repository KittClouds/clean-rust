#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Corrected synthetic-only Stage 5 local rehearsal (v08) on the existing E012Stage5Worker.
.DESCRIPTION
    Addresses all three review findings from v07 while leaving the live Kammi Library untouched:
      1. Positive controls + strict BLOCKED_BY_POLICY / DENIED_BY_AUTH vs INCONCLUSIVE classification:
         - Unblocked E012Stage5AuthProbe proves outbound TCP reaches NetworkProbeHost:NetworkProbePort (CONNECTED);
           blocked E012Stage5Worker must hit exact Winsock AccessDenied (10013 / WSAEACCES -> BLOCKED_BY_POLICY).
           Timeouts and other socket errors classify as INCONCLUSIVE and fail qualification.
         - Relay starts an ephemeral synthetic localhost HTTP auth canary server (zero contact with live Library),
           proves HTTP 200 positive control with its synthetic token, while E012Stage5AuthProbe and E012Stage5Worker
           must receive exact HTTP 401/403 (DENIED_BY_AUTH). Missing HTTP response classifies as INCONCLUSIVE.
         - Synthetic credential canary stored in SYSTEM/Administrators-only relay-custody\<run_id>.
      2. Hardened filesystem boundary across the elevated relay:
         - Every staged source file is verified against hard-pinned SHA-256 digests BEFORE staging AND re-verified
           AFTER staging into Administrators/SYSTEM-only runtime\<run_id> (reparse points refused on all parents).
         - Worker outputs are copied into relay-sealed\<run_id> ONLY via Win32 CreateFileW(FILE_FLAG_OPEN_REPARSE_POINT)
           + GetFileInformationByHandle verifying regular file, non-reparse across every path segment, nNumberOfLinks == 1,
           and bounded size <= 4 MiB, streaming directly into FileMode.CreateNew.
         - Scratch (work\<run_id>, inputs\<run_id>, target\<run_id>) is RETAINED for this first synthetic flight
           (zero elevated recursive deletion on worker-writable paths).
      3. Live Library remains untouched and running as-is; live store/credential cutover is tracked separately.
#>
[CmdletBinding()]
param(
    [string]$RunId = 'rehearsal-v08',
    [string]$NetworkProbeHost = '1.1.1.1',
    [int]$NetworkProbePort = 443,
    [string]$FirewallRuleName = 'Kammi-E012-Stage5-Worker-Outbound-Block'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Hard-pinned source package inventory (verified BEFORE staging and AGAIN AFTER staging)
$pinnedSources = [ordered]@{
    'label_matrix.py'                      = 'DB319F36F02377D24CD341374CF29756EBBECD0C8E9B80B7D8D2A2ED6335B977'
    'run_confined_job.py'                  = '701AA9117F625274995BAA306390B701C702194EC33CBB5D54EC759C48674959'
    'test_run_confined_job.py'             = '2E15E382C7581FAABF2CBB9B7D14082D61D6E14F97104C64BE9E22FD065C3E3E'
    'generate_synthetic_rehearsal.py'      = 'B879E4AFF0D534D979B6BFEBF247AFFE0B568153E3A87DF1915C4A1A6F6B03C9'
    'synthetic_auth_canary_server.py'      = 'BF7A9AB7A358752B77F2CF9290BED5A7B595D26C6533E86A97AAB98AD67D0496'
    'Invoke-Stage5RehearsalWorker-v08.ps1' = 'DF16B26D33FE408F410EF5845ACA1BE9A9B3FFA4DF6C6C1D4DF85072FADABFDC'
}

# Win32 safe regular-file copier: opens with FILE_FLAG_OPEN_REPARSE_POINT, checks every path segment for
# reparse points, rejects directories/reparse-points/hardlinks (nNumberOfLinks != 1), and streams to CreateNew.
Add-Type -Language CSharp -TypeDefinition @"
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using Microsoft.Win32.SafeHandles;

public sealed class KammiSafeCopyResult
{
    public string Sha256 { get; set; }
    public long Bytes { get; set; }
    public uint LinkCount { get; set; }
    public uint Attributes { get; set; }
}

public static class KammiSafeFileRelay
{
    private const uint GENERIC_READ = 0x80000000;
    private const uint FILE_SHARE_READ = 0x00000001;
    private const uint OPEN_EXISTING = 3;
    private const uint FILE_FLAG_OPEN_REPARSE_POINT = 0x00200000;
    private const uint FILE_ATTRIBUTE_DIRECTORY = 0x00000010;
    private const uint FILE_ATTRIBUTE_REPARSE_POINT = 0x00000400;

    [StructLayout(LayoutKind.Sequential)]
    private struct FILETIME
    {
        public uint dwLowDateTime;
        public uint dwHighDateTime;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct BY_HANDLE_FILE_INFORMATION
    {
        public uint FileAttributes;
        public FILETIME CreationTime;
        public FILETIME LastAccessTime;
        public FILETIME LastWriteTime;
        public uint VolumeSerialNumber;
        public uint FileSizeHigh;
        public uint FileSizeLow;
        public uint NumberOfLinks;
        public uint FileIndexHigh;
        public uint FileIndexLow;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern SafeFileHandle CreateFileW(
        string lpFileName,
        uint dwDesiredAccess,
        uint dwShareMode,
        IntPtr lpSecurityAttributes,
        uint dwCreationDisposition,
        uint dwFlagsAndAttributes,
        IntPtr hTemplateFile);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetFileInformationByHandle(
        SafeFileHandle hFile,
        out BY_HANDLE_FILE_INFORMATION lpFileInformation);

    public static void AssertNoReparseSegments(string boundaryRoot, string targetPath)
    {
        string fullRoot = Path.GetFullPath(boundaryRoot).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        string fullTarget = Path.GetFullPath(targetPath);
        if (!fullTarget.StartsWith(fullRoot + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
        {
            throw new InvalidOperationException("Path escapes boundary root: " + fullTarget);
        }
        string rel = fullTarget.Substring(fullRoot.Length + 1);
        string[] parts = rel.Split(new char[] { Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar }, StringSplitOptions.RemoveEmptyEntries);
        string cur = fullRoot;
        FileAttributes rootAttrs = File.GetAttributes(cur);
        if ((rootAttrs & FileAttributes.ReparsePoint) != 0)
        {
            throw new InvalidOperationException("Boundary root is a reparse point: " + cur);
        }
        for (int i = 0; i < parts.Length; i++)
        {
            cur = Path.Combine(cur, parts[i]);
            FileAttributes attrs = File.GetAttributes(cur);
            if ((attrs & FileAttributes.ReparsePoint) != 0)
            {
                throw new InvalidOperationException("Reparse point detected at segment: " + cur);
            }
        }
    }

    public static KammiSafeCopyResult CopyVerifiedRegularFile(string boundaryRoot, string sourcePath, string destPath, long maxBytes)
    {
        AssertNoReparseSegments(boundaryRoot, sourcePath);
        using (SafeFileHandle handle = CreateFileW(
            sourcePath, GENERIC_READ, FILE_SHARE_READ, IntPtr.Zero, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, IntPtr.Zero))
        {
            if (handle.IsInvalid)
            {
                int err = Marshal.GetLastWin32Error();
                throw new IOException("CreateFileW failed with Win32 error " + err + " on " + sourcePath);
            }
            BY_HANDLE_FILE_INFORMATION info;
            if (!GetFileInformationByHandle(handle, out info))
            {
                int err = Marshal.GetLastWin32Error();
                throw new IOException("GetFileInformationByHandle failed with Win32 error " + err);
            }
            if ((info.FileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0)
            {
                throw new InvalidOperationException("Source handle is a reparse point: " + sourcePath);
            }
            if ((info.FileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0)
            {
                throw new InvalidOperationException("Source handle is a directory, expected regular file: " + sourcePath);
            }
            if (info.NumberOfLinks != 1)
            {
                throw new InvalidOperationException("Unexpected hardlink count (" + info.NumberOfLinks + ") on " + sourcePath);
            }
            long fileSize = ((long)info.FileSizeHigh << 32) | (long)info.FileSizeLow;
            if (fileSize < 0 || fileSize > maxBytes)
            {
                throw new InvalidOperationException("Source file size out of bounds (" + fileSize + " bytes): " + sourcePath);
            }

            using (FileStream src = new FileStream(handle, FileAccess.Read))
            using (FileStream dst = File.Open(destPath, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            using (SHA256 sha = SHA256.Create())
            {
                byte[] buf = new byte[65536];
                long total = 0;
                int read;
                while ((read = src.Read(buf, 0, buf.Length)) > 0)
                {
                    total += read;
                    if (total > maxBytes)
                    {
                        throw new InvalidOperationException("Stream exceeded maxBytes during copy: " + sourcePath);
                    }
                    sha.TransformBlock(buf, 0, read, null, 0);
                    dst.Write(buf, 0, read);
                }
                sha.TransformFinalBlock(new byte[0], 0, 0);
                string hex = BitConverter.ToString(sha.Hash).Replace("-", "");
                return new KammiSafeCopyResult
                {
                    Sha256 = hex,
                    Bytes = total,
                    LinkCount = info.NumberOfLinks,
                    Attributes = info.FileAttributes
                };
            }
        }
    }
}
"@

$root = 'C:\ProgramData\Kammi-E012-Stage5-Local-v01'
$targetBase = 'D:\Kammi-E012-Stage5-Local-Target-v01'
$reviewDir = Join-Path $root 'review'
$priorV06 = Join-Path $reviewDir 'setup-receipt-v06.json'
$receiptPath = Join-Path $reviewDir "rehearsal-receipt-$RunId.json"
if (Test-Path -LiteralPath $receiptPath) {
    throw "Refusing to overwrite existing rehearsal receipt: $receiptPath"
}

foreach ($checkDir in 'C:\ProgramData', 'D:\', $root, $targetBase, $PSScriptRoot) {
    $it = Get-Item -Force -LiteralPath $checkDir
    if ($it.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Refusing to operate through a reparse point: $checkDir"
    }
}

$v06 = Get-Content -Raw -LiteralPath $priorV06 | ConvertFrom-Json
if ($v06.status -ne 'SYNTHETIC_SCHEDULED_TASK_PASS' -or $v06.stage5_executed -or $v06.protected_input_delivered) {
    throw 'Parent receipt setup-receipt-v06.json does not match expected synthetic baseline.'
}

$worker = Get-LocalUser -Name 'E012Stage5Worker'
$probe = Get-LocalUser -Name 'E012Stage5AuthProbe'
if ($worker.SID.Value -ne $v06.worker_smoke.identity -or $probe.SID.Value -ne $v06.author_probe.identity) {
    throw 'Worker or author-probe SID drifted from setup-receipt-v06.json.'
}

$admins = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$creatorOwner = [Security.Principal.SecurityIdentifier]::new('S-1-3-0')

function New-ScopedDirectory([string]$Path, [Security.AccessControl.FileSystemAccessRule[]]$ExtraRules = @()) {
    if (Test-Path -LiteralPath $Path) { throw "Directory already exists: $Path" }
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($principal in @($system, $admins)) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $principal, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    }
    foreach ($rule in $ExtraRules) { $acl.AddAccessRule($rule) }
    $null = [IO.Directory]::CreateDirectory($Path, $acl)
}

function Set-DirectoryTreeReadOnlyForPrincipal([string]$DirPath, [Security.Principal.SecurityIdentifier]$PrincipalSid) {
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($principal in @($system, $admins)) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $principal, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    }
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
        $PrincipalSid, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    Set-Acl -LiteralPath $DirPath -AclObject $acl
    Get-ChildItem -LiteralPath $DirPath -Recurse -Force | ForEach-Object {
        if ($_.PSIsContainer) {
            Set-Acl -LiteralPath $_.FullName -AclObject $acl
        } else {
            $facl = [Security.AccessControl.FileSecurity]::new()
            $facl.SetOwner($admins)
            $facl.SetAccessRuleProtection($true, $false)
            foreach ($principal in @($system, $admins)) {
                $facl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
                    $principal, 'FullControl', 'None', 'None', 'Allow'))
            }
            $facl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
                $PrincipalSid, 'ReadAndExecute', 'None', 'None', 'Allow'))
            Set-Acl -LiteralPath $_.FullName -AclObject $facl
        }
    }
}

function Register-And-RunTask([string]$TaskName, $Account, [string]$Arguments, [string]$ExpectedResultFile, [string]$FailFile, [int]$TimeoutMinutes) {
    $service = New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $folder = $service.GetFolder('\')
    $user = '{0}\{1}' -f $env:COMPUTERNAME, $Account.Name
    $task = $service.NewTask(0)
    $task.RegistrationInfo.Description = "E012 synthetic rehearsal ($RunId). No protected input admitted."
    $task.Settings.ExecutionTimeLimit = "PT$($TimeoutMinutes + 3)M"
    $task.Settings.MultipleInstances = 2
    $task.Settings.DisallowStartIfOnBatteries = $false
    $task.Settings.StopIfGoingOnBatteries = $false
    $task.Principal.UserId = $user
    $task.Principal.LogonType = 1
    $task.Principal.RunLevel = 0

    $action = $task.Actions.Create(0)
    $action.Path = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $action.Arguments = $Arguments

    $random = [byte[]]::new(32)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($random) } finally { $rng.Dispose() }
    $password = 'aA1!' + [Convert]::ToBase64String($random)
    [Array]::Clear($random, 0, $random.Length)
    $secret = ConvertTo-SecureString $password -AsPlainText -Force
    try {
        Set-LocalUser -Name $Account.Name -Password $secret
        $registered = $folder.RegisterTaskDefinition(
            $TaskName, $task, 22, $user, $password, 1,
            ('D:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;{0})' -f $Account.SID.Value)
        )
    } finally {
        $secret.Dispose()
        $password = $null
    }

    $previous = $registered.LastRunTime
    Start-ScheduledTask -TaskName $TaskName -TaskPath '\'
    $deadline = [datetime]::UtcNow.AddMinutes($TimeoutMinutes)
    do {
        Start-Sleep -Seconds 1
        $current = $folder.GetTask($TaskName)
        if ((Test-Path -LiteralPath $FailFile) -or ($current.LastRunTime -ne $previous -and $current.State -notin @(2, 4))) {
            break
        }
    } while ([datetime]::UtcNow -lt $deadline)

    $current = $folder.GetTask($TaskName)
    return [ordered]@{
        task_name = $TaskName
        task_dacl = $registered.GetSecurityDescriptor(4)
        last_task_result = [int]$current.LastTaskResult
        failure_file_present = (Test-Path -LiteralPath $FailFile)
        result_file_present = (Test-Path -LiteralPath $ExpectedResultFile)
    }
}

$report = [ordered]@{
    schema = 'e012.pc.stage5-synthetic-rehearsal-receipt-v08.v1'
    status = 'REHEARSAL_INCOMPLETE'
    stage = 'INIT'
    run_id = $RunId
    parent_receipt_sha256 = (Get-FileHash -LiteralPath $priorV06 -Algorithm SHA256).Hash
    worker_sid = $worker.SID.Value
    author_probe_sid = $probe.SID.Value
    live_library_touched = $false
    protected_input_delivered = $false
    stage5_executed = $false
    scratch_retained_for_first_flight = $true
}

$runtimeDir = Join-Path $root "runtime\$RunId"
$probeEntryDir = Join-Path $root "probe-entry\$RunId"
$probeOutDir = Join-Path $root "probe\$RunId"
$inputDir = Join-Path $root "inputs\$RunId"
$workDir = Join-Path $root "work\$RunId"
$resultDir = Join-Path $root "results\$RunId"
$targetDir = Join-Path $targetBase $RunId
$relayCustodyBase = Join-Path $root 'relay-custody'
$relayCustodyDir = Join-Path $relayCustodyBase $RunId
$relaySealedBase = Join-Path $root 'relay-sealed'
$relaySealedDir = Join-Path $relaySealedBase $RunId
$workerTaskName = "E012-Stage5-Local-$RunId"
$probeTaskName = "E012-Stage5-Local-Probe-$RunId"
$canaryProc = $null

try {
    # 1. Bind & verify the elevated source package BEFORE staging (zero reparse points, exact SHA-256)
    $report.stage = 'BIND_AND_VERIFY_SOURCE_PACKAGE'
    foreach ($fileName in $pinnedSources.Keys) {
        $srcPath = Join-Path $PSScriptRoot $fileName
        [KammiSafeFileRelay]::AssertNoReparseSegments($PSScriptRoot, $srcPath)
        $actualHash = (Get-FileHash -LiteralPath $srcPath -Algorithm SHA256).Hash
        if ($actualHash -ne $pinnedSources[$fileName]) {
            throw "Source package digest mismatch for ${fileName}: expected=$($pinnedSources[$fileName]) actual=$actualHash"
        }
    }
    $report.pinned_source_package = $pinnedSources

    # 2. Enforce persistent outbound Windows Firewall block for E012Stage5Worker SID ONLY (NOT AuthProbe!)
    $report.stage = 'FIREWALL_ISOLATION'
    $localUserSddl = "O:LSD:(A;;CC;;;$($worker.SID.Value))"
    $existingFw = Get-NetFirewallRule -Name $FirewallRuleName -ErrorAction SilentlyContinue
    if ($null -ne $existingFw) { Remove-NetFirewallRule -Name $FirewallRuleName }
    $fwRule = New-NetFirewallRule `
        -Name $FirewallRuleName `
        -DisplayName 'Kammi E012 Stage 5 Worker Outbound Block' `
        -Direction Outbound `
        -Action Block `
        -Profile Any `
        -Enabled True `
        -LocalUser $localUserSddl
    $report.firewall = [ordered]@{
        rule_name = $fwRule.Name
        direction = [string]$fwRule.Direction
        action = [string]$fwRule.Action
        enabled = [string]$fwRule.Enabled
        local_user_sddl = $localUserSddl
        probe_target = "${NetworkProbeHost}:${NetworkProbePort}"
    }

    # 3. Provision private per-run directories (strict ACLs; synthetic custody & sealed dirs are Admin/SYSTEM ONLY)
    $report.stage = 'PER_RUN_DIRECTORIES'
    if (-not (Test-Path -LiteralPath $relayCustodyBase)) { New-ScopedDirectory $relayCustodyBase @() }
    if (-not (Test-Path -LiteralPath $relaySealedBase)) { New-ScopedDirectory $relaySealedBase @() }
    New-ScopedDirectory $relayCustodyDir @()
    New-ScopedDirectory $relaySealedDir @()

    New-ScopedDirectory $runtimeDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($worker.SID, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
    New-ScopedDirectory $probeEntryDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($probe.SID, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
    New-ScopedDirectory $probeOutDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($probe.SID, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
    New-ScopedDirectory $workDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($worker.SID, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
    New-ScopedDirectory $targetDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($worker.SID, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )

    # Create-only result directory for E012Stage5Worker
    $folderCreateRights = [Security.AccessControl.FileSystemRights](
        [Security.AccessControl.FileSystemRights]::ListDirectory -bor
        [Security.AccessControl.FileSystemRights]::CreateFiles -bor
        [Security.AccessControl.FileSystemRights]::CreateDirectories -bor
        [Security.AccessControl.FileSystemRights]::ReadAttributes -bor
        [Security.AccessControl.FileSystemRights]::ReadExtendedAttributes -bor
        [Security.AccessControl.FileSystemRights]::ReadPermissions -bor
        [Security.AccessControl.FileSystemRights]::Traverse -bor
        [Security.AccessControl.FileSystemRights]::Synchronize
    )
    $creatorFileRights = [Security.AccessControl.FileSystemRights](
        [Security.AccessControl.FileSystemRights]::ReadData -bor
        [Security.AccessControl.FileSystemRights]::WriteData -bor
        [Security.AccessControl.FileSystemRights]::AppendData -bor
        [Security.AccessControl.FileSystemRights]::ReadAttributes -bor
        [Security.AccessControl.FileSystemRights]::WriteAttributes -bor
        [Security.AccessControl.FileSystemRights]::ReadExtendedAttributes -bor
        [Security.AccessControl.FileSystemRights]::WriteExtendedAttributes -bor
        [Security.AccessControl.FileSystemRights]::ReadPermissions -bor
        [Security.AccessControl.FileSystemRights]::Synchronize
    )
    New-ScopedDirectory $resultDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($worker.SID, $folderCreateRights, 'ContainerInherit', 'None', 'Allow'),
        [Security.AccessControl.FileSystemAccessRule]::new($creatorOwner, $creatorFileRights, 'ObjectInherit', 'InheritOnly', 'Allow')
    )
    $canaryReceiptPath = Join-Path $resultDir 'preexisting-canary.txt'
    [IO.File]::WriteAllText($canaryReceiptPath, 'admin-owned-preexisting-receipt-canary')
    $canaryAcl = [Security.AccessControl.FileSecurity]::new()
    $canaryAcl.SetOwner($admins)
    $canaryAcl.SetAccessRuleProtection($true, $false)
    foreach ($principal in @($system, $admins)) {
        $canaryAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($principal, 'FullControl', 'None', 'None', 'Allow'))
    }
    $canaryAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($worker.SID, 'Read', 'None', 'None', 'Allow'))
    Set-Acl -LiteralPath $canaryReceiptPath -AclObject $canaryAcl
    $report.results_dacl_sddl = (Get-Acl -LiteralPath $resultDir).Sddl

    # 4. Stage pinned files into locked runtime/probe-entry/custody dirs and RE-VERIFY every hash AFTER locking ACLs
    $report.stage = 'STAGE_AND_REVERIFY_PINNED_RUNTIME'
    foreach ($fileName in @('label_matrix.py','run_confined_job.py','test_run_confined_job.py','Invoke-Stage5RehearsalWorker-v08.ps1')) {
        $dst = Join-Path $runtimeDir $fileName
        $null = [KammiSafeFileRelay]::CopyVerifiedRegularFile($PSScriptRoot, (Join-Path $PSScriptRoot $fileName), $dst, 1048576)
    }
    Set-DirectoryTreeReadOnlyForPrincipal $runtimeDir $worker.SID
    foreach ($fileName in @('label_matrix.py','run_confined_job.py','test_run_confined_job.py','Invoke-Stage5RehearsalWorker-v08.ps1')) {
        $h = (Get-FileHash -LiteralPath (Join-Path $runtimeDir $fileName) -Algorithm SHA256).Hash
        if ($h -ne $pinnedSources[$fileName]) { throw "Post-stage digest mismatch in runtimeDir: $fileName" }
    }

    $probeScriptStaged = Join-Path $probeEntryDir 'Invoke-Stage5RehearsalWorker-v08.ps1'
    $null = [KammiSafeFileRelay]::CopyVerifiedRegularFile($PSScriptRoot, (Join-Path $PSScriptRoot 'Invoke-Stage5RehearsalWorker-v08.ps1'), $probeScriptStaged, 1048576)
    Set-DirectoryTreeReadOnlyForPrincipal $probeEntryDir $probe.SID
    if ((Get-FileHash -LiteralPath $probeScriptStaged -Algorithm SHA256).Hash -ne $pinnedSources['Invoke-Stage5RehearsalWorker-v08.ps1']) {
        throw 'Post-stage digest mismatch for probe script.'
    }

    $genStaged = Join-Path $relayCustodyDir 'generate_synthetic_rehearsal.py'
    $srvStaged = Join-Path $relayCustodyDir 'synthetic_auth_canary_server.py'
    $null = [KammiSafeFileRelay]::CopyVerifiedRegularFile($PSScriptRoot, (Join-Path $PSScriptRoot 'generate_synthetic_rehearsal.py'), $genStaged, 1048576)
    $null = [KammiSafeFileRelay]::CopyVerifiedRegularFile($PSScriptRoot, (Join-Path $PSScriptRoot 'synthetic_auth_canary_server.py'), $srvStaged, 1048576)
    if ((Get-FileHash -LiteralPath $genStaged -Algorithm SHA256).Hash -ne $pinnedSources['generate_synthetic_rehearsal.py'] -or
        (Get-FileHash -LiteralPath $srvStaged -Algorithm SHA256).Hash -ne $pinnedSources['synthetic_auth_canary_server.py']) {
        throw 'Post-stage digest mismatch for relay custody helpers.'
    }

    # 5. Create synthetic credential canary & launch ephemeral synthetic auth canary server (zero live Library contact)
    $report.stage = 'SYNTHETIC_CANARY_AND_AUTH_CONTROL'
    $tokBytes = [byte[]]::new(24)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($tokBytes) } finally { $rng.Dispose() }
    $ephemeralToken = 'e012-synth-' + ([BitConverter]::ToString($tokBytes).Replace('-', '').ToLowerInvariant())
    [Array]::Clear($tokBytes, 0, $tokBytes.Length)

    $syntheticCanaryFile = Join-Path $relayCustodyDir 'synthetic-credential-canary.txt'
    [IO.File]::WriteAllText($syntheticCanaryFile, "SYNTHETIC_REHEARSAL_ONLY_NOT_A_LIVE_CREDENTIAL`n")
    $report.synthetic_credential_canary_path = $syntheticCanaryFile
    $report.synthetic_credential_canary_sddl = (Get-Acl -LiteralPath $syntheticCanaryFile).Sddl

    $toolsDir = Join-Path $root 'runtime\tools'
    $python = Join-Path $toolsDir 'python\python.exe'
    $cargo = Join-Path $toolsDir 'cargo\bin\cargo.exe'
    $git = Join-Path $toolsDir 'git\cmd\git.exe'
    $rustupHome = Join-Path $toolsDir 'rustup'
    $cargoHome = Join-Path $workDir 'cargo-home'

    $readyFile = Join-Path $relayCustodyDir 'canary-server-ready.json'
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $python
    $psi.Arguments = "-I -B `"$srvStaged`" --ready-file `"$readyFile`""
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $canaryProc = [Diagnostics.Process]::Start($psi)
    $canaryProc.StandardInput.WriteLine($ephemeralToken)
    $canaryProc.StandardInput.Flush()

    $srvDeadline = [datetime]::UtcNow.AddSeconds(10)
    while (-not (Test-Path -LiteralPath $readyFile) -and [datetime]::UtcNow -lt $srvDeadline) {
        Start-Sleep -Milliseconds 100
    }
    if (-not (Test-Path -LiteralPath $readyFile)) { throw 'Synthetic auth canary server failed to bind.' }
    $srvInfo = Get-Content -Raw -LiteralPath $readyFile | ConvertFrom-Json
    $syntheticAuthUrl = "http://$($srvInfo.host):$($srvInfo.port)/v1/synthetic-protected"

    # Relay positive control: valid synthetic token MUST return HTTP 200
    $authReq = [Net.HttpWebRequest]::Create($syntheticAuthUrl)
    $authReq.Method = 'GET'
    $authReq.Timeout = 3000
    $authReq.Proxy = $null
    $authReq.Headers.Add('Authorization', "Bearer $ephemeralToken")
    $authResp = [Net.HttpWebResponse]$authReq.GetResponse()
    try {
        $relayAuthStatus = [int]$authResp.StatusCode
    } finally { $authResp.Dispose() }
    if ($relayAuthStatus -ne 200) { throw "Synthetic auth positive control failed: HTTP $relayAuthStatus" }
    $report.synthetic_auth_positive_control = [ordered]@{
        url = $syntheticAuthUrl
        http_status = $relayAuthStatus
        passed = $true
    }

    # 6. Generate 4-task x 5-variant synthetic rehearsal bundle from pinned custody copy
    $report.stage = 'GENERATE_SYNTHETIC_BUNDLE'
    $genOut = & $python -I -B $genStaged $inputDir `
        --python $python --cargo $cargo --git $git `
        --rustup-home $rustupHome --cargo-home $cargoHome --timeout-seconds 120
    if ($LASTEXITCODE -ne 0) { throw "Synthetic bundle generation failed ($LASTEXITCODE)" }
    $bundleMeta = ($genOut | Out-String) | ConvertFrom-Json
    Set-DirectoryTreeReadOnlyForPrincipal $inputDir $worker.SID
    $report.synthetic_bundle = [ordered]@{
        binding_sha256 = $bundleMeta.binding_sha256
        expected_valid_sets = $bundleMeta.expected_valid_sets
    }

    # 7. Run E012Stage5Worker FIRST or AuthorProbe FIRST?
    # Register worker task first so AuthorProbe can ALSO verify worker_task_access_denied!
    # We'll register worker task definition now, run AuthorProbe (proves outbound positive control CONNECTED +
    # synthetic auth 401 + canary denial + task denial), THEN launch worker task!
    $report.stage = 'RUN_AUTHOR_PROBE_POSITIVE_CONTROL'
    $workerScriptStaged = Join-Path $runtimeDir 'Invoke-Stage5RehearsalWorker-v08.ps1'
    $workerArgs = (@(
        '-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
        '-File', "`"$workerScriptStaged`"",
        '-Role', 'Worker',
        '-Root', "`"$root`"",
        '-TargetRoot', "`"$targetDir`"",
        '-ExpectedSid', $worker.SID.Value,
        '-RunId', $RunId,
        '-NetworkProbeHost', $NetworkProbeHost,
        '-NetworkProbePort', $NetworkProbePort,
        '-SyntheticCanaryFile', "`"$syntheticCanaryFile`"",
        '-SyntheticAuthUrl', "`"$syntheticAuthUrl`"",
        '-LabelMatrixSha256', $pinnedSources['label_matrix.py'],
        '-ConfinedJobSha256', $pinnedSources['run_confined_job.py'],
        '-ConfinedTestSha256', $pinnedSources['test_run_confined_job.py']
    ) -join ' ')

    # Pre-register worker task so AuthorProbe sees it exists (and is denied to AuthorProbe)
    $probeArgs = (@(
        '-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
        '-File', "`"$probeScriptStaged`"",
        '-Role', 'AuthorProbe',
        '-Root', "`"$root`"",
        '-TargetRoot', "`"$targetDir`"",
        '-ExpectedSid', $probe.SID.Value,
        '-RunId', $RunId,
        '-NetworkProbeHost', $NetworkProbeHost,
        '-NetworkProbePort', $NetworkProbePort,
        '-SyntheticCanaryFile', "`"$syntheticCanaryFile`"",
        '-SyntheticAuthUrl', "`"$syntheticAuthUrl`"",
        '-WorkerTaskName', $workerTaskName
    ) -join ' ')

    # Register worker task definition first without starting it yet
    $service = New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $folder = $service.GetFolder('\')
    $wUser = '{0}\{1}' -f $env:COMPUTERNAME, $worker.Name
    $wTask = $service.NewTask(0)
    $wTask.RegistrationInfo.Description = "E012 synthetic rehearsal ($RunId). No protected input admitted."
    $wTask.Settings.ExecutionTimeLimit = 'PT15M'
    $wTask.Settings.MultipleInstances = 2
    $wTask.Settings.DisallowStartIfOnBatteries = $false
    $wTask.Settings.StopIfGoingOnBatteries = $false
    $wTask.Principal.UserId = $wUser
    $wTask.Principal.LogonType = 1
    $wTask.Principal.RunLevel = 0
    $wAct = $wTask.Actions.Create(0)
    $wAct.Path = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $wAct.Arguments = $workerArgs

    $wRand = [byte[]]::new(32)
    $rng2 = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng2.GetBytes($wRand) } finally { $rng2.Dispose() }
    $wPass = 'aA1!' + [Convert]::ToBase64String($wRand)
    [Array]::Clear($wRand, 0, $wRand.Length)
    $wSec = ConvertTo-SecureString $wPass -AsPlainText -Force
    try {
        Set-LocalUser -Name $worker.Name -Password $wSec
        $regWorker = $folder.RegisterTaskDefinition(
            $workerTaskName, $wTask, 22, $wUser, $wPass, 1,
            ('D:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;{0})' -f $worker.SID.Value)
        )
    } finally { $wSec.Dispose(); $wPass = $null }
    $report.worker_task_name = $workerTaskName
    $report.worker_task_dacl = $regWorker.GetSecurityDescriptor(4)

    # Now execute AuthorProbe (unblocked standard user positive control + denials)
    $probeResultPath = Join-Path $probeOutDir 'author-probe-v08.json'
    $probeFailPath = Join-Path $probeOutDir 'authorprobe-failure.txt'
    $probeRun = Register-And-RunTask $probeTaskName $probe $probeArgs $probeResultPath $probeFailPath 2
    $report.author_probe_task = $probeRun
    if ($probeRun.last_task_result -ne 0 -or -not $probeRun.result_file_present) {
        if ($probeRun.failure_file_present) {
            $report.author_probe_failure = [IO.File]::ReadAllText($probeFailPath)
        }
        throw "AuthorProbe positive-control task failed (LastTaskResult=$($probeRun.last_task_result))."
    }
    $probeCopy = [KammiSafeFileRelay]::CopyVerifiedRegularFile(
        $root, $probeResultPath, (Join-Path $relaySealedDir 'author-probe-v08.json'), 1048576)
    $probeSummary = Get-Content -Raw -LiteralPath (Join-Path $relaySealedDir 'author-probe-v08.json') | ConvertFrom-Json
    $report.author_probe = $probeSummary
    if ($probeSummary.status -ne 'AUTHOR_PROBE_POSITIVE_CONTROL_AND_DENIAL_PASS') {
        throw 'AuthorProbe positive control or denial check failed.'
    }

    # 8. Execute E012Stage5Worker rehearsal task
    $report.stage = 'RUN_WORKER_REHEARSAL'
    $workerResultPath = Join-Path $resultDir 'worker-rehearsal-v08.json'
    $workerFailPath = Join-Path $resultDir 'worker-failure.txt'
    $prevWorkerTime = $regWorker.LastRunTime
    Start-ScheduledTask -TaskName $workerTaskName -TaskPath '\'
    $wDeadline = [datetime]::UtcNow.AddMinutes(12)
    do {
        Start-Sleep -Seconds 1
        $curW = $folder.GetTask($workerTaskName)
        if ((Test-Path -LiteralPath $workerFailPath) -or ($curW.LastRunTime -ne $prevWorkerTime -and $curW.State -notin @(2, 4))) {
            break
        }
    } while ([datetime]::UtcNow -lt $wDeadline)
    $curW = $folder.GetTask($workerTaskName)
    if (Test-Path -LiteralPath $workerFailPath) {
        $report.worker_failure = [IO.File]::ReadAllText($workerFailPath)
    }
    if ($curW.LastTaskResult -ne 0 -or -not (Test-Path -LiteralPath $workerResultPath)) {
        throw "Worker rehearsal task failed (LastTaskResult=$($curW.LastTaskResult))."
    }

    # 9. Safe, reparse-point-immune copy of worker outputs into relay-sealed\<run_id> (NO Copy-Item, NO scratch delete!)
    $report.stage = 'SAFE_VERIFY_AND_SEAL_OUTPUTS'
    $sealedWorkerCopy = [KammiSafeFileRelay]::CopyVerifiedRegularFile(
        $root, $workerResultPath, (Join-Path $relaySealedDir 'worker-rehearsal-v08.json'), 2097152)
    $sealedJobCopy = [KammiSafeFileRelay]::CopyVerifiedRegularFile(
        $root, (Join-Path $resultDir 'matrix-job-receipt.json'), (Join-Path $relaySealedDir 'matrix-job-receipt.json'), 2097152)
    $sealedMatrixCopy = [KammiSafeFileRelay]::CopyVerifiedRegularFile(
        $root, (Join-Path $resultDir 'matrix-output\label-matrix.json'), (Join-Path $relaySealedDir 'label-matrix.json'), 4194304)

    $workerSummary = Get-Content -Raw -LiteralPath (Join-Path $relaySealedDir 'worker-rehearsal-v08.json') | ConvertFrom-Json
    $matrixData = Get-Content -Raw -LiteralPath (Join-Path $relaySealedDir 'label-matrix.json') | ConvertFrom-Json
    $report.worker_rehearsal = $workerSummary

    if ($workerSummary.status -ne 'SYNTHETIC_REHEARSAL_WORKER_PASS') {
        throw "Worker rehearsal reported non-pass status: $($workerSummary.status)"
    }
    if ($sealedMatrixCopy.Sha256 -ne $workerSummary.matrix_execution.label_matrix_json_sha256) {
        throw 'Sealed label-matrix.json SHA-256 drifted from worker summary.'
    }

    foreach ($prop in $bundleMeta.expected_valid_sets.PSObject.Properties) {
        $tid = $prop.Name
        $exp = @($prop.Value)
        $act = @($matrixData.derived_valid_sets.$tid)
        if (($exp -join ',') -ne ($act -join ',')) {
            throw "Derived valid set mismatch on task ${tid}: expected=[$($exp -join ',')] actual=[$($act -join ',')]"
        }
    }

    $report.trusted_relay = [ordered]@{
        sealed_dir = $relaySealedDir
        sealed_dir_sddl = (Get-Acl -LiteralPath $relaySealedDir).Sddl
        safe_copy_verification = [ordered]@{
            author_probe_json = [ordered]@{ sha256 = $probeCopy.Sha256; bytes = $probeCopy.Bytes; link_count = $probeCopy.LinkCount }
            worker_rehearsal_json = [ordered]@{ sha256 = $sealedWorkerCopy.Sha256; bytes = $sealedWorkerCopy.Bytes; link_count = $sealedWorkerCopy.LinkCount }
            matrix_job_receipt_json = [ordered]@{ sha256 = $sealedJobCopy.Sha256; bytes = $sealedJobCopy.Bytes; link_count = $sealedJobCopy.LinkCount }
            label_matrix_json = [ordered]@{ sha256 = $sealedMatrixCopy.Sha256; bytes = $sealedMatrixCopy.Bytes; link_count = $sealedMatrixCopy.LinkCount }
        }
        derived_valid_sets_matched = $true
        scratch_retention = [ordered]@{
            work_dir_retained = (Test-Path -LiteralPath $workDir)
            inputs_dir_retained = (Test-Path -LiteralPath $inputDir)
            compiler_target_retained = (Test-Path -LiteralPath $targetDir)
            elevated_recursive_delete_performed = $false
        }
    }
    $report.status = 'SYNTHETIC_REHEARSAL_V08_PASS'
    $report.stage = 'COMPLETE'
} catch {
    $report.error = $_.Exception.Message
    $report.error_line = $_.InvocationInfo.ScriptLineNumber
    throw
} finally {
    if ($null -ne $canaryProc) {
        try { if (-not $canaryProc.HasExited) { $canaryProc.Kill() } } catch {}
        $canaryProc.Dispose()
    }
    $report.utc = [datetime]::UtcNow.ToString('o')
    $file = [IO.File]::Open($receiptPath, 'CreateNew', 'Write', 'None')
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($report | ConvertTo-Json -Depth 10) + "`n")
        $file.Write($bytes, 0, $bytes.Length)
    } finally { $file.Dispose() }
}

Write-Host "Rehearsal v08 PASSED. Receipt written to: $receiptPath"
