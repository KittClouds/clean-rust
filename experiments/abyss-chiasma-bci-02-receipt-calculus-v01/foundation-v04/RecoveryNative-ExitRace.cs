using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.ComponentModel;
using System.Text;
using System.Text.Json;
using System.Security.Cryptography;
using System.Threading;

public sealed class RecoveryJournal : IDisposable {
  readonly FileStream stream;
  long sequence;
  string previous = new string('0',64);
  static readonly Encoding Utf8 = new UTF8Encoding(false,true);
  public RecoveryJournal(string path) {
    stream = new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.Read,4096,FileOptions.WriteThrough);
  }
  public void Write(string kind,string payload) {
    using(var doc=JsonDocument.Parse(payload)) {}
    long next=sequence+1;
    string digest=Convert.ToHexString(SHA256.HashData(Utf8.GetBytes(next+"\n"+previous+"\n"+kind+"\n"+payload))).ToLowerInvariant();
    byte[] bytes=Utf8.GetBytes(JsonSerializer.Serialize(new {sequence=next,previous_sha256=previous,kind,payload_json=payload,sha256=digest})+"\n");
    stream.Write(bytes,0,bytes.Length);
    stream.Flush(true);
    sequence=next; previous=digest;
  }
  public void Event(string kind,object payload) { Write(kind,JsonSerializer.Serialize(payload)); }
  public void Dispose() { stream.Dispose(); }
}

public sealed class RecoveryResult {
  public int ExitCode {get;set;}
  public string Guard {get;set;}
  public double CpuSeconds {get;set;}
  public double WallSeconds {get;set;}
  public ulong PeakWorkingSet {get;set;}
  public int PeakThreads {get;set;}
}

