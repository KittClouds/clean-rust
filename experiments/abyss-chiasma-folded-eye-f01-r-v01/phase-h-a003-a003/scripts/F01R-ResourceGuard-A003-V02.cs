using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.ComponentModel;
using System.Text;
using System.Security.Cryptography;

public sealed class Bci02Journal : IDisposable {
  readonly FileStream stream;
  long sequence;
  string previous = new string('0', 64);
  static readonly Encoding Utf8 = new UTF8Encoding(false, true);
  public Bci02Journal(string path) {
    stream = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.Read, 4096, FileOptions.WriteThrough);
  }
  static string Esc(string s) {
    var sb = new StringBuilder(s.Length + 8);
    sb.Append('"');
    foreach (char c in s) {
      if (c == '"') sb.Append("\\\"");
      else if (c == '\\') sb.Append("\\\\");
      else if (c == '\n') sb.Append("\\n");
      else if (c == '\r') sb.Append("\\r");
      else sb.Append(c);
    }
    sb.Append('"');
    return sb.ToString();
  }
  static string ShaHex(byte[] data) {
    using (var sha = SHA256.Create()) {
      byte[] h = sha.ComputeHash(data);
      var sb = new StringBuilder(64);
      foreach (byte b in h) sb.Append(b.ToString("x2"));
      return sb.ToString();
    }
  }
  public void Write(string kind, string payloadJson) {
    long next = sequence + 1;
    string digest = ShaHex(Utf8.GetBytes(next + "\n" + previous + "\n" + kind + "\n" + payloadJson));
    string line = "{\"sequence\":" + next + ",\"previous_sha256\":" + Esc(previous) + ",\"kind\":" + Esc(kind) + ",\"payload_json\":" + Esc(payloadJson) + ",\"sha256\":" + Esc(digest) + "}\n";
    byte[] bytes = Utf8.GetBytes(line);
    stream.Write(bytes, 0, bytes.Length);
    stream.Flush(true);
    sequence = next;
    previous = digest;
  }
  public void Dispose() { stream.Dispose(); }
}

public sealed class Bci02ExecResult {
  public int ExitCode { get; set; }
  public string Guard { get; set; }
  public double CpuSeconds { get; set; }
  public double WallSeconds { get; set; }
  public ulong PeakWorkingSet { get; set; }
  public int PeakThreads { get; set; }
  public uint JobTotalProcesses { get; set; }
  public double MaxBackgroundCpuPercent { get; set; }
  public int HostCpuSamples { get; set; }
}

public static class Bci02Guard {
  [StructLayout(LayoutKind.Sequential)] struct Security { public uint Length; public IntPtr Descriptor; [MarshalAs(UnmanagedType.Bool)] public bool Inherit; }
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct Startup {
    public uint Size; public string Reserved, Desktop, Title; public uint X, Y, XSize, YSize, XChars, YChars, Fill, Flags;
    public ushort Show, ReservedSize; public IntPtr ReservedPtr, Input, Output, Error;
  }
  [StructLayout(LayoutKind.Sequential)] struct ProcessInfo { public IntPtr Process, Thread; public uint Pid, Tid; }
  [StructLayout(LayoutKind.Sequential)] struct BasicLimit {
    public long ProcessTime, JobTime; public uint Flags; public UIntPtr MinWs, MaxWs; public uint Active;
    public UIntPtr Affinity; public uint Priority, Scheduling;
  }
  [StructLayout(LayoutKind.Sequential)] struct Io { public ulong A, B, C, D, E, F; }
  [StructLayout(LayoutKind.Sequential)] struct ExtendedLimit { public BasicLimit Basic; public Io Io; public UIntPtr ProcessMemory, JobMemory, PeakProcess, PeakJob; }
  [StructLayout(LayoutKind.Sequential)] struct Accounting { public long User, Kernel, PeriodUser, PeriodKernel; public uint Faults, Total, Active, Terminated; }
  [StructLayout(LayoutKind.Sequential)] struct MemoryStatus {
    public uint Length, Load; public ulong TotalPhys, AvailPhys, TotalPage, AvailPage, TotalVirtual, AvailVirtual, AvailExtended;
  }
  [StructLayout(LayoutKind.Sequential)] struct FileTime { public uint Low, High; public ulong Value { get { return ((ulong)High << 32) | Low; } } }
  [StructLayout(LayoutKind.Sequential)] struct MemoryCounters {
    public uint Size, Faults; public UIntPtr PeakWs, Ws, PeakPaged, Paged, PeakNonPaged, NonPaged, Pagefile, PeakPagefile, Private;
  }
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetSystemTimes(out FileTime idle, out FileTime kernel, out FileTime user);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateJobObjectW(IntPtr a, string name);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetInformationJobObject(IntPtr job, int cls, IntPtr info, uint len);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool QueryInformationJobObject(IntPtr job, int cls, IntPtr info, uint len, out uint ret);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool TerminateJobObject(IntPtr job, uint code);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool TerminateProcess(IntPtr process, uint code);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool CloseHandle(IntPtr handle);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetProcessAffinityMask(IntPtr process, UIntPtr mask);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetProcessAffinityMask(IntPtr process, out UIntPtr mask, out UIntPtr system);
  [DllImport("kernel32.dll", SetLastError = true)] static extern uint ResumeThread(IntPtr thread);
  [DllImport("kernel32.dll", SetLastError = true)] static extern uint WaitForSingleObject(IntPtr handle, uint ms);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetExitCodeProcess(IntPtr process, out uint code);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetProcessTimes(IntPtr p, out long create, out long exit, out long kernel, out long user);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool GlobalMemoryStatusEx(ref MemoryStatus status);
  [DllImport("psapi.dll", SetLastError = true)] static extern bool GetProcessMemoryInfo(IntPtr p, ref MemoryCounters counters, uint size);
  [DllImport("kernel32.dll")] public static extern ushort GetActiveProcessorGroupCount();
  [DllImport("kernel32.dll")] public static extern uint GetActiveProcessorCount(ushort group);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateFileW(string name, uint access, uint share, ref Security sec, uint creation, uint flags, IntPtr template);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CreateProcessW(string app, StringBuilder cmd, IntPtr pa, IntPtr ta, bool inherit, uint flags, IntPtr env, string cwd, ref Startup si, out ProcessInfo pi);

