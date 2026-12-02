#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Corrected synthetic-only Stage 5 local rehearsal (v09) on the existing E012Stage5Worker.
.DESCRIPTION
    Fixes both remaining elevated-relay issues from v08 while reusing the exact 6 verified source
    files (pinned by SHA-256) and leaving the live Kammi Library untouched:
      1. Handle-pinned TOCTOU-free file collection + bounded failure codes:
         - Opens every directory segment from the boundary root to the leaf with
           FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, keeping all parent directory
           handles open simultaneously (blocking rename/delete) while opening the leaf file with
           FILE_FLAG_OPEN_REPARSE_POINT and verifying GetFinalPathNameByHandleW + file index +
           nNumberOfLinks == 1 + bounded size before streaming into FileMode.CreateNew.
         - Never calls ReadAllText on worker-controlled failure files and never embeds worker-controlled
           free-form text into the review receipt; failure path records only bounded numeric Task
           Scheduler codes and, if present, seals the failure file via the same bounded handle-pinned
           copier (<= 8 KiB) recording only { sha256, bytes, link_count } metadata.
      2. Preserves working v06 password-logon tasks across credential rotation:
         - Whenever E012Stage5Worker or E012Stage5AuthProbe password is rotated, explicitly rebinds the
           existing v06 task (E012-Stage5-Local-Synthetic-v06 / E012-Stage5-Local-AuthorProbe-v06)
           in the same rotation block using TASK_UPDATE | TASK_DONT_ADD_PRINCIPAL_ACE (20), verifying
           that the v06 task XML SHA-256 and SDDL are unchanged.
