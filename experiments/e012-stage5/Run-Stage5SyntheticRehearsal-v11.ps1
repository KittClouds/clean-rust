#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Self-contained disposable-identity synthetic Stage 5 rehearsal (v11).
.DESCRIPTION
    Eliminates password rotation completely: touches ZERO existing accounts (E012Stage5Worker,
    E012Stage5AuthProbe), ZERO existing v06 scheduled tasks, ZERO existing v06 directories,
    and ZERO live Kammi Library files/credentials.
      - Creates two fresh disposable standard local users (E012RehV11Wkr, E012RehV11Prb),
        sets each password once at New-LocalUser creation (zero Set-LocalUser calls), grants
        SeBatchLogonRight via LsaAddAccountRights, and registers dedicated v11 tasks.
      - Stages the pinned offline toolchain (tools.tar SHA-256 verified) and all 6 pinned
        source files into a brand-new isolated root C:\ProgramData\Kammi-E012-Stage5-Rehearsal-v11
        and D:\Kammi-E012-Stage5-Rehearsal-Target-v11.
      - Preserves every v08/v09 security control: outbound Firewall positive/negative control
        (CONNECTED vs Winsock 10013 BLOCKED_BY_POLICY), synthetic localhost auth canary
        (HTTP 200 vs HTTP 401 DENIED_BY_AUTH), create-only results ACL, Windows Job Object
        confinement, handle-pinned TOCTOU-free KammiPinnedFileRelay, bounded failure codes,
        and scratch retention (no elevated recursive delete on worker-writable directories).
