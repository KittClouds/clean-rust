// Minimal AppContainer launcher for the GR-00 clean-room boundary.
// Creates or reuses a named AppContainer profile (no capabilities by default) and runs a
// command line under its token. Stdout and stderr are redirected by the command shell to files
// inside the container's granted work folder, so no inheritable handles are needed.
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class GrAppContainer
{
    const int S_OK = 0;
    const int HRESULT_ALREADY_EXISTS = unchecked((int)0x800700B7);
    const uint EXTENDED_STARTUPINFO_PRESENT = 0x00080000;
    const uint CREATE_NO_WINDOW = 0x08000000;
    const uint PROC_THREAD_ATTRIBUTE_SECURITY_CAPABILITIES = 0x00020009;
    const uint INFINITE = 0xFFFFFFFF;

    [StructLayout(LayoutKind.Sequential)]
    public struct SECURITY_CAPABILITIES
    {
        public IntPtr AppContainerSid;
        public IntPtr Capabilities;
        public uint CapabilityCount;
        public uint Reserved;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct STARTUPINFO
    {
        public uint cb;
        public string lpReserved;
        public string lpDesktop;
        public string lpTitle;
        public uint dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
        public ushort wShowWindow, cbReserved2;
        public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct STARTUPINFOEX
    {
        public STARTUPINFO StartupInfo;
        public IntPtr lpAttributeList;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct PROCESS_INFORMATION
    {
        public IntPtr hProcess, hThread;
        public uint dwProcessId, dwThreadId;
    }

    [DllImport("userenv.dll", CharSet = CharSet.Unicode)]
    static extern int CreateAppContainerProfile(string name, string displayName, string description,
        IntPtr capabilities, uint capabilityCount, out IntPtr appContainerSid);

    [DllImport("userenv.dll", CharSet = CharSet.Unicode)]
    static extern int DeriveAppContainerSidFromAppContainerName(string name, out IntPtr appContainerSid);

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern bool ConvertSidToStringSidW(IntPtr sid, out IntPtr stringSid);

    [DllImport("kernel32.dll")]
    static extern IntPtr LocalFree(IntPtr mem);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool InitializeProcThreadAttributeList(IntPtr list, int count, int flags, ref IntPtr size);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool UpdateProcThreadAttribute(IntPtr list, uint flags, IntPtr attribute, IntPtr value,
        IntPtr size, IntPtr previousValue, IntPtr returnSize);

    [DllImport("kernel32.dll")]
    static extern void DeleteProcThreadAttributeList(IntPtr list);

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern bool CreateProcessW(string application, StringBuilder commandLine, IntPtr processAttributes,
        IntPtr threadAttributes, bool inheritHandles, uint creationFlags, IntPtr environment,
        string currentDirectory, ref STARTUPINFOEX startupInfo, out PROCESS_INFORMATION processInformation);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern uint WaitForSingleObject(IntPtr handle, uint milliseconds);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GetExitCodeProcess(IntPtr process, out uint exitCode);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool CloseHandle(IntPtr handle);

    // Returns the SID string of the named AppContainer, creating the profile if needed.
    public static string EnsureProfile(string name)
    {
        IntPtr sid;
        int hr = CreateAppContainerProfile(name, name, "GR-00 clean-room boundary", IntPtr.Zero, 0, out sid);
        if (hr == HRESULT_ALREADY_EXISTS)
        {
            hr = DeriveAppContainerSidFromAppContainerName(name, out sid);
        }
        if (hr != S_OK)
        {
            throw new InvalidOperationException("AppContainer profile failed, HRESULT 0x" + hr.ToString("X8"));
        }
        IntPtr str;
        if (!ConvertSidToStringSidW(sid, out str))
        {
            throw new InvalidOperationException("ConvertSidToStringSid failed: " + Marshal.GetLastWin32Error());
        }
        string text = Marshal.PtrToStringUni(str);
        LocalFree(str);
        return text;
    }

    // Runs a command line under the named AppContainer with no capabilities. Returns the exit code.
    public static int Run(string name, string commandLine, string workingDirectory, uint timeoutMs)
    {
        return Run(name, commandLine, workingDirectory, timeoutMs, null);
    }

    // environment: NAME=value entries. When given, only these variables reach the child.
    public static int Run(string name, string commandLine, string workingDirectory, uint timeoutMs, string[] environment)
    {
        IntPtr envBlock = IntPtr.Zero;
        uint envFlags = 0;
        if (environment != null)
        {
            StringBuilder block = new StringBuilder();
            foreach (string entry in environment) { block.Append(entry); block.Append('\0'); }
            block.Append('\0');
            byte[] bytes = Encoding.Unicode.GetBytes(block.ToString());
            envBlock = Marshal.AllocHGlobal(bytes.Length);
            Marshal.Copy(bytes, 0, envBlock, bytes.Length);
            envFlags = 0x00000400; // CREATE_UNICODE_ENVIRONMENT
        }
        IntPtr sid;
        int hr = DeriveAppContainerSidFromAppContainerName(name, out sid);
        if (hr != S_OK)
        {
            throw new InvalidOperationException("derive SID failed, HRESULT 0x" + hr.ToString("X8"));
        }

        SECURITY_CAPABILITIES caps = new SECURITY_CAPABILITIES();
        caps.AppContainerSid = sid;
        caps.Capabilities = IntPtr.Zero;
        caps.CapabilityCount = 0;
        caps.Reserved = 0;
        IntPtr capsPtr = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(SECURITY_CAPABILITIES)));
        Marshal.StructureToPtr(caps, capsPtr, false);

        IntPtr attrSize = IntPtr.Zero;
        InitializeProcThreadAttributeList(IntPtr.Zero, 1, 0, ref attrSize);
        IntPtr attrList = Marshal.AllocHGlobal(attrSize);
        if (!InitializeProcThreadAttributeList(attrList, 1, 0, ref attrSize))
        {
            throw new InvalidOperationException("InitializeProcThreadAttributeList failed: " + Marshal.GetLastWin32Error());
        }
        if (!UpdateProcThreadAttribute(attrList, 0, (IntPtr)PROC_THREAD_ATTRIBUTE_SECURITY_CAPABILITIES,
            capsPtr, (IntPtr)Marshal.SizeOf(typeof(SECURITY_CAPABILITIES)), IntPtr.Zero, IntPtr.Zero))
        {
            throw new InvalidOperationException("UpdateProcThreadAttribute failed: " + Marshal.GetLastWin32Error());
        }

        STARTUPINFOEX si = new STARTUPINFOEX();
        si.StartupInfo.cb = (uint)Marshal.SizeOf(typeof(STARTUPINFOEX));
        si.lpAttributeList = attrList;
        PROCESS_INFORMATION pi;
        bool ok = CreateProcessW(null, new StringBuilder(commandLine), IntPtr.Zero, IntPtr.Zero, false,
            EXTENDED_STARTUPINFO_PRESENT | CREATE_NO_WINDOW | envFlags, envBlock, workingDirectory, ref si, out pi);
        if (envBlock != IntPtr.Zero) Marshal.FreeHGlobal(envBlock);
        if (!ok)
        {
            throw new InvalidOperationException("CreateProcessW failed: " + Marshal.GetLastWin32Error());
        }
        WaitForSingleObject(pi.hProcess, timeoutMs == 0 ? INFINITE : timeoutMs);
        uint code;
        GetExitCodeProcess(pi.hProcess, out code);
        CloseHandle(pi.hThread);
        CloseHandle(pi.hProcess);
        DeleteProcThreadAttributeList(attrList);
        Marshal.FreeHGlobal(attrList);
        Marshal.FreeHGlobal(capsPtr);
        return (int)code;
    }
}
