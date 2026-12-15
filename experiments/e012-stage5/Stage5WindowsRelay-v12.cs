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

public static class E012V12BatchLogon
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
