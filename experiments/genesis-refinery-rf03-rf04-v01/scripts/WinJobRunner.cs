using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

public sealed class BoundedProcessResult
{
    public int ProcessId { get; set; }
    public uint ExitCode { get; set; }
    public bool TimedOut { get; set; }
    public bool ResourceLimitReached { get; set; }
    public ulong PeakJobCommitBytes { get; set; }
    public ulong PeakProcessGroupPrivateBytes { get; set; }
    public ulong PeakProcessGroupWorkingSetBytes { get; set; }
    public uint ProcessMemorySampleCount { get; set; }
    public uint ConfiguredLimitFlags { get; set; }
    public ulong ConfiguredJobCommitLimitBytes { get; set; }
    public ulong ConfiguredProcessCommitLimitBytes { get; set; }
    public bool LimitConfigurationReadbackMatches { get; set; }
    public ulong PeakDiskGrowthBytes { get; set; }
    public ulong DiagnosticBytes { get; set; }
    public long ElapsedMilliseconds { get; set; }
}

public static class WinJobRunner
{
    private const uint CreateSuspended = 0x00000004;
    private const uint StartfUseStdHandles = 0x00000100;
    private const uint JobObjectExtendedLimitInformation = 9;
    private const uint JobObjectBasicProcessIdList = 3;
    private const uint JobObjectLimitJobMemory = 0x00000200;
    private const uint JobObjectLimitKillOnJobClose = 0x00002000;
    private const uint WaitObject0 = 0;
    private const uint WaitTimeout = 258;
    private const uint Infinite = 0xffffffff;
    private const int StdInputHandle = -10;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct StartupInfo
    {
        public uint cb;
        public string lpReserved;
        public string lpDesktop;
        public string lpTitle;
        public uint dwX;
        public uint dwY;
        public uint dwXSize;
        public uint dwYSize;
        public uint dwXCountChars;
        public uint dwYCountChars;
        public uint dwFillAttribute;
        public uint dwFlags;
        public ushort wShowWindow;
        public ushort cbReserved2;
        public IntPtr lpReserved2;
        public IntPtr hStdInput;
        public IntPtr hStdOutput;
        public IntPtr hStdError;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct ProcessInformation
    {
        public IntPtr hProcess;
        public IntPtr hThread;
        public uint dwProcessId;
        public uint dwThreadId;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct SecurityAttributes
    {
        public int nLength;
        public IntPtr lpSecurityDescriptor;
        [MarshalAs(UnmanagedType.Bool)] public bool bInheritHandle;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct IoCounters
    {
        public ulong ReadOperationCount;
        public ulong WriteOperationCount;
        public ulong OtherOperationCount;
        public ulong ReadTransferCount;
        public ulong WriteTransferCount;
        public ulong OtherTransferCount;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct BasicLimitInformation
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
    private struct ExtendedLimitInformation
    {
        public BasicLimitInformation BasicLimitInformation;
        public IoCounters IoInfo;
        public UIntPtr ProcessMemoryLimit;
        public UIntPtr JobMemoryLimit;
        public UIntPtr PeakProcessMemoryUsed;
        public UIntPtr PeakJobMemoryUsed;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CreateJobObjectW(IntPtr attributes, string name);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetInformationJobObject(IntPtr job, uint infoClass, ref ExtendedLimitInformation info, uint length);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool QueryInformationJobObject(IntPtr job, uint infoClass, ref ExtendedLimitInformation info, uint length, IntPtr returnedLength);
    [DllImport("kernel32.dll", EntryPoint = "QueryInformationJobObject", SetLastError = true)]
    private static extern bool QueryInformationJobObjectBuffer(IntPtr job, uint infoClass, IntPtr info, uint length, IntPtr returnedLength);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool TerminateJobObject(IntPtr job, uint exitCode);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool TerminateProcess(IntPtr process, uint exitCode);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CreateFileW(string name, uint access, uint share, ref SecurityAttributes attributes, uint creation, uint flags, IntPtr template);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CreateProcessW(string application, StringBuilder commandLine, IntPtr processAttributes, IntPtr threadAttributes, bool inheritHandles, uint flags, IntPtr environment, string currentDirectory, ref StartupInfo startup, out ProcessInformation process);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint ResumeThread(IntPtr thread);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint WaitForSingleObject(IntPtr handle, uint milliseconds);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetExitCodeProcess(IntPtr process, out uint exitCode);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetFileSizeEx(IntPtr file, out long size);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool GetDiskFreeSpaceExW(string directory, out ulong available, out ulong total, out ulong totalFree);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr handle);
    [DllImport("kernel32.dll")]
    private static extern IntPtr GetStdHandle(int handle);

    public static BoundedProcessResult Run(string executable, string[] arguments, string workingDirectory,
        string stdoutPath, string stderrPath, string watchedVolumeRoot, ulong initialFreeBytes, ulong commitLimitBytes,
        ulong diskGrowthLimitBytes, ulong diagnosticLimitBytes, int timeoutSeconds)
    {
        if (timeoutSeconds < 1 || timeoutSeconds > 5400) throw new ArgumentOutOfRangeException("timeoutSeconds");
        Directory.CreateDirectory(workingDirectory);
        string command = Quote(executable) + " " + String.Join(" ", Array.ConvertAll(arguments, Quote));
        IntPtr job = IntPtr.Zero, stdout = IntPtr.Zero, stderr = IntPtr.Zero;
        ProcessInformation process = new ProcessInformation();
        bool created = false, assigned = false, resumed = false;
        var timer = Stopwatch.StartNew();
        ulong baselineFree = 0, peakDiskGrowth = 0, peakCommit = 0, diagnosticBytes = 0;
        ulong peakPrivateBytes = 0, peakWorkingSetBytes = 0;
        uint processMemorySamples = 0;
        var result = new BoundedProcessResult();
        try
        {
            ulong currentFree, totalBytes, totalFreeBytes;
            if (!GetDiskFreeSpaceExW(watchedVolumeRoot, out currentFree, out totalBytes, out totalFreeBytes)) ThrowLast("GetDiskFreeSpaceEx");
            if (totalBytes == 0 || totalFreeBytes > totalBytes) throw new InvalidOperationException("Invalid watched-volume capacity.");
            baselineFree = initialFreeBytes == 0 ? currentFree : initialFreeBytes;
            var security = new SecurityAttributes { nLength = Marshal.SizeOf(typeof(SecurityAttributes)), bInheritHandle = true };
            stdout = CreateFileW(stdoutPath, 0x40000000, 1, ref security, 1, 0x80, IntPtr.Zero);
            if (stdout == new IntPtr(-1)) ThrowLast("CreateFile stdout");
            stderr = CreateFileW(stderrPath, 0x40000000, 1, ref security, 1, 0x80, IntPtr.Zero);
            if (stderr == new IntPtr(-1)) ThrowLast("CreateFile stderr");

            job = CreateJobObjectW(IntPtr.Zero, null);
            if (job == IntPtr.Zero) ThrowLast("CreateJobObject");
            var limits = new ExtendedLimitInformation();
            limits.BasicLimitInformation.LimitFlags = JobObjectLimitJobMemory | JobObjectLimitKillOnJobClose;
            limits.JobMemoryLimit = new UIntPtr(commitLimitBytes);
            uint size = (uint)Marshal.SizeOf(typeof(ExtendedLimitInformation));
            if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, ref limits, size)) ThrowLast("SetInformationJobObject");
            var configured = new ExtendedLimitInformation();
            if (!QueryInformationJobObject(job, JobObjectExtendedLimitInformation, ref configured, size, IntPtr.Zero))
                ThrowLast("QueryInformationJobObject after setting limits");
            result.ConfiguredLimitFlags = configured.BasicLimitInformation.LimitFlags;
            result.ConfiguredJobCommitLimitBytes = configured.JobMemoryLimit.ToUInt64();
            result.ConfiguredProcessCommitLimitBytes = configured.ProcessMemoryLimit.ToUInt64();
            result.LimitConfigurationReadbackMatches =
                result.ConfiguredLimitFlags == limits.BasicLimitInformation.LimitFlags &&
                result.ConfiguredJobCommitLimitBytes == commitLimitBytes;
            if (!result.LimitConfigurationReadbackMatches)
                throw new InvalidOperationException("Windows did not retain the requested Job Object commit limit.");

            var startup = new StartupInfo {
                cb = (uint)Marshal.SizeOf(typeof(StartupInfo)),
                dwFlags = StartfUseStdHandles,
                hStdInput = GetStdHandle(StdInputHandle),
                hStdOutput = stdout,
                hStdError = stderr
            };
            if (!CreateProcessW(executable, new StringBuilder(command), IntPtr.Zero, IntPtr.Zero, true,
                CreateSuspended, IntPtr.Zero, workingDirectory, ref startup, out process)) ThrowLast("CreateProcess");
            created = true;
            result.ProcessId = (int)process.dwProcessId;
            CloseHandle(stdout); stdout = IntPtr.Zero;
            CloseHandle(stderr); stderr = IntPtr.Zero;
            if (!AssignProcessToJobObject(job, process.hProcess)) ThrowLast("AssignProcessToJobObject");
            assigned = true;
            if (ResumeThread(process.hThread) == 0xffffffff) ThrowLast("ResumeThread");
            resumed = true;

            bool done = false;
            while (!done)
            {
                uint wait = WaitForSingleObject(process.hProcess, 250);
                if (wait == WaitObject0) done = true;
                else if (wait != WaitTimeout) ThrowLast("WaitForSingleObject");
                QueryPeak(job, ref peakCommit);
                QueryProcessMemory(job, ref peakPrivateBytes, ref peakWorkingSetBytes, ref processMemorySamples);
                diagnosticBytes = FileSize(stdoutPath) + FileSize(stderrPath);
                ulong free, volumeBytes, volumeFreeBytes;
                if (!GetDiskFreeSpaceExW(watchedVolumeRoot, out free, out volumeBytes, out volumeFreeBytes)) ThrowLast("GetDiskFreeSpaceEx");
                if (volumeBytes == 0 || volumeFreeBytes > volumeBytes) throw new InvalidOperationException("Invalid watched-volume capacity.");
                ulong growth = free < baselineFree ? baselineFree - free : 0;
                if (growth > peakDiskGrowth) peakDiskGrowth = growth;

                if (diagnosticBytes > diagnosticLimitBytes || growth > diskGrowthLimitBytes || peakCommit > commitLimitBytes)
                {
                    result.ResourceLimitReached = true;
                    TerminateJobObject(job, 1223);
                    WaitForSingleObject(process.hProcess, Infinite);
                    done = true;
                }
                else if (!done && timer.Elapsed.TotalSeconds >= timeoutSeconds)
                {
                    result.TimedOut = true;
                    TerminateJobObject(job, 1460);
                    WaitForSingleObject(process.hProcess, Infinite);
                    done = true;
                }
            }
            uint exitCode;
            if (!GetExitCodeProcess(process.hProcess, out exitCode)) ThrowLast("GetExitCodeProcess");
            result.ExitCode = exitCode;
            QueryPeak(job, ref peakCommit);
            QueryProcessMemory(job, ref peakPrivateBytes, ref peakWorkingSetBytes, ref processMemorySamples);
            if (peakCommit >= commitLimitBytes || result.ExitCode == 1455) result.ResourceLimitReached = true;
            diagnosticBytes = FileSize(stdoutPath) + FileSize(stderrPath);
            result.PeakJobCommitBytes = peakCommit;
            result.PeakProcessGroupPrivateBytes = peakPrivateBytes;
            result.PeakProcessGroupWorkingSetBytes = peakWorkingSetBytes;
            result.ProcessMemorySampleCount = processMemorySamples;
            result.PeakDiskGrowthBytes = peakDiskGrowth;
            result.DiagnosticBytes = diagnosticBytes;
            result.ElapsedMilliseconds = timer.ElapsedMilliseconds;
            return result;
        }
        catch
        {
            if (created)
            {
                if (assigned && job != IntPtr.Zero) TerminateJobObject(job, 1);
                else TerminateProcess(process.hProcess, 1);
            }
            throw;
        }
        finally
        {
            if (created && !resumed)
            {
                if (assigned && job != IntPtr.Zero) TerminateJobObject(job, 1);
                else TerminateProcess(process.hProcess, 1);
            }
            if (process.hThread != IntPtr.Zero) CloseHandle(process.hThread);
            if (process.hProcess != IntPtr.Zero) CloseHandle(process.hProcess);
            if (stdout != IntPtr.Zero) CloseHandle(stdout);
            if (stderr != IntPtr.Zero) CloseHandle(stderr);
            if (job != IntPtr.Zero) CloseHandle(job);
        }
    }

    private static void QueryPeak(IntPtr job, ref ulong peak)
    {
        var value = new ExtendedLimitInformation();
        if (!QueryInformationJobObject(job, JobObjectExtendedLimitInformation, ref value,
            (uint)Marshal.SizeOf(typeof(ExtendedLimitInformation)), IntPtr.Zero)) ThrowLast("QueryInformationJobObject");
        ulong observed = value.PeakJobMemoryUsed.ToUInt64();
        if (observed > peak) peak = observed;
    }

    private static void QueryProcessMemory(IntPtr job, ref ulong peakPrivate, ref ulong peakWorking, ref uint samples)
    {
        const int maxProcesses = 256;
        int headerBytes = 2 * sizeof(uint);
        int bufferBytes = headerBytes + maxProcesses * IntPtr.Size;
        IntPtr buffer = Marshal.AllocHGlobal(bufferBytes);
        try
        {
            if (!QueryInformationJobObjectBuffer(job, JobObjectBasicProcessIdList, buffer,
                (uint)bufferBytes, IntPtr.Zero)) return;
            int count = Marshal.ReadInt32(buffer, sizeof(uint));
            ulong privateBytes = 0, workingBytes = 0;
            bool captured = false;
            for (int i = 0; i < count && i < maxProcesses; i++)
            {
                long rawId = Marshal.ReadIntPtr(buffer, headerBytes + i * IntPtr.Size).ToInt64();
                if (rawId <= 0 || rawId > Int32.MaxValue) continue;
                try
                {
                    using (Process process = Process.GetProcessById((int)rawId))
                    {
                        privateBytes += (ulong)Math.Max(0, process.PrivateMemorySize64);
                        workingBytes += (ulong)Math.Max(0, process.WorkingSet64);
                        captured = true;
                    }
                }
                catch { }
            }
            if (!captured) return;
            if (privateBytes > peakPrivate) peakPrivate = privateBytes;
            if (workingBytes > peakWorking) peakWorking = workingBytes;
            samples++;
        }
        finally { Marshal.FreeHGlobal(buffer); }
    }

    private static ulong FileSize(string path)
    {
        var info = new FileInfo(path);
        return info.Exists ? (ulong)info.Length : 0;
    }

    private static string Quote(string value)
    {
        var b = new StringBuilder("\"");
        int slashes = 0;
        foreach (char c in value)
        {
            if (c == '\\') { slashes++; continue; }
            if (c == '"') { b.Append('\\', slashes * 2 + 1).Append('"'); slashes = 0; continue; }
            if (slashes != 0) { b.Append('\\', slashes); slashes = 0; }
            b.Append(c);
        }
        if (slashes != 0) b.Append('\\', slashes * 2);
        return b.Append('"').ToString();
    }

    private static void ThrowLast(string operation)
    {
        throw new Win32Exception(Marshal.GetLastWin32Error(), operation);
    }
}
