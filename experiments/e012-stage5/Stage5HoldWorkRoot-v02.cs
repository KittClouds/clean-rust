using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

public static class Stage5HoldWorkRoot
{
    [StructLayout(LayoutKind.Sequential)]
    private struct AttributeTagInfo
    {
        public uint FileAttributes;
        public uint ReparseTag;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern SafeFileHandle CreateFileW(
        string path, uint access, uint share, IntPtr security, uint disposition, uint flags, IntPtr template);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetFileInformationByHandleEx(
        SafeFileHandle handle, int informationClass, out AttributeTagInfo info, uint size);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern uint GetFinalPathNameByHandleW(
        SafeFileHandle handle, StringBuilder name, uint size, uint flags);

    public static SafeFileHandle Open(string path)
    {
        string full = Path.GetFullPath(path).TrimEnd('\\');
        // Omit FILE_SHARE_DELETE to hold this directory's pathname until disposal.
        SafeFileHandle handle = CreateFileW(full, 0x80, 0x03, IntPtr.Zero, 3, 0x02200000, IntPtr.Zero);
        if (handle.IsInvalid)
        {
            int error = Marshal.GetLastWin32Error();
            handle.Dispose();
            throw new Win32Exception(error);
        }
        try
        {
            AttributeTagInfo info;
            if (!GetFileInformationByHandleEx(handle, 9, out info, 8) ||
                (info.FileAttributes & 0x410) != 0x10)
                throw new IOException("WORK_ROOT_DIRECTORY_IDENTITY_MISMATCH");
            StringBuilder name = new StringBuilder(512);
            uint count = GetFinalPathNameByHandleW(handle, name, (uint)name.Capacity, 0);
            if (count == 0 || count >= name.Capacity ||
                !String.Equals(name.ToString(), @"\\?\" + full, StringComparison.OrdinalIgnoreCase))
                throw new IOException("WORK_ROOT_BOUND_PATH_MISMATCH");
            return handle;
        }
        catch
        {
            handle.Dispose();
            throw;
        }
    }
}