#>
[CmdletBinding()]
param(
    [string]$RunId = 'rehearsal-v11',
    [string]$NetworkProbeHost = '1.1.1.1',
    [int]$NetworkProbePort = 443,
    [string]$FirewallRuleName = 'Kammi-E012-Stage5-RehearsalV11-Outbound-Block'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Hard-pinned source package inventory (exact 6 files already verified; verified BEFORE and AFTER staging)
$pinnedSources = [ordered]@{
    'label_matrix.py'                      = 'DB319F36F02377D24CD341374CF29756EBBECD0C8E9B80B7D8D2A2ED6335B977'
    'run_confined_job.py'                  = '701AA9117F625274995BAA306390B701C702194EC33CBB5D54EC759C48674959'
    'test_run_confined_job.py'             = '2E15E382C7581FAABF2CBB9B7D14082D61D6E14F97104C64BE9E22FD065C3E3E'
    'generate_synthetic_rehearsal.py'      = 'B879E4AFF0D534D979B6BFEBF247AFFE0B568153E3A87DF1915C4A1A6F6B03C9'
    'synthetic_auth_canary_server.py'      = 'BF7A9AB7A358752B77F2CF9290BED5A7B595D26C6533E86A97AAB98AD67D0496'
    'Invoke-Stage5RehearsalWorker-v08.ps1' = 'DF16B26D33FE408F410EF5845ACA1BE9A9B3FFA4DF6C6C1D4DF85072FADABFDC'
}
$toolsArchive = 'D:\codex-runs\e012-stage5-offline-tools-v01\tools.tar'
$toolsArchiveSha = 'F79CEB804F5E950AA93E95AECA29E6E154B29A1B3CAD8A5D716BF01C493FA7C2'

# Win32 helpers: (1) handle-pinned TOCTOU-free regular-file relay, (2) LSA SeBatchLogonRight grant
Add-Type -Language CSharp -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.ComponentModel;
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

public static class E012V11BatchLogon
{
    [StructLayout(LayoutKind.Sequential)]
    private struct ObjectAttributes
    {
        public uint Length;
        public IntPtr RootDirectory, ObjectName;
        public uint Attributes;
        public IntPtr SecurityDescriptor, SecurityQualityOfService;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct UnicodeString
    {
        public ushort Length, MaximumLength;
        public IntPtr Buffer;
    }

    [DllImport("advapi32.dll")]
    private static extern uint LsaOpenPolicy(IntPtr systemName, ref ObjectAttributes attributes,
        uint access, out IntPtr policy);

    [DllImport("advapi32.dll")]
    private static extern uint LsaAddAccountRights(IntPtr policy, byte[] sid,
        ref UnicodeString rights, uint count);

    [DllImport("advapi32.dll")]
    private static extern uint LsaNtStatusToWinError(uint status);

    [DllImport("advapi32.dll")]
    private static extern uint LsaClose(IntPtr policy);

    public static void Grant(byte[] sid)
    {
        ObjectAttributes attributes = new ObjectAttributes { Length = (uint)Marshal.SizeOf(typeof(ObjectAttributes)) };
        IntPtr policy;
        uint status = LsaOpenPolicy(IntPtr.Zero, ref attributes, 0x810, out policy);
        if (status != 0)
            throw new Win32Exception((int)LsaNtStatusToWinError(status));
        const string name = "SeBatchLogonRight";
        UnicodeString right = new UnicodeString
        {
            Length = (ushort)(name.Length * 2),
            MaximumLength = (ushort)((name.Length + 1) * 2),
            Buffer = Marshal.StringToHGlobalUni(name)
        };
        try
        {
            status = LsaAddAccountRights(policy, sid, ref right, 1);
            if (status != 0)
                throw new Win32Exception((int)LsaNtStatusToWinError(status));
        }
        finally
        {
            Marshal.FreeHGlobal(right.Buffer);
            LsaClose(policy);
        }
    }
}
"@

$root = 'C:\ProgramData\Kammi-E012-Stage5-Rehearsal-v11'
$targetBase = 'D:\Kammi-E012-Stage5-Rehearsal-Target-v11'
$workerName = 'E012RehV11Wkr'
$probeName = 'E012RehV11Prb'
$workerTaskName = "E012-Stage5-RehearsalV11-Worker-$RunId"
$probeTaskName = "E012-Stage5-RehearsalV11-Probe-$RunId"

# Preflight: refuse reparse points and refuse overwriting any pre-existing v11 roots, accounts, or tasks
foreach ($checkDir in 'C:\ProgramData', 'D:\', $PSScriptRoot, (Split-Path $toolsArchive)) {
    $it = Get-Item -Force -LiteralPath $checkDir
    if ($it.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Refusing to operate through a reparse point: $checkDir"
    }
}
foreach ($p in $root, $targetBase) {
    if (Test-Path -LiteralPath $p) { throw "Dedicated v11 directory already exists: $p" }
}
foreach ($u in $workerName, $probeName) {
    if (Get-LocalUser -Name $u -ErrorAction SilentlyContinue) { throw "Disposable v11 user already exists: $u" }
}
foreach ($t in $workerTaskName, $probeTaskName) {
    if (Get-ScheduledTask -TaskPath '\' -TaskName $t -ErrorAction SilentlyContinue) { throw "Dedicated v11 task already exists: $t" }
}

$coordinatorSid = [Security.Principal.WindowsIdentity]::GetCurrent().User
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
    $copied = [KammiPinnedFileRelay]::CopyVerifiedRegularFile($BoundaryRoot, $SourcePath, $DestPath, 8192)
    return [ordered]@{
        sealed = $true
        sha256 = $copied.Sha256
        bytes = $copied.Bytes
        link_count = $copied.LinkCount
        file_index = $copied.FileIndexHex
    }
}

# Create top-level isolated v11 root + review directory (readable by coordinator ordinary token)
New-ScopedDirectory $root @()
$reviewDir = Join-Path $root 'review'
New-ScopedDirectory $reviewDir @(
    [Security.AccessControl.FileSystemAccessRule]::new($coordinatorSid, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
)
$receiptPath = Join-Path $reviewDir "rehearsal-receipt-$RunId.json"

$report = [ordered]@{
    schema = 'e012.pc.stage5-synthetic-rehearsal-receipt-v11.v1'
    status = 'REHEARSAL_INCOMPLETE'
    stage = 'INIT'
    run_id = $RunId
    isolated_rehearsal_root = $root
    isolated_target_root = $targetBase
    existing_v06_accounts_or_tasks_touched = $false
    password_rotation_performed = $false
    live_library_touched = $false
    protected_input_delivered = $false
    stage5_executed = $false
    scratch_retained_for_first_flight = $true
}

$runtimeBase = Join-Path $root 'runtime'
$runtimeDir = Join-Path $runtimeBase $RunId
$toolsDir = Join-Path $runtimeBase 'tools'
$probeEntryBase = Join-Path $root 'probe-entry'
$probeEntryDir = Join-Path $probeEntryBase $RunId
$probeOutBase = Join-Path $root 'probe'
$probeOutDir = Join-Path $probeOutBase $RunId
$inputsBase = Join-Path $root 'inputs'
$inputDir = Join-Path $inputsBase $RunId
$workBase = Join-Path $root 'work'
$workDir = Join-Path $workBase $RunId
$resultsBase = Join-Path $root 'results'
$resultDir = Join-Path $resultsBase $RunId
$targetDir = Join-Path $targetBase $RunId
$relayCustodyBase = Join-Path $root 'relay-custody'
$relayCustodyDir = Join-Path $relayCustodyBase $RunId
$relaySealedBase = Join-Path $root 'relay-sealed'
$relaySealedDir = Join-Path $relaySealedBase $RunId
$canaryProc = $null

try {
    # 1. Provision private Admin/SYSTEM custody & sealed directories + create disposable users
    $report.stage = 'CREATE_DISPOSABLE_IDENTITIES_AND_TASKS'
    New-ScopedDirectory $relayCustodyBase @()
    New-ScopedDirectory $relayCustodyDir @()
    New-ScopedDirectory $relaySealedBase @()
    New-ScopedDirectory $relaySealedDir @()

    # Build ephemeral synthetic canary token & path BEFORE registering tasks
    $tokBytes = [byte[]]::new(24)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($tokBytes) } finally { $rng.Dispose() }
    $ephemeralToken = 'e012-synth-' + ([BitConverter]::ToString($tokBytes).Replace('-', '').ToLowerInvariant())
    [Array]::Clear($tokBytes, 0, $tokBytes.Length)
    $syntheticCanaryFile = Join-Path $relayCustodyDir 'synthetic-credential-canary.txt'
    [IO.File]::WriteAllText($syntheticCanaryFile, "SYNTHETIC_REHEARSAL_V11_CANARY_NOT_A_LIVE_CREDENTIAL`n")
    $report.synthetic_credential_canary_path = $syntheticCanaryFile
    $report.synthetic_credential_canary_sddl = (Get-Acl -LiteralPath $syntheticCanaryFile).Sddl

    # Stage custody Python helpers + verify pinned offline tools.tar first so auth server can bind its port
    $report.stage = 'STAGE_OFFLINE_TOOLS_AND_CUSTODY_HELPERS'
    $genStaged = Join-Path $relayCustodyDir 'generate_synthetic_rehearsal.py'
    $srvStaged = Join-Path $relayCustodyDir 'synthetic_auth_canary_server.py'
    $gc = [KammiPinnedFileRelay]::CopyVerifiedRegularFile($PSScriptRoot, (Join-Path $PSScriptRoot 'generate_synthetic_rehearsal.py'), $genStaged, 1048576)
    $sc = [KammiPinnedFileRelay]::CopyVerifiedRegularFile($PSScriptRoot, (Join-Path $PSScriptRoot 'synthetic_auth_canary_server.py'), $srvStaged, 1048576)
    if ($gc.Sha256 -ne $pinnedSources['generate_synthetic_rehearsal.py'] -or
        $sc.Sha256 -ne $pinnedSources['synthetic_auth_canary_server.py']) {
        throw 'CUSTODY_HELPER_DIGEST_MISMATCH'
    }

    New-ScopedDirectory $runtimeBase @()
    New-ScopedDirectory $toolsDir @()
    $privateTar = Join-Path $relayCustodyDir 'verified-tools.tar'
    $tc = [KammiPinnedFileRelay]::CopyVerifiedRegularFile((Split-Path $toolsArchive), $toolsArchive, $privateTar, 4294967296)
    if ($tc.Sha256 -ne $toolsArchiveSha) {
        throw "OFFLINE_TOOLS_ARCHIVE_DIGEST_MISMATCH:$($tc.Sha256)"
    }
    $tarExe = Join-Path $env:SystemRoot 'System32\tar.exe'
    & $tarExe -xf $privateTar -C $toolsDir
    if ($LASTEXITCODE -ne 0) { throw "OFFLINE_TOOLS_EXTRACT_FAILED:$LASTEXITCODE" }
    Remove-Item -LiteralPath $privateTar -Force
    $report.offline_tools_archive_sha256 = $tc.Sha256

    $python = Join-Path $toolsDir 'python\python.exe'
    $cargo = Join-Path $toolsDir 'cargo\bin\cargo.exe'
    $git = Join-Path $toolsDir 'git\cmd\git.exe'
    $rustupHome = Join-Path $toolsDir 'rustup'
    $cargoHome = Join-Path $workDir 'cargo-home'

    # 2. Launch ephemeral synthetic localhost auth canary server + prove HTTP 200 positive control
    $report.stage = 'SYNTHETIC_AUTH_POSITIVE_CONTROL'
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
    if (-not (Test-Path -LiteralPath $readyFile)) { throw 'SYNTHETIC_AUTH_SERVER_BIND_TIMEOUT' }
    $srvInfo = Get-Content -Raw -LiteralPath $readyFile | ConvertFrom-Json
    $syntheticAuthUrl = "http://$($srvInfo.host):$($srvInfo.port)/v1/synthetic-protected"

    $authReq = [Net.HttpWebRequest]::Create($syntheticAuthUrl)
    $authReq.Method = 'GET'
    $authReq.Timeout = 3000
    $authReq.Proxy = $null
    $authReq.Headers.Add('Authorization', "Bearer $ephemeralToken")
    $authResp = [Net.HttpWebResponse]$authReq.GetResponse()
    try { $relayAuthStatus = [int]$authResp.StatusCode } finally { $authResp.Dispose() }
    if ($relayAuthStatus -ne 200) { throw "SYNTHETIC_AUTH_POSITIVE_CONTROL_FAILED:$relayAuthStatus" }
    $report.synthetic_auth_positive_control = [ordered]@{
        url = $syntheticAuthUrl
        http_status = $relayAuthStatus
        passed = $true
    }

    # 3. Create disposable worker & probe users ONCE (no password rotation!) and register dedicated v11 tasks
    $report.stage = 'PROVISION_DISPOSABLE_ACCOUNTS_AND_TASKS'
    $workerScriptStaged = Join-Path $runtimeDir 'Invoke-Stage5RehearsalWorker-v08.ps1'
    $probeScriptStaged = Join-Path $probeEntryDir 'Invoke-Stage5RehearsalWorker-v08.ps1'

    # Create accounts & register tasks (passing placeholder SID via helper? No — New-LocalUser first, then build args with actual SID!)
    function New-DisposableAccountAndRegister(
        [string]$AcctName,
        [string]$Desc,
        [string]$TaskName,
        [scriptblock]$BuildArgsForSid,
        [int]$TimeoutMinutes
    ) {
        $random = [byte[]]::new(32)
        $rng2 = [Security.Cryptography.RandomNumberGenerator]::Create()
        try { $rng2.GetBytes($random) } finally { $rng2.Dispose() }
        $pw = 'aA1!' + [Convert]::ToBase64String($random)
        [Array]::Clear($random, 0, $random.Length)
        $sec = ConvertTo-SecureString $pw -AsPlainText -Force
        try {
            $acct = New-LocalUser -Name $AcctName -Password $sec -Description $Desc
            $sidBytes = [byte[]]::new($acct.SID.BinaryLength)
            $acct.SID.GetBinaryForm($sidBytes, 0)
            [E012V11BatchLogon]::Grant($sidBytes)

            $argString = & $BuildArgsForSid $acct.SID.Value
            $svc = New-Object -ComObject 'Schedule.Service'
            $svc.Connect()
            $fld = $svc.GetFolder('\')
            $usr = '{0}\{1}' -f $env:COMPUTERNAME, $acct.Name
            $tsk = $svc.NewTask(0)
            $tsk.RegistrationInfo.Description = "E012 disposable synthetic rehearsal ($RunId). No protected input admitted."
            $tsk.Settings.ExecutionTimeLimit = "PT$($TimeoutMinutes + 3)M"
            $tsk.Settings.MultipleInstances = 2
            $tsk.Settings.DisallowStartIfOnBatteries = $false
            $tsk.Settings.StopIfGoingOnBatteries = $false
            $tsk.Principal.UserId = $usr
            $tsk.Principal.LogonType = 1
            $tsk.Principal.RunLevel = 0
            $act = $tsk.Actions.Create(0)
            $act.Path = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
            $act.Arguments = $argString

            $reg = $fld.RegisterTaskDefinition(
                $TaskName, $tsk, 18, $usr, $pw, 1,
                ('D:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;{0})' -f $acct.SID.Value)
            )
            return [ordered]@{
                account = $acct
                registered_task = $reg
                task_name = $TaskName
                task_dacl = $reg.GetSecurityDescriptor(4)
            }
        } finally {
            $sec.Dispose()
            $pw = $null
        }
    }

    $workerReg = New-DisposableAccountAndRegister $workerName 'E012 disposable v11 rehearsal worker' $workerTaskName {
        param($sid)
        (@(
            '-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
            '-File', "`"$workerScriptStaged`"",
            '-Role', 'Worker',
            '-Root', "`"$root`"",
            '-TargetRoot', "`"$targetDir`"",
            '-ExpectedSid', $sid,
            '-RunId', $RunId,
            '-NetworkProbeHost', $NetworkProbeHost,
            '-NetworkProbePort', $NetworkProbePort,
            '-SyntheticCanaryFile', "`"$syntheticCanaryFile`"",
            '-SyntheticAuthUrl', "`"$syntheticAuthUrl`"",
            '-LabelMatrixSha256', $pinnedSources['label_matrix.py'],
            '-ConfinedJobSha256', $pinnedSources['run_confined_job.py'],
            '-ConfinedTestSha256', $pinnedSources['test_run_confined_job.py']
        ) -join ' ')
    } 12

    $probeReg = New-DisposableAccountAndRegister $probeName 'E012 disposable v11 rehearsal author probe' $probeTaskName {
        param($sid)
        (@(
            '-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
            '-File', "`"$probeScriptStaged`"",
            '-Role', 'AuthorProbe',
            '-Root', "`"$root`"",
            '-TargetRoot', "`"$targetDir`"",
            '-ExpectedSid', $sid,
            '-RunId', $RunId,
            '-NetworkProbeHost', $NetworkProbeHost,
            '-NetworkProbePort', $NetworkProbePort,
            '-SyntheticCanaryFile', "`"$syntheticCanaryFile`"",
            '-SyntheticAuthUrl', "`"$syntheticAuthUrl`"",
            '-WorkerTaskName', $workerTaskName
        ) -join ' ')
    } 2

    $worker = $workerReg.account
    $probe = $probeReg.account
    $report.disposable_worker = [ordered]@{ name = $worker.Name; sid = $worker.SID.Value; task_name = $workerReg.task_name; task_dacl = $workerReg.task_dacl }
    $report.disposable_author_probe = [ordered]@{ name = $probe.Name; sid = $probe.SID.Value; task_name = $probeReg.task_name; task_dacl = $probeReg.task_dacl }

    # 4. Enforce outbound Windows Firewall block for disposable worker SID ONLY (NOT probe SID!)
    $report.stage = 'FIREWALL_ISOLATION'
    $localUserSddl = "O:LSD:(A;;CC;;;$($worker.SID.Value))"
    $existingFw = Get-NetFirewallRule -Name $FirewallRuleName -ErrorAction SilentlyContinue
    if ($null -ne $existingFw) { Remove-NetFirewallRule -Name $FirewallRuleName }
    $fwRule = New-NetFirewallRule `
        -Name $FirewallRuleName `
        -DisplayName 'Kammi E012 Stage 5 Rehearsal v11 Worker Outbound Block' `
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

    # 5. Provision isolated per-run directories + create-only results ACL + stage pinned source files
    $report.stage = 'STAGE_AND_REVERIFY_PINNED_RUNTIME'
    Set-DirectoryTreeReadOnlyForPrincipal $toolsDir $worker.SID
    New-ScopedDirectory $runtimeDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($worker.SID, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
    New-ScopedDirectory $probeEntryBase @()
    New-ScopedDirectory $probeEntryDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($probe.SID, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
    New-ScopedDirectory $probeOutBase @()
    New-ScopedDirectory $probeOutDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($probe.SID, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
    New-ScopedDirectory $inputsBase @()
    New-ScopedDirectory $workBase @()
    New-ScopedDirectory $workDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($worker.SID, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
    New-ScopedDirectory $targetBase @()
    New-ScopedDirectory $targetDir @(
        [Security.AccessControl.FileSystemAccessRule]::new($worker.SID, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    )
    New-ScopedDirectory $resultsBase @()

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

    foreach ($fileName in @('label_matrix.py','run_confined_job.py','test_run_confined_job.py','Invoke-Stage5RehearsalWorker-v08.ps1')) {
        $dst = Join-Path $runtimeDir $fileName
        $c = [KammiPinnedFileRelay]::CopyVerifiedRegularFile($PSScriptRoot, (Join-Path $PSScriptRoot $fileName), $dst, 1048576)
        if ($c.Sha256 -ne $pinnedSources[$fileName]) { throw "SOURCE_DIGEST_MISMATCH:$fileName" }
    }
    Set-DirectoryTreeReadOnlyForPrincipal $runtimeDir $worker.SID
    foreach ($fileName in @('label_matrix.py','run_confined_job.py','test_run_confined_job.py','Invoke-Stage5RehearsalWorker-v08.ps1')) {
        if ((Get-FileHash -LiteralPath (Join-Path $runtimeDir $fileName) -Algorithm SHA256).Hash -ne $pinnedSources[$fileName]) {
            throw "POST_ACL_DIGEST_MISMATCH:$fileName"
        }
    }

    $pc = [KammiPinnedFileRelay]::CopyVerifiedRegularFile($PSScriptRoot, (Join-Path $PSScriptRoot 'Invoke-Stage5RehearsalWorker-v08.ps1'), $probeScriptStaged, 1048576)
    if ($pc.Sha256 -ne $pinnedSources['Invoke-Stage5RehearsalWorker-v08.ps1']) { throw 'PROBE_SCRIPT_DIGEST_MISMATCH' }
    Set-DirectoryTreeReadOnlyForPrincipal $probeEntryDir $probe.SID
    $report.pinned_source_package = $pinnedSources

    # 6. Generate 4-task x 5-variant synthetic rehearsal bundle
    $report.stage = 'GENERATE_SYNTHETIC_BUNDLE'
    $genOut = & $python -I -B $genStaged $inputDir `
        --python $python --cargo $cargo --git $git `
        --rustup-home $rustupHome --cargo-home $cargoHome --timeout-seconds 120
    if ($LASTEXITCODE -ne 0) { throw "SYNTHETIC_BUNDLE_GENERATION_FAILED:$LASTEXITCODE" }
    $bundleMeta = ($genOut | Out-String) | ConvertFrom-Json
    Set-DirectoryTreeReadOnlyForPrincipal $inputDir $worker.SID
    $report.synthetic_bundle = [ordered]@{
        binding_sha256 = $bundleMeta.binding_sha256
        expected_valid_sets = $bundleMeta.expected_valid_sets
    }

    # 7. Run disposable AuthorProbe (outbound positive control CONNECTED + HTTP 401 + canary & task denials)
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

    # 8. Run disposable Worker rehearsal (Firewall 10013 + HTTP 401 + create-only + Job Object + 40-pair Rust 1.98.1 matrix)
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

    # 9. Handle-pinned TOCTOU-free seal of worker outputs (scratch retained; zero recursive delete!)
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
    $report.status = 'SYNTHETIC_REHEARSAL_V11_PASS'
    $report.stage = 'COMPLETE'
} catch {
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

Write-Host "Rehearsal v11 PASSED. Receipt written to: $receiptPath"