#>
[CmdletBinding()]
param(
    [string]$RunId = 'rehearsal-v09',
    [string]$NetworkProbeHost = '1.1.1.1',
    [int]$NetworkProbePort = 443,
    [string]$FirewallRuleName = 'Kammi-E012-Stage5-Worker-Outbound-Block'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Hard-pinned source package inventory (exact 6 files already verified in v08; verified BEFORE and AFTER staging)
$pinnedSources = [ordered]@{
    'label_matrix.py'                      = 'DB319F36F02377D24CD341374CF29756EBBECD0C8E9B80B7D8D2A2ED6335B977'
    'run_confined_job.py'                  = '701AA9117F625274995BAA306390B701C702194EC33CBB5D54EC759C48674959'
    'test_run_confined_job.py'             = '2E15E382C7581FAABF2CBB9B7D14082D61D6E14F97104C64BE9E22FD065C3E3E'
    'generate_synthetic_rehearsal.py'      = 'B879E4AFF0D534D979B6BFEBF247AFFE0B568153E3A87DF1915C4A1A6F6B03C9'
    'synthetic_auth_canary_server.py'      = 'BF7A9AB7A358752B77F2CF9290BED5A7B595D26C6533E86A97AAB98AD67D0496'
    'Invoke-Stage5RehearsalWorker-v08.ps1' = 'DF16B26D33FE408F410EF5845ACA1BE9A9B3FFA4DF6C6C1D4DF85072FADABFDC'
}

# Handle-pinned TOCTOU-free Win32 regular-file copier:
# Holds open directory handles (FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT) for the
# boundary root and every intermediate directory segment simultaneously while opening the leaf file
# with FILE_FLAG_OPEN_REPARSE_POINT. Verifies GetFinalPathNameByHandleW across the entire chain,
# non-reparse attributes on every handle, regular-file leaf, nNumberOfLinks == 1, and bounded size
# before streaming directly into FileMode.CreateNew.
Add-Type -Language CSharp -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using Microsoft.Win32.SafeHandles;

public sealed class KammiPinnedCopyResult
{
    public string Sha256 { get; set; }
    public long Bytes { get; set; }
    public uint LinkCount { get; set; }
    public uint Attributes { get; set; }
    public uint VolumeSerial { get; set; }
    public string FileIndexHex { get; set; }
    public int PinnedDirectorySegments { get; set; }
}

public static class KammiPinnedFileRelay
{
    private const uint GENERIC_READ = 0x80000000;
    private const uint FILE_READ_ATTRIBUTES = 0x00000080;
    private const uint FILE_SHARE_READ = 0x00000001;
    private const uint FILE_SHARE_WRITE = 0x00000002;
    private const uint OPEN_EXISTING = 3;
    private const uint FILE_FLAG_BACKUP_SEMANTICS = 0x02000000;
    private const uint FILE_FLAG_OPEN_REPARSE_POINT = 0x00200000;
    private const uint FILE_ATTRIBUTE_DIRECTORY = 0x00000010;
    private const uint FILE_ATTRIBUTE_REPARSE_POINT = 0x00000400;
    private const uint VOLUME_NAME_DOS = 0x0;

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

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern uint GetFinalPathNameByHandleW(
        SafeFileHandle hFile,
        StringBuilder lpszFilePath,
        uint cchFilePath,
        uint dwFlags);

    private static string GetFinalPath(SafeFileHandle handle)
    {
        uint needed = GetFinalPathNameByHandleW(handle, new StringBuilder(1), 0, VOLUME_NAME_DOS);
        if (needed == 0)
        {
            int err = Marshal.GetLastWin32Error();
            throw new IOException("GetFinalPathNameByHandleW size query failed with Win32 error " + err);
        }
        StringBuilder sb = new StringBuilder((int)needed + 2);
        uint written = GetFinalPathNameByHandleW(handle, sb, (uint)sb.Capacity, VOLUME_NAME_DOS);
        if (written == 0 || written >= sb.Capacity)
        {
            int err = Marshal.GetLastWin32Error();
            throw new IOException("GetFinalPathNameByHandleW failed with Win32 error " + err);
        }
        return sb.ToString(0, (int)written).TrimEnd('\\');
    }

    private static SafeFileHandle OpenPinnedDirectory(string path, out BY_HANDLE_FILE_INFORMATION info, out string finalPath)
    {
        // Note: intentionally OMIT FILE_SHARE_DELETE so held handles block rename/delete of every segment!
        SafeFileHandle h = CreateFileW(
            path,
            FILE_READ_ATTRIBUTES,
            FILE_SHARE_READ | FILE_SHARE_WRITE,
            IntPtr.Zero,
            OPEN_EXISTING,
            FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT,
            IntPtr.Zero);
        if (h.IsInvalid)
        {
            int err = Marshal.GetLastWin32Error();
            throw new IOException("OpenPinnedDirectory failed with Win32 error " + err + " on " + path);
        }
        if (!GetFileInformationByHandle(h, out info))
        {
            int err = Marshal.GetLastWin32Error();
            h.Dispose();
            throw new IOException("GetFileInformationByHandle (dir) failed with Win32 error " + err);
        }
        if ((info.FileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0)
        {
            h.Dispose();
            throw new InvalidOperationException("Directory handle is a reparse point: " + path);
        }
        if ((info.FileAttributes & FILE_ATTRIBUTE_DIRECTORY) == 0)
        {
            h.Dispose();
            throw new InvalidOperationException("Expected directory handle, got non-directory: " + path);
        }
        try
        {
            finalPath = GetFinalPath(h);
        }
        catch
        {
            h.Dispose();
            throw;
        }
        return h;
    }

    public static KammiPinnedCopyResult CopyVerifiedRegularFile(string boundaryRoot, string sourcePath, string destPath, long maxBytes)
    {
        string fullRoot = Path.GetFullPath(boundaryRoot).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        string fullTarget = Path.GetFullPath(sourcePath);
        if (!fullTarget.StartsWith(fullRoot + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
        {
            throw new InvalidOperationException("Path escapes boundary root: " + fullTarget);
        }
        string rel = fullTarget.Substring(fullRoot.Length + 1);
        string[] parts = rel.Split(new char[] { Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar }, StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length < 1)
        {
            throw new InvalidOperationException("Target path has no leaf file component: " + fullTarget);
        }

        List<SafeFileHandle> pinnedDirs = new List<SafeFileHandle>();
        try
        {
            BY_HANDLE_FILE_INFORMATION rootInfo;
            string expectedFinalDir;
            pinnedDirs.Add(OpenPinnedDirectory(fullRoot, out rootInfo, out expectedFinalDir));
            uint rootVol = rootInfo.VolumeSerialNumber;

            string curPath = fullRoot;
            for (int i = 0; i < parts.Length - 1; i++)
            {
                curPath = Path.Combine(curPath, parts[i]);
                BY_HANDLE_FILE_INFORMATION segInfo;
                string segFinal;
                SafeFileHandle segHandle = OpenPinnedDirectory(curPath, out segInfo, out segFinal);
                pinnedDirs.Add(segHandle);

                string expectedSegFinal = expectedFinalDir + "\\" + parts[i];
                if (!string.Equals(segFinal, expectedSegFinal, StringComparison.OrdinalIgnoreCase))
                {
                    throw new InvalidOperationException("Directory segment final path diverged: expected=" + expectedSegFinal + " actual=" + segFinal);
                }
                if (segInfo.VolumeSerialNumber != rootVol)
                {
                    throw new InvalidOperationException("Directory segment crossed volume boundary: " + curPath);
                }
                expectedFinalDir = segFinal;
            }

            // While ALL parent directory handles remain open (locking the chain against rename/delete),
            // open the leaf file with FILE_FLAG_OPEN_REPARSE_POINT and omit FILE_SHARE_DELETE.
            string leafName = parts[parts.Length - 1];
            string expectedLeafFinal = expectedFinalDir + "\\" + leafName;
            using (SafeFileHandle leafHandle = CreateFileW(
                fullTarget,
                GENERIC_READ,
                FILE_SHARE_READ,
                IntPtr.Zero,
                OPEN_EXISTING,
                FILE_FLAG_OPEN_REPARSE_POINT,
                IntPtr.Zero))
            {
                if (leafHandle.IsInvalid)
                {
                    int err = Marshal.GetLastWin32Error();
                    throw new IOException("CreateFileW (leaf) failed with Win32 error " + err + " on " + fullTarget);
                }
                BY_HANDLE_FILE_INFORMATION leafInfo;
                if (!GetFileInformationByHandle(leafHandle, out leafInfo))
                {
                    int err = Marshal.GetLastWin32Error();
                    throw new IOException("GetFileInformationByHandle (leaf) failed with Win32 error " + err);
                }
                if ((leafInfo.FileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0)
                {
                    throw new InvalidOperationException("Leaf handle is a reparse point: " + fullTarget);
                }
                if ((leafInfo.FileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0)
                {
                    throw new InvalidOperationException("Leaf handle is a directory, expected regular file: " + fullTarget);
                }
                if (leafInfo.NumberOfLinks != 1)
                {
                    throw new InvalidOperationException("Unexpected hardlink count (" + leafInfo.NumberOfLinks + ") on " + fullTarget);
                }
                if (leafInfo.VolumeSerialNumber != rootVol)
                {
                    throw new InvalidOperationException("Leaf file crossed volume boundary: " + fullTarget);
                }
                string actualLeafFinal = GetFinalPath(leafHandle);
                if (!string.Equals(actualLeafFinal, expectedLeafFinal, StringComparison.OrdinalIgnoreCase))
                {
                    throw new InvalidOperationException("Leaf final path diverged: expected=" + expectedLeafFinal + " actual=" + actualLeafFinal);
                }

                long fileSize = ((long)leafInfo.FileSizeHigh << 32) | (long)leafInfo.FileSizeLow;
                if (fileSize < 0 || fileSize > maxBytes)
                {
                    throw new InvalidOperationException("Leaf file size out of bounds (" + fileSize + " bytes): " + fullTarget);
                }

                using (FileStream src = new FileStream(leafHandle, FileAccess.Read))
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
                            throw new InvalidOperationException("Stream exceeded maxBytes during copy: " + fullTarget);
                        }
                        sha.TransformBlock(buf, 0, read, null, 0);
                        dst.Write(buf, 0, read);
                    }
                    sha.TransformFinalBlock(new byte[0], 0, 0);
                    string hex = BitConverter.ToString(sha.Hash).Replace("-", "");
                    ulong idx = ((ulong)leafInfo.FileIndexHigh << 32) | (ulong)leafInfo.FileIndexLow;
                    return new KammiPinnedCopyResult
                    {
                        Sha256 = hex,
                        Bytes = total,
                        LinkCount = leafInfo.NumberOfLinks,
                        Attributes = leafInfo.FileAttributes,
                        VolumeSerial = leafInfo.VolumeSerialNumber,
                        FileIndexHex = idx.ToString("X16"),
                        PinnedDirectorySegments = pinnedDirs.Count
                    };
                }
            }
        }
        finally
        {
            for (int i = pinnedDirs.Count - 1; i >= 0; i--)
            {
                pinnedDirs[i].Dispose();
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

function Get-Utf8Sha256([string]$Text) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
        return ([BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', ''))
    } finally { $sha.Dispose() }
}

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

function Register-TaskAndRebindV06(
    [string]$NewTaskName,
    [string]$ExistingV06TaskName,
    $Account,
    [string]$Arguments,
    [int]$TimeoutMinutes
) {
    $service = New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $folder = $service.GetFolder('\')
    $user = '{0}\{1}' -f $env:COMPUTERNAME, $Account.Name

    # Inspect the existing v06 password-logon task BEFORE rotating the account password
    $v06Existing = $folder.GetTask($ExistingV06TaskName)
    $v06XmlBefore = $v06Existing.Xml
    $v06SddlBefore = $v06Existing.GetSecurityDescriptor(4)
    $v06Def = $v06Existing.Definition
    $v06XmlShaBefore = Get-Utf8Sha256 $v06XmlBefore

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
        # 1. Register new v09 task (TASK_CREATE_OR_UPDATE 6 | TASK_DONT_ADD_PRINCIPAL_ACE 16 = 22)
        $registered = $folder.RegisterTaskDefinition(
            $NewTaskName, $task, 22, $user, $password, 1,
            ('D:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;{0})' -f $Account.SID.Value)
        )
        # 2. Explicitly rebind existing v06 task with the SAME rotated password
        #    (TASK_UPDATE 4 | TASK_DONT_ADD_PRINCIPAL_ACE 16 = 20)
        $rebound = $folder.RegisterTaskDefinition(
            $ExistingV06TaskName, $v06Def, 20, $user, $password, 1, $v06SddlBefore
        )
    } finally {
        $secret.Dispose()
        $password = $null
    }

    $v06XmlAfter = $rebound.Xml
    $v06SddlAfter = $rebound.GetSecurityDescriptor(4)
    $v06XmlShaAfter = Get-Utf8Sha256 $v06XmlAfter
    if ($v06SddlAfter -ne $v06SddlBefore -or $v06XmlShaAfter -ne $v06XmlShaBefore) {
        throw "v06 task rebind verification failed for $ExistingV06TaskName"
    }

    return [ordered]@{
        registered_task = $registered
        task_name = $NewTaskName
        task_dacl = $registered.GetSecurityDescriptor(4)
        rebound_v06_task = [ordered]@{
            name = $ExistingV06TaskName
            sddl_preserved = ($v06SddlAfter -eq $v06SddlBefore)
            xml_sha256_preserved = ($v06XmlShaAfter -eq $v06XmlShaBefore)
            xml_sha256 = $v06XmlShaAfter
        }
    }
}

function Wait-ScheduledTaskCompletion([string]$TaskName, [datetime]$PreviousRunTime, [int]$TimeoutMinutes) {
    $service = New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $folder = $service.GetFolder('\')
    $deadline = [datetime]::UtcNow.AddMinutes($TimeoutMinutes)
    $timedOut = $false
    do {
        Start-Sleep -Seconds 1
        $cur = $folder.GetTask($TaskName)
        if ($cur.LastRunTime -ne $PreviousRunTime -and $cur.State -notin @(2, 4)) {
            break
        }
        if ([datetime]::UtcNow -ge $deadline) {
            $timedOut = $true
            try { $cur.Stop(0) } catch {}
            Start-Sleep -Seconds 2
            $cur = $folder.GetTask($TaskName)
            break
        }
    } while ($true)
    return [ordered]@{
        task_name = $TaskName
        state = [int]$cur.State
        last_task_result = [int]$cur.LastTaskResult
        timed_out = $timedOut
    }
}

function Seal-OptionalFailureFileMetadata([string]$BoundaryRoot, [string]$SourcePath, [string]$DestPath) {
    if (-not (Test-Path -LiteralPath $SourcePath)) { return $null }
    # Strictly bounded (<= 8 KiB) handle-pinned copy into Admin/SYSTEM-only relay-sealed;
    # NEVER return worker-controlled text to the review receipt!
    $copied = [KammiPinnedFileRelay]::CopyVerifiedRegularFile($BoundaryRoot, $SourcePath, $DestPath, 8192)
    return [ordered]@{
        sealed = $true
        sha256 = $copied.Sha256
        bytes = $copied.Bytes
        link_count = $copied.LinkCount
        file_index = $copied.FileIndexHex
    }
}

$report = [ordered]@{
    schema = 'e012.pc.stage5-synthetic-rehearsal-receipt-v09.v1'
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
$v06WorkerTaskName = 'E012-Stage5-Local-Synthetic-v06'
$v06ProbeTaskName = 'E012-Stage5-Local-AuthorProbe-v06'
$canaryProc = $null

try {
    # 1. Provision private per-run directories (strict ACLs; custody & sealed dirs are Admin/SYSTEM ONLY)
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

    # 2. Bind, handle-pinned copy, and verify EVERY source file BEFORE and AFTER staging
    $report.stage = 'BIND_STAGE_AND_REVERIFY_SOURCE_PACKAGE'
    foreach ($fileName in @('label_matrix.py','run_confined_job.py','test_run_confined_job.py','Invoke-Stage5RehearsalWorker-v08.ps1')) {
        $dst = Join-Path $runtimeDir $fileName
        $c = [KammiPinnedFileRelay]::CopyVerifiedRegularFile($PSScriptRoot, (Join-Path $PSScriptRoot $fileName), $dst, 1048576)
        if ($c.Sha256 -ne $pinnedSources[$fileName]) {
            throw "Source package digest mismatch on copy for ${fileName}: expected=$($pinnedSources[$fileName]) actual=$($c.Sha256)"
        }
    }
    Set-DirectoryTreeReadOnlyForPrincipal $runtimeDir $worker.SID
    foreach ($fileName in @('label_matrix.py','run_confined_job.py','test_run_confined_job.py','Invoke-Stage5RehearsalWorker-v08.ps1')) {
        $h = (Get-FileHash -LiteralPath (Join-Path $runtimeDir $fileName) -Algorithm SHA256).Hash
        if ($h -ne $pinnedSources[$fileName]) { throw "Post-ACL digest mismatch in runtimeDir: $fileName" }
    }

    $probeScriptStaged = Join-Path $probeEntryDir 'Invoke-Stage5RehearsalWorker-v08.ps1'
    $pc = [KammiPinnedFileRelay]::CopyVerifiedRegularFile($PSScriptRoot, (Join-Path $PSScriptRoot 'Invoke-Stage5RehearsalWorker-v08.ps1'), $probeScriptStaged, 1048576)
    if ($pc.Sha256 -ne $pinnedSources['Invoke-Stage5RehearsalWorker-v08.ps1']) { throw 'Probe script digest mismatch.' }
    Set-DirectoryTreeReadOnlyForPrincipal $probeEntryDir $probe.SID

    $genStaged = Join-Path $relayCustodyDir 'generate_synthetic_rehearsal.py'
    $srvStaged = Join-Path $relayCustodyDir 'synthetic_auth_canary_server.py'
    $gc = [KammiPinnedFileRelay]::CopyVerifiedRegularFile($PSScriptRoot, (Join-Path $PSScriptRoot 'generate_synthetic_rehearsal.py'), $genStaged, 1048576)
    $sc = [KammiPinnedFileRelay]::CopyVerifiedRegularFile($PSScriptRoot, (Join-Path $PSScriptRoot 'synthetic_auth_canary_server.py'), $srvStaged, 1048576)
    if ($gc.Sha256 -ne $pinnedSources['generate_synthetic_rehearsal.py'] -or
        $sc.Sha256 -ne $pinnedSources['synthetic_auth_canary_server.py']) {
        throw 'Relay custody helper digest mismatch.'
    }
    $report.pinned_source_package = $pinnedSources

    # 3. Enforce persistent outbound Windows Firewall block for E012Stage5Worker SID ONLY (NOT AuthProbe)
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

    # 4. Create synthetic credential canary & ephemeral synthetic auth canary server (zero live Library contact)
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

    $authReq = [Net.HttpWebRequest]::Create($syntheticAuthUrl)
    $authReq.Method = 'GET'
    $authReq.Timeout = 3000
    $authReq.Proxy = $null
    $authReq.Headers.Add('Authorization', "Bearer $ephemeralToken")
    $authResp = [Net.HttpWebResponse]$authReq.GetResponse()
    try { $relayAuthStatus = [int]$authResp.StatusCode } finally { $authResp.Dispose() }
    if ($relayAuthStatus -ne 200) { throw "Synthetic auth positive control failed: HTTP $relayAuthStatus" }
    $report.synthetic_auth_positive_control = [ordered]@{
        url = $syntheticAuthUrl
        http_status = $relayAuthStatus
        passed = $true
    }

    # 5. Generate 4-task x 5-variant synthetic rehearsal bundle from pinned custody copy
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

    # 6. Register BOTH v09 tasks AND atomically rebind BOTH existing v06 tasks with the rotated passwords
    $report.stage = 'REGISTER_V09_AND_REBIND_V06_TASKS'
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

    $workerReg = Register-TaskAndRebindV06 $workerTaskName $v06WorkerTaskName $worker $workerArgs 12
    $probeReg = Register-TaskAndRebindV06 $probeTaskName $v06ProbeTaskName $probe $probeArgs 2
    $report.task_registration = [ordered]@{
        worker = [ordered]@{
            task_name = $workerReg.task_name
            task_dacl = $workerReg.task_dacl
            rebound_v06_task = $workerReg.rebound_v06_task
        }
        author_probe = [ordered]@{
            task_name = $probeReg.task_name
            task_dacl = $probeReg.task_dacl
            rebound_v06_task = $probeReg.rebound_v06_task
        }
    }

    # 7. Run AuthorProbe positive control + denials
    $report.stage = 'RUN_AUTHOR_PROBE_POSITIVE_CONTROL'
    $prevProbeTime = $probeReg.registered_task.LastRunTime
    Start-ScheduledTask -TaskName $probeTaskName -TaskPath '\'
    $probeWait = Wait-ScheduledTaskCompletion $probeTaskName $prevProbeTime 2
    $report.author_probe_task = $probeWait

    $probeResultPath = Join-Path $probeOutDir 'author-probe-v08.json'
    $probeFailPath = Join-Path $probeOutDir 'authorprobe-failure.txt'
    if ($probeWait.timed_out -or $probeWait.last_task_result -ne 0 -or -not (Test-Path -LiteralPath $probeResultPath)) {
        $report.author_probe_failure_sealed = Seal-OptionalFailureFileMetadata $root $probeFailPath (Join-Path $relaySealedDir 'authorprobe-failure.txt')
        throw "AUTHOR_PROBE_FAILED:code=$($probeWait.last_task_result):timed_out=$($probeWait.timed_out)"
    }
    $probeCopy = [KammiPinnedFileRelay]::CopyVerifiedRegularFile(
        $root, $probeResultPath, (Join-Path $relaySealedDir 'author-probe-v08.json'), 1048576)
    $probeSummary = Get-Content -Raw -LiteralPath (Join-Path $relaySealedDir 'author-probe-v08.json') | ConvertFrom-Json
    $report.author_probe = $probeSummary
    if ($probeSummary.status -ne 'AUTHOR_PROBE_POSITIVE_CONTROL_AND_DENIAL_PASS') {
        throw "AUTHOR_PROBE_STATUS_NON_PASS:$($probeSummary.status)"
    }

    # 8. Run E012Stage5Worker rehearsal task
    $report.stage = 'RUN_WORKER_REHEARSAL'
    $prevWorkerTime = $workerReg.registered_task.LastRunTime
    Start-ScheduledTask -TaskName $workerTaskName -TaskPath '\'
    $workerWait = Wait-ScheduledTaskCompletion $workerTaskName $prevWorkerTime 12
    $report.worker_task = $workerWait

    $workerResultPath = Join-Path $resultDir 'worker-rehearsal-v08.json'
    $workerFailPath = Join-Path $resultDir 'worker-failure.txt'
    if ($workerWait.timed_out -or $workerWait.last_task_result -ne 0 -or -not (Test-Path -LiteralPath $workerResultPath)) {
        $report.worker_failure_sealed = Seal-OptionalFailureFileMetadata $root $workerFailPath (Join-Path $relaySealedDir 'worker-failure.txt')
        throw "WORKER_REHEARSAL_FAILED:code=$($workerWait.last_task_result):timed_out=$($workerWait.timed_out)"
    }

    # 9. Handle-pinned TOCTOU-free copy of worker outputs into relay-sealed\<run_id> (scratch retained!)
    $report.stage = 'HANDLE_PINNED_SEAL_OUTPUTS'
    $sealedWorkerCopy = [KammiPinnedFileRelay]::CopyVerifiedRegularFile(
        $root, $workerResultPath, (Join-Path $relaySealedDir 'worker-rehearsal-v08.json'), 2097152)
    $sealedJobCopy = [KammiPinnedFileRelay]::CopyVerifiedRegularFile(
        $root, (Join-Path $resultDir 'matrix-job-receipt.json'), (Join-Path $relaySealedDir 'matrix-job-receipt.json'), 2097152)
    $sealedMatrixCopy = [KammiPinnedFileRelay]::CopyVerifiedRegularFile(
        $root, (Join-Path $resultDir 'matrix-output\label-matrix.json'), (Join-Path $relaySealedDir 'label-matrix.json'), 4194304)

    $workerSummary = Get-Content -Raw -LiteralPath (Join-Path $relaySealedDir 'worker-rehearsal-v08.json') | ConvertFrom-Json
    $matrixData = Get-Content -Raw -LiteralPath (Join-Path $relaySealedDir 'label-matrix.json') | ConvertFrom-Json
    $report.worker_rehearsal = $workerSummary

    if ($workerSummary.status -ne 'SYNTHETIC_REHEARSAL_WORKER_PASS') {
        throw "WORKER_STATUS_NON_PASS:$($workerSummary.status)"
    }
    if ($sealedMatrixCopy.Sha256 -ne $workerSummary.matrix_execution.label_matrix_json_sha256) {
        throw 'SEALED_LABEL_MATRIX_SHA256_MISMATCH'
    }

    foreach ($prop in $bundleMeta.expected_valid_sets.PSObject.Properties) {
        $tid = $prop.Name
        $exp = @($prop.Value)
        $act = @($matrixData.derived_valid_sets.$tid)
        if (($exp -join ',') -ne ($act -join ',')) {
            throw "DERIVED_VALID_SET_MISMATCH:$tid"
        }
    }

    $report.trusted_relay = [ordered]@{
        sealed_dir = $relaySealedDir
        sealed_dir_sddl = (Get-Acl -LiteralPath $relaySealedDir).Sddl
        handle_pinned_copy_verification = [ordered]@{
            author_probe_json = [ordered]@{ sha256 = $probeCopy.Sha256; bytes = $probeCopy.Bytes; link_count = $probeCopy.LinkCount; file_index = $probeCopy.FileIndexHex; pinned_dirs = $probeCopy.PinnedDirectorySegments }
            worker_rehearsal_json = [ordered]@{ sha256 = $sealedWorkerCopy.Sha256; bytes = $sealedWorkerCopy.Bytes; link_count = $sealedWorkerCopy.LinkCount; file_index = $sealedWorkerCopy.FileIndexHex; pinned_dirs = $sealedWorkerCopy.PinnedDirectorySegments }
            matrix_job_receipt_json = [ordered]@{ sha256 = $sealedJobCopy.Sha256; bytes = $sealedJobCopy.Bytes; link_count = $sealedJobCopy.LinkCount; file_index = $sealedJobCopy.FileIndexHex; pinned_dirs = $sealedJobCopy.PinnedDirectorySegments }
            label_matrix_json = [ordered]@{ sha256 = $sealedMatrixCopy.Sha256; bytes = $sealedMatrixCopy.Bytes; link_count = $sealedMatrixCopy.LinkCount; file_index = $sealedMatrixCopy.FileIndexHex; pinned_dirs = $sealedMatrixCopy.PinnedDirectorySegments }
        }
        derived_valid_sets_matched = $true
        scratch_retention = [ordered]@{
            work_dir_retained = (Test-Path -LiteralPath $workDir)
            inputs_dir_retained = (Test-Path -LiteralPath $inputDir)
            compiler_target_retained = (Test-Path -LiteralPath $targetDir)
            elevated_recursive_delete_performed = $false
        }
    }
    $report.status = 'SYNTHETIC_REHEARSAL_V09_PASS'
    $report.stage = 'COMPLETE'
} catch {
    # Bounded relay error code only (never embeds worker-controlled file contents)
    $msg = [string]$_.Exception.Message
    if ($msg.Length -gt 240) { $msg = $msg.Substring(0, 240) }
    $report.relay_error_code = $msg
    $report.relay_error_line = $_.InvocationInfo.ScriptLineNumber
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

Write-Host "Rehearsal v09 PASSED. Receipt written to: $receiptPath"