  static void Check(bool ok, string op) { if (!ok) throw new Win32Exception(Marshal.GetLastWin32Error(), op); }
  static void Close(IntPtr p) { if (p != IntPtr.Zero && p != new IntPtr(-1)) CloseHandle(p); }
  public static ulong AvailableMemory() {
    var m = new MemoryStatus(); m.Length = (uint)Marshal.SizeOf(typeof(MemoryStatus)); Check(GlobalMemoryStatusEx(ref m), "GlobalMemoryStatusEx"); return m.AvailPhys;
  }
  static string Quote(string value) {
    var b = new StringBuilder(); b.Append('"'); int slashes = 0;
    foreach (char c in value) {
      if (c == '\\') { slashes++; continue; }
      if (c == '"') { b.Append('\\', 2 * slashes + 1); b.Append('"'); slashes = 0; continue; }
      b.Append('\\', slashes); slashes = 0; b.Append(c);
    }
    b.Append('\\', 2 * slashes); b.Append('"'); return b.ToString();
  }
  static Accounting ReadJob(IntPtr job) {
    int size = Marshal.SizeOf(typeof(Accounting)); IntPtr p = Marshal.AllocHGlobal(size);
    try { uint n; Check(QueryInformationJobObject(job, 1, p, (uint)size, out n), "Query job accounting"); return (Accounting)Marshal.PtrToStructure(p, typeof(Accounting)); }
    finally { Marshal.FreeHGlobal(p); }
  }
  static ulong WorkingSet(IntPtr p) {
    var m = new MemoryCounters(); m.Size = (uint)Marshal.SizeOf(typeof(MemoryCounters));
    Check(GetProcessMemoryInfo(p, ref m, m.Size), "GetProcessMemoryInfo"); return m.Ws.ToUInt64();
  }
  static double Cpu(IntPtr p) {
    long c, e, k, u; Check(GetProcessTimes(p, out c, out e, out k, out u), "GetProcessTimes"); return (k + u) / 10000000.0;
  }