public static class RecoveryNative {
  [StructLayout(LayoutKind.Sequential)] struct Security {public uint Length;public IntPtr Descriptor;[MarshalAs(UnmanagedType.Bool)]public bool Inherit;}
  [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)] struct Startup {
    public uint Size;public string Reserved,Desktop,Title;public uint X,Y,XSize,YSize,XChars,YChars,Fill,Flags;
    public ushort Show,ReservedSize;public IntPtr ReservedPtr,Input,Output,Error;
  }
  [StructLayout(LayoutKind.Sequential)] struct ProcessInfo {public IntPtr Process,Thread;public uint Pid,Tid;}
  [StructLayout(LayoutKind.Sequential)] struct BasicLimit {
    public long ProcessTime,JobTime;public uint Flags;public UIntPtr MinWs,MaxWs;public uint Active;
    public UIntPtr Affinity;public uint Priority,Scheduling;
  }
  [StructLayout(LayoutKind.Sequential)] struct Io {public ulong A,B,C,D,E,F;}
  [StructLayout(LayoutKind.Sequential)] struct ExtendedLimit {public BasicLimit Basic;public Io Io;public UIntPtr ProcessMemory,JobMemory,PeakProcess,PeakJob;}
  [StructLayout(LayoutKind.Sequential)] struct Accounting {public long User,Kernel,PeriodUser,PeriodKernel;public uint Faults,Total,Active,Terminated;}
  [StructLayout(LayoutKind.Sequential)] struct MemoryStatus {
    public uint Length,Load;public ulong TotalPhys,AvailPhys,TotalPage,AvailPage,TotalVirtual,AvailVirtual,AvailExtended;
  }
  [StructLayout(LayoutKind.Sequential)] struct MemoryCounters {
    public uint Size,Faults;public UIntPtr PeakWs,Ws,PeakPaged,Paged,PeakNonPaged,NonPaged,Pagefile,PeakPagefile,Private;
  }
  [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern IntPtr CreateJobObjectW(IntPtr a,string name);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool SetInformationJobObject(IntPtr job,int cls,IntPtr info,uint len);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool QueryInformationJobObject(IntPtr job,int cls,IntPtr info,uint len,out uint ret);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool AssignProcessToJobObject(IntPtr job,IntPtr process);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool TerminateJobObject(IntPtr job,uint code);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool TerminateProcess(IntPtr process,uint code);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool CloseHandle(IntPtr handle);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool SetProcessAffinityMask(IntPtr process,UIntPtr mask);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool GetProcessAffinityMask(IntPtr process,out UIntPtr mask,out UIntPtr system);
  [DllImport("kernel32.dll",SetLastError=true)] static extern uint ResumeThread(IntPtr thread);
  [DllImport("kernel32.dll",SetLastError=true)] static extern uint WaitForSingleObject(IntPtr handle,uint ms);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool GetExitCodeProcess(IntPtr process,out uint code);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool GetProcessTimes(IntPtr p,out long create,out long exit,out long kernel,out long user);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool GlobalMemoryStatusEx(ref MemoryStatus status);
  [DllImport("psapi.dll",SetLastError=true)] static extern bool GetProcessMemoryInfo(IntPtr p,ref MemoryCounters counters,uint size);
  [DllImport("kernel32.dll")] public static extern ushort GetActiveProcessorGroupCount();
  [DllImport("kernel32.dll")] public static extern uint GetActiveProcessorCount(ushort group);
  [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern IntPtr CreateFileW(string name,uint access,uint share,ref Security sec,uint creation,uint flags,IntPtr template);
  [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern bool CreateProcessW(string app,StringBuilder cmd,IntPtr pa,IntPtr ta,bool inherit,uint flags,IntPtr env,string cwd,ref Startup si,out ProcessInfo pi);
  static void Check(bool ok,string operation) {if(!ok)throw new Win32Exception(Marshal.GetLastWin32Error(),operation);}
  static void Close(IntPtr p) {if(p!=IntPtr.Zero && p!=new IntPtr(-1))CloseHandle(p);}
  public static ulong AvailableMemory() {
    var m=new MemoryStatus();m.Length=(uint)Marshal.SizeOf<MemoryStatus>();Check(GlobalMemoryStatusEx(ref m),"GlobalMemoryStatusEx");return m.AvailPhys;
  }
  static string Quote(string value) {
    var b=new StringBuilder();b.Append('"');int slashes=0;
    foreach(char c in value){
      if(c=='\\'){slashes++;continue;}
      if(c=='"'){b.Append('\\',2*slashes+1);b.Append('"');slashes=0;continue;}
      b.Append('\\',slashes);slashes=0;b.Append(c);
    }
    b.Append('\\',2*slashes);b.Append('"');return b.ToString();
  }
  [DllImport("kernel32.dll",SetLastError=true)] static extern IntPtr OpenProcess(uint access,bool inherit,uint pid);
  [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern bool QueryFullProcessImageNameW(IntPtr process,uint flags,StringBuilder name,ref uint size);
  static object[] JobMembers(IntPtr job) {
    int bytes=8+64*IntPtr.Size;IntPtr p=Marshal.AllocHGlobal(bytes);
    try {
      uint returned;Check(QueryInformationJobObject(job,3,p,(uint)bytes,out returned),"Query job members");
      int count=Marshal.ReadInt32(p,4);if(count<0||count>64)throw new InvalidOperationException("Invalid job member count");
      var members=new object[count];
      for(int i=0;i<count;i++) {
        uint pid=unchecked((uint)Marshal.ReadIntPtr(p,8+i*IntPtr.Size).ToInt64());
        IntPtr handle=OpenProcess(0x1000,false,pid);string image=null;
        if(handle!=IntPtr.Zero)try{var b=new StringBuilder(32768);uint n=32768;if(QueryFullProcessImageNameW(handle,0,b,ref n))image=b.ToString();}finally{Close(handle);}
        members[i]=new {pid,image};
      }
      return members;
    } finally {Marshal.FreeHGlobal(p);}
  }
  static Accounting ReadJob(IntPtr job) {
    int size=Marshal.SizeOf<Accounting>();IntPtr p=Marshal.AllocHGlobal(size);
    try {uint n;Check(QueryInformationJobObject(job,1,p,(uint)size,out n),"Query job accounting");return Marshal.PtrToStructure<Accounting>(p);}
    finally {Marshal.FreeHGlobal(p);}
  }
  static ulong WorkingSet(IntPtr p) {
    var m=new MemoryCounters();m.Size=(uint)Marshal.SizeOf<MemoryCounters>();
    Check(GetProcessMemoryInfo(p,ref m,m.Size),"GetProcessMemoryInfo");return m.Ws.ToUInt64();
  }
  static double Cpu(IntPtr p) {
    long c,e,k,u;Check(GetProcessTimes(p,out c,out e,out k,out u),"GetProcessTimes");return (k+u)/10000000.0;
  }
  public static RecoveryResult Run(RecoveryJournal journal,string executable,string[] args,string cwd,
    string stdout,string stderr,double cpuLimit,double wallLimit,long startTicks,double supervisorStart,
    ulong ramFloor,ulong memoryLimit,double injectedGuardSeconds) {
    if(IntPtr.Size!=8 || GetActiveProcessorGroupCount()!=1 || GetActiveProcessorCount(0xffff)<2)
      throw new InvalidOperationException("Single 64-bit processor group with at least two processors required");
    IntPtr job=IntPtr.Zero, input=IntPtr.Zero, output=IntPtr.Zero, error=IntPtr.Zero;
    ProcessInfo pi=new ProcessInfo();bool created=false,assigned=false;
    var result=new RecoveryResult{ExitCode=-1,Guard=null};
    using(var supervisor=Process.GetCurrentProcess()) {
      try {
        job=CreateJobObjectW(IntPtr.Zero,null);
        if(job==IntPtr.Zero)throw new Win32Exception(Marshal.GetLastWin32Error(),"Create job");
        var limits=new ExtendedLimit();
        limits.Basic.JobTime=checked((long)((cpuLimit-2)*10000000));
        limits.Basic.Flags=0x4|0x8|0x100|0x200|0x2000;
        limits.Basic.Active=1;limits.ProcessMemory=new UIntPtr(memoryLimit);limits.JobMemory=new UIntPtr(memoryLimit);
        int size=Marshal.SizeOf<ExtendedLimit>();IntPtr p=Marshal.AllocHGlobal(size);
        try{Marshal.StructureToPtr(limits,p,false);Check(SetInformationJobObject(job,9,p,(uint)size),"Set job limits");}
        finally{Marshal.FreeHGlobal(p);}
        var sec=new Security{Length=(uint)Marshal.SizeOf<Security>(),Inherit=true};
        input=CreateFileW("NUL",0x80000000,3,ref sec,3,0x80,IntPtr.Zero);
        output=CreateFileW(stdout,0x40000000,1,ref sec,1,0x80,IntPtr.Zero);
        error=CreateFileW(stderr,0x40000000,1,ref sec,1,0x80,IntPtr.Zero);
        if(input==new IntPtr(-1)||output==new IntPtr(-1)||error==new IntPtr(-1))
          throw new Win32Exception(Marshal.GetLastWin32Error(),"Open child streams");
        var si=new Startup{Size=(uint)Marshal.SizeOf<Startup>(),Flags=0x100,Input=input,Output=output,Error=error};
        var cmd=new StringBuilder(Quote(executable));
        foreach(string arg in args)cmd.Append(' ').Append(Quote(arg));
        Check(CreateProcessW(executable,cmd,IntPtr.Zero,IntPtr.Zero,true,0x4|0x8,IntPtr.Zero,cwd,ref si,out pi),"Create suspended process");
        created=true;
        Check(AssignProcessToJobObject(job,pi.Process),"Assign job");assigned=true;
        UIntPtr available,system;
        Check(GetProcessAffinityMask(pi.Process,out available,out system),"Read initial affinity");
        ulong selected=0,mask=available.ToUInt64();int count=0;
        for(int bit=0;bit<64&&count<2;bit++){ulong b=1UL<<bit;if((mask&b)!=0){selected|=b;count++;}}
        if(count!=2)throw new InvalidOperationException("Two logical processors unavailable");
        Check(SetProcessAffinityMask(pi.Process,new UIntPtr(selected)),"Set affinity");
        UIntPtr effective,systemAfter;
        Check(GetProcessAffinityMask(pi.Process,out effective,out systemAfter),"Verify affinity");
        if(effective.ToUInt64()!=selected)throw new InvalidOperationException("Affinity readback mismatch");
        ulong initial=WorkingSet(pi.Process);
        journal.Event("process_suspended",new {pid=pi.Pid,affinity_mask=selected.ToString("X"),effective_mask=effective.ToUInt64().ToString("X"),initial_rss_bytes=initial,job_active_process_limit=1,memory_limit_bytes=memoryLimit});
        journal.Event("suspended_job_members",new {members=JobMembers(job)});
        journal.Event("resume_requested",new {pid=pi.Pid});
        if(ResumeThread(pi.Thread)==0xffffffff)throw new Win32Exception(Marshal.GetLastWin32Error(),"Resume thread");
        journal.Event("process_resumed",new {pid=pi.Pid});
        long resumed=Stopwatch.GetTimestamp();
        while(WaitForSingleObject(pi.Process,0)==0x102) {
          try {
          double wall=Stopwatch.GetElapsedTime(startTicks).TotalSeconds;
          supervisor.Refresh();
          double supervisorCpu=supervisor.TotalProcessorTime.TotalSeconds-supervisorStart;
          double childCpu=Cpu(pi.Process);
          ulong rss=WorkingSet(pi.Process),availableRam=AvailableMemory();
          int threads=0;
          try{using(var proc=Process.GetProcessById((int)pi.Pid)){threads=proc.Threads.Count;}}
          catch(ArgumentException){if(WaitForSingleObject(pi.Process,0)==0)break;throw;}
          var accounting=ReadJob(job);
          UIntPtr current,sys;
          Check(GetProcessAffinityMask(pi.Process,out current,out sys),"Monitor affinity");
          result.PeakWorkingSet=Math.Max(result.PeakWorkingSet,rss);
          result.PeakThreads=Math.Max(result.PeakThreads,threads);
          journal.Event("process_sample",new {pid=pi.Pid,wall_seconds=wall,child_cpu_seconds=childCpu,supervisor_cpu_seconds=supervisorCpu,rss_bytes=rss,incremental_rss_bytes=rss>initial?rss-initial:0,available_ram_bytes=availableRam,threads=threads,active_job_processes=accounting.Active,affinity_mask=current.ToUInt64().ToString("X")});
          string guard=null;
          if(current.ToUInt64()!=selected)guard="AFFINITY_CHANGED";
          else if(accounting.Active>1){journal.Event("unexpected_job_members",new {members=JobMembers(job),active=accounting.Active,total=accounting.Total});guard="ADDITIONAL_PROCESS";}
          
          else if(rss>memoryLimit)guard="RSS_LIMIT";
          else if(availableRam<ramFloor)guard="HOST_RAM_FLOOR";
          else if(childCpu+supervisorCpu>=cpuLimit-1)guard="CPU_LIMIT";
          else if(wall>=wallLimit-1)guard="WALL_LIMIT";
          else if(injectedGuardSeconds>0 && Stopwatch.GetElapsedTime(resumed).TotalSeconds>=injectedGuardSeconds)guard="INJECTED_GUARD";
          if(guard!=null) {
            result.Guard=guard;
            journal.Event("guard_decision",new {reason=guard,action="terminate_job"});
            Check(TerminateJobObject(job,0xE004),"Terminate job");
            break;
          }
          WaitForSingleObject(pi.Process,50);
          } catch(Exception ex) when(ex is ArgumentException || ex is InvalidOperationException || ex is Win32Exception) {
            if(WaitForSingleObject(pi.Process,250)==0) break;
            throw;
          }
        }
        if(WaitForSingleObject(pi.Process,5000)!=0)throw new InvalidOperationException("Process did not terminate");
        uint code;Check(GetExitCodeProcess(pi.Process,out code),"Get exit code");
        result.ExitCode=unchecked((int)code);
        var final=ReadJob(job);supervisor.Refresh();
        result.CpuSeconds=Cpu(pi.Process)+supervisor.TotalProcessorTime.TotalSeconds-supervisorStart;
        result.WallSeconds=Stopwatch.GetElapsedTime(startTicks).TotalSeconds;
        journal.Event("process_exit",new {pid=pi.Pid,exit_code=result.ExitCode,guard=result.Guard,child_cpu_seconds=Cpu(pi.Process),total_cpu_seconds=result.CpuSeconds,wall_seconds=result.WallSeconds,peak_sampled_rss_bytes=result.PeakWorkingSet,peak_sampled_threads=result.PeakThreads,job_total_processes=final.Total,job_active_processes=final.Active,job_user_seconds=final.User/10000000.0,job_kernel_seconds=final.Kernel/10000000.0});
        return result;
      } catch(Exception ex) {
        try{journal.Event("launcher_failure",new {type=ex.GetType().FullName,message=ex.Message,process_created=created,job_assigned=assigned});}catch{}
        throw;
      } finally {
        if(created && WaitForSingleObject(pi.Process,0)!=0) {
          if(assigned)TerminateJobObject(job,0xE005);else TerminateProcess(pi.Process,0xE005);
          WaitForSingleObject(pi.Process,5000);
        }
        Close(pi.Thread);Close(pi.Process);Close(input);Close(output);Close(error);Close(job);
      }
    }
  }
}