  public static Bci02ExecResult Run(
    Bci02Journal journal, string executable, string[] args, string cwd,
    string stdout, string stderr, double cpuLimit, double wallLimit,
    ulong ramFloor, ulong memoryLimit, uint maxActiveProcesses, int maxThreadsGuard,
    string terminateOnMarkerFile, bool requireQuietHost
  ) {
    if (IntPtr.Size != 8 || GetActiveProcessorGroupCount() != 1 || GetActiveProcessorCount(0xffff) < 2)
      throw new InvalidOperationException("Single 64-bit processor group with at least two processors required");
    long startTicks = Stopwatch.GetTimestamp();
    FileTime quietIdle, quietKernel, quietUser;
    Check(GetSystemTimes(out quietIdle, out quietKernel, out quietUser), "Initial host CPU sample");
    long quietTicks = startTicks; double quietOwnedCpu = 0.0;
    IntPtr job = IntPtr.Zero, input = IntPtr.Zero, output = IntPtr.Zero, error = IntPtr.Zero;
    ProcessInfo pi = new ProcessInfo(); bool created = false, assigned = false;
    var result = new Bci02ExecResult { ExitCode = -1, Guard = null };
    using (var supervisor = Process.GetCurrentProcess()) {
      double supervisorStart = supervisor.TotalProcessorTime.TotalSeconds;
      try {
        job = CreateJobObjectW(IntPtr.Zero, null);
        if (job == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error(), "Create job");
        var limits = new ExtendedLimit();
        limits.Basic.JobTime = checked((long)(cpuLimit * 10000000.0));
        limits.Basic.Flags = 0x4 | 0x8 | 0x100 | 0x200 | 0x2000;
        limits.Basic.Active = maxActiveProcesses;
        limits.ProcessMemory = new UIntPtr(memoryLimit);
        limits.JobMemory = new UIntPtr(memoryLimit);
        int size = Marshal.SizeOf(typeof(ExtendedLimit)); IntPtr p = Marshal.AllocHGlobal(size);
        try { Marshal.StructureToPtr(limits, p, false); Check(SetInformationJobObject(job, 9, p, (uint)size), "Set job limits"); }
        finally { Marshal.FreeHGlobal(p); }

        var sec = new Security { Length = (uint)Marshal.SizeOf(typeof(Security)), Inherit = true };
        input = CreateFileW("NUL", 0x80000000, 3, ref sec, 3, 0x80, IntPtr.Zero);
        output = CreateFileW(stdout, 0x40000000, 1, ref sec, 2, 0x80, IntPtr.Zero);
        error = CreateFileW(stderr, 0x40000000, 1, ref sec, 2, 0x80, IntPtr.Zero);
        if (input == new IntPtr(-1) || output == new IntPtr(-1) || error == new IntPtr(-1))
          throw new Win32Exception(Marshal.GetLastWin32Error(), "Open child streams");

        var si = new Startup { Size = (uint)Marshal.SizeOf(typeof(Startup)), Flags = 0x100, Input = input, Output = output, Error = error };
        var cmd = new StringBuilder(Quote(executable));
        if (args != null) { foreach (string arg in args) cmd.Append(' ').Append(Quote(arg)); }
        Check(CreateProcessW(executable, cmd, IntPtr.Zero, IntPtr.Zero, true, 0x4 | 0x8, IntPtr.Zero, cwd, ref si, out pi), "Create suspended process");
        created = true;
        Check(AssignProcessToJobObject(job, pi.Process), "Assign job"); assigned = true;

        UIntPtr available, system;
        Check(GetProcessAffinityMask(pi.Process, out available, out system), "Read initial affinity");
        ulong selected = 0, mask = available.ToUInt64(); int count = 0;
        for (int bit = 0; bit < 64 && count < 1; bit++) { ulong b = 1UL << bit; if ((mask & b) != 0) { selected |= b; count++; } }
        if (count != 1) throw new InvalidOperationException("One logical processor unavailable");
        Check(SetProcessAffinityMask(pi.Process, new UIntPtr(selected)), "Set affinity");
        UIntPtr effective, systemAfter;
        Check(GetProcessAffinityMask(pi.Process, out effective, out systemAfter), "Verify affinity");
        if (effective.ToUInt64() != selected) throw new InvalidOperationException("Affinity readback mismatch");

        journal.Write("process_admitted", "{\"pid\":" + pi.Pid + ",\"affinity_mask\":\"" + effective.ToUInt64().ToString("X") + "\",\"max_active_processes\":" + maxActiveProcesses + ",\"max_threads_guard\":" + maxThreadsGuard + ",\"require_quiet_host\":" + (requireQuietHost ? "true" : "false") + "}");
        if (ResumeThread(pi.Thread) == 0xffffffff) throw new Win32Exception(Marshal.GetLastWin32Error(), "Resume thread");

        while (WaitForSingleObject(pi.Process, 0) == 0x102) {
          try {
            double wall = (Stopwatch.GetTimestamp() - startTicks) / (double)Stopwatch.Frequency;
            supervisor.Refresh();
            double supCpu = supervisor.TotalProcessorTime.TotalSeconds - supervisorStart;
            var acc = ReadJob(job);
            double jobCpu = (acc.User + acc.Kernel) / 10000000.0;
            ulong rss = WorkingSet(pi.Process), avail = AvailableMemory();
            int threads = 0;
            try { using (var proc = Process.GetProcessById((int)pi.Pid)) { threads = proc.Threads.Count; } } catch {}
            UIntPtr cur, sys; Check(GetProcessAffinityMask(pi.Process, out cur, out sys), "Monitor affinity");
            result.PeakWorkingSet = Math.Max(result.PeakWorkingSet, rss);
            result.PeakThreads = Math.Max(result.PeakThreads, threads);

            string guard = null;
            long quietNow = Stopwatch.GetTimestamp();
            double quietElapsed = (quietNow - quietTicks) / (double)Stopwatch.Frequency;
            if (quietElapsed >= 0.5) {
              FileTime idleNow, kernelNow, userNow;
              Check(GetSystemTimes(out idleNow, out kernelNow, out userNow), "Host CPU sample");
              ulong idleDelta = idleNow.Value - quietIdle.Value;
              ulong totalDelta = (kernelNow.Value - quietKernel.Value) + (userNow.Value - quietUser.Value);
              double busyPct = totalDelta == 0 ? 0.0 : 100.0 * (totalDelta - idleDelta) / totalDelta;
              double ownedCpu = jobCpu + supCpu;
              double ownedPct = 100.0 * Math.Max(0.0, ownedCpu - quietOwnedCpu) / (quietElapsed * Math.Max(1u, GetActiveProcessorCount(0xffff)));
              double backgroundPct = Math.Max(0.0, busyPct - ownedPct);
              result.MaxBackgroundCpuPercent = Math.Max(result.MaxBackgroundCpuPercent, backgroundPct);
              result.HostCpuSamples++;
              journal.Write("host_cpu_sample", "{\"total_busy_percent\":" + busyPct.ToString("F2") + ",\"owned_percent\":" + ownedPct.ToString("F2") + ",\"background_percent\":" + backgroundPct.ToString("F2") + ",\"limit_percent\":15.0}");
              quietIdle = idleNow; quietKernel = kernelNow; quietUser = userNow; quietTicks = quietNow; quietOwnedCpu = ownedCpu;
              if (requireQuietHost && backgroundPct > 15.0) guard = "HOST_BACKGROUND_CPU";
            }
            if (cur.ToUInt64() != selected) guard = "AFFINITY_CHANGED";
            else if (acc.Active > maxActiveProcesses) guard = "ADDITIONAL_PROCESS";
            else if (maxThreadsGuard > 0 && threads > maxThreadsGuard) guard = "THREAD_CAP_EXCEEDED";
            else if (rss > memoryLimit) guard = "RSS_LIMIT";
            else if (avail < ramFloor) guard = "HOST_RAM_FLOOR";
            else if (jobCpu + supCpu >= cpuLimit) guard = "CPU_LIMIT";
            else if (!string.IsNullOrEmpty(terminateOnMarkerFile) && File.Exists(terminateOnMarkerFile)) guard = "INTERRUPTION_AT_BOUNDARY";
            else if (wall >= wallLimit) guard = "WALL_LIMIT";

            if (guard != null) {
              result.Guard = guard;
              journal.Write("guard_decision", "{\"reason\":\"" + guard + "\",\"job_cpu\":" + jobCpu.ToString("F6") + ",\"wall\":" + wall.ToString("F6") + "}");
              TerminateJobObject(job, 0xE004);
              break;
            }
            WaitForSingleObject(pi.Process, 50);
          } catch {
            if (WaitForSingleObject(pi.Process, 250) == 0) break;
            throw;
          }
        }
        WaitForSingleObject(pi.Process, 5000);
        uint code; Check(GetExitCodeProcess(pi.Process, out code), "Get exit code");
        result.ExitCode = unchecked((int)code);
        var fin = ReadJob(job); supervisor.Refresh();
        double finalJobCpu = (fin.User + fin.Kernel) / 10000000.0;
        double finalChildCpu = Cpu(pi.Process);
        result.CpuSeconds = Math.Max(finalJobCpu, finalChildCpu) + (supervisor.TotalProcessorTime.TotalSeconds - supervisorStart);
        result.WallSeconds = (Stopwatch.GetTimestamp() - startTicks) / (double)Stopwatch.Frequency;
        result.JobTotalProcesses = fin.Total;
        journal.Write("process_exit", "{\"exit_code\":" + result.ExitCode + ",\"cpu_seconds\":" + result.CpuSeconds.ToString("F6") + ",\"wall_seconds\":" + result.WallSeconds.ToString("F6") + ",\"peak_rss_bytes\":" + result.PeakWorkingSet + ",\"peak_threads\":" + result.PeakThreads + "}");
        return result;
      } finally {
        if (created && WaitForSingleObject(pi.Process, 0) != 0) {
          if (assigned) TerminateJobObject(job, 0xE005); else TerminateProcess(pi.Process, 0xE005);
          WaitForSingleObject(pi.Process, 5000);
        }
        Close(pi.Thread); Close(pi.Process); Close(input); Close(output); Close(error); Close(job);
      }
    }
  }
}
