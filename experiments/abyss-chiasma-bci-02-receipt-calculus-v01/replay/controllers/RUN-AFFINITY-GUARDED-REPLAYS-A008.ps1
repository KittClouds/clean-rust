$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest

Add-Type -TypeDefinition @"
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;
public sealed class ReplayChild : IDisposable {
  public IntPtr ProcessHandle, ThreadHandle;
  public UInt32 ProcessId;
  public UInt64 AllowedMask;
  public ReplayChild(IntPtr p,IntPtr t,UInt32 id,UInt64 mask){ProcessHandle=p;ThreadHandle=t;ProcessId=id;AllowedMask=mask;}
  public void Resume(){UInt32 n=ReplayJob.ResumeThread(ThreadHandle);if(n==0xffffffff)throw new Win32Exception(Marshal.GetLastWin32Error(),"ResumeThread");ReplayJob.Close(ThreadHandle);ThreadHandle=IntPtr.Zero;}
  public void Dispose(){if(ThreadHandle!=IntPtr.Zero){ReplayJob.Close(ThreadHandle);ThreadHandle=IntPtr.Zero;}if(ProcessHandle!=IntPtr.Zero){ReplayJob.Close(ProcessHandle);ProcessHandle=IntPtr.Zero;}}
}
public sealed class ReplayJob : IDisposable {
  [StructLayout(LayoutKind.Sequential)] struct IoCounters {public UInt64 A,B,C,D,E,F;}
  [StructLayout(LayoutKind.Sequential)] struct BasicLimit {public Int64 ProcessTime,JobTime;public UInt32 Flags;public UIntPtr MinWs,MaxWs;public UInt32 Active;public UIntPtr Affinity;public UInt32 Priority,Scheduling;}
  [StructLayout(LayoutKind.Sequential)] struct ExtendedLimit {public BasicLimit Basic;public IoCounters Io;public UIntPtr ProcessMemory,JobMemory,PeakProcess,PeakJob;}
  [StructLayout(LayoutKind.Sequential)] struct SecurityAttributes {public UInt32 Length;public IntPtr Descriptor;[MarshalAs(UnmanagedType.Bool)]public bool Inherit;}
  [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)] struct StartupInfo {public UInt32 cb;public string Reserved,Desktop,Title;public UInt32 X,Y,XSize,YSize,XChars,YChars,Fill,Flags;public UInt16 Show,Reserved2;public IntPtr ReservedPtr,StdIn,StdOut,StdErr;}
  [StructLayout(LayoutKind.Sequential)] struct ProcessInfo {public IntPtr Process,Thread;public UInt32 Pid,Tid;}
  [StructLayout(LayoutKind.Sequential)] struct JobAccountingInfo {public Int64 User,Kernel,PeriodUser,PeriodKernel;public UInt32 Faults,Total,Active,Terminated;}
  [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern IntPtr CreateJobObjectW(IntPtr a,string n);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool SetInformationJobObject(IntPtr j,Int32 c,IntPtr p,UInt32 l);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool QueryInformationJobObject(IntPtr j,Int32 c,IntPtr p,UInt32 l,out UInt32 r);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool AssignProcessToJobObject(IntPtr j,IntPtr p);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool SetProcessAffinityMask(IntPtr p,UIntPtr m);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool GetProcessAffinityMask(IntPtr p,out UIntPtr pm,out UIntPtr sm);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool TerminateJobObject(IntPtr j,UInt32 c);
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32.dll",SetLastError=true)] public static extern UInt32 ResumeThread(IntPtr t);
  [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern IntPtr CreateFileW(string n,UInt32 a,UInt32 s,ref SecurityAttributes sa,UInt32 c,UInt32 f,IntPtr t);
  [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern bool CreateProcessW(string app,StringBuilder cmd,IntPtr pa,IntPtr ta,bool inherit,UInt32 flags,IntPtr env,string cwd,ref StartupInfo si,out ProcessInfo pi);
  [DllImport("kernel32.dll")] public static extern UInt16 GetActiveProcessorGroupCount();
  [DllImport("kernel32.dll")] public static extern UInt32 GetActiveProcessorCount(UInt16 group);
  IntPtr job;
  public ReplayJob(UInt64 memory,Int64 cpu100ns){
    job=CreateJobObjectW(IntPtr.Zero,null);if(job==IntPtr.Zero)throw new Win32Exception(Marshal.GetLastWin32Error(),"CreateJobObject");
    ExtendedLimit x=new ExtendedLimit();x.Basic.JobTime=cpu100ns;x.Basic.Flags=0x4|0x8|0x100|0x200|0x2000;x.Basic.Active=1;x.ProcessMemory=new UIntPtr(memory);x.JobMemory=new UIntPtr(memory);
    IntPtr p=Marshal.AllocHGlobal(Marshal.SizeOf(typeof(ExtendedLimit)));try{Marshal.StructureToPtr(x,p,false);if(!SetInformationJobObject(job,9,p,(UInt32)Marshal.SizeOf(typeof(ExtendedLimit))))throw new Win32Exception(Marshal.GetLastWin32Error(),"SetInformationJobObject");}catch{Dispose();throw;}finally{Marshal.FreeHGlobal(p);}
  }
  static UInt64 PickTwo(UInt64 mask){UInt64 chosen=0;int n=0;for(int i=0;i<64&&n<2;i++){UInt64 b=1UL<<i;if((mask&b)!=0){chosen|=b;n++;}}if(n!=2)throw new InvalidOperationException("Two available processors required.");return chosen;}
  public ReplayChild StartSuspended(string app,string args,string cwd,string env,string stdout,string stderr){
    SecurityAttributes sa=new SecurityAttributes();sa.Length=(UInt32)Marshal.SizeOf(typeof(SecurityAttributes));sa.Inherit=true;
    IntPtr input=CreateFileW("NUL",0x80000000,3,ref sa,3,0x80,IntPtr.Zero);if(input==new IntPtr(-1))throw new Win32Exception(Marshal.GetLastWin32Error(),"CreateFile NUL");
    IntPtr output=CreateFileW(stdout,0x40000000,3,ref sa,2,0x80,IntPtr.Zero);if(output==new IntPtr(-1)){Close(input);throw new Win32Exception(Marshal.GetLastWin32Error(),"CreateFile stdout");}
    IntPtr error=CreateFileW(stderr,0x40000000,3,ref sa,2,0x80,IntPtr.Zero);if(error==new IntPtr(-1)){Close(input);Close(output);throw new Win32Exception(Marshal.GetLastWin32Error(),"CreateFile stderr");}
    StartupInfo si=new StartupInfo();si.cb=(UInt32)Marshal.SizeOf(typeof(StartupInfo));si.Flags=0x100|1;si.StdIn=input;si.StdOut=output;si.StdErr=error;si.Show=0;
    IntPtr ep=Marshal.StringToHGlobalUni(env);ProcessInfo pi=new ProcessInfo();
    try{StringBuilder cmd=new StringBuilder("\""+app+"\" "+args);if(!CreateProcessW(app,cmd,IntPtr.Zero,IntPtr.Zero,true,0x4|0x400|0x08000000,ep,cwd,ref si,out pi))throw new Win32Exception(Marshal.GetLastWin32Error(),"CreateProcess suspended");}
    finally{Marshal.FreeHGlobal(ep);Close(input);Close(output);Close(error);}
    try{
      if(!AssignProcessToJobObject(job,pi.Process))throw new Win32Exception(Marshal.GetLastWin32Error(),"AssignProcessToJobObject");
      UIntPtr pm,sm;if(!GetProcessAffinityMask(pi.Process,out pm,out sm))throw new Win32Exception(Marshal.GetLastWin32Error(),"GetProcessAffinityMask initial");
      UInt64 chosen=PickTwo(pm.ToUInt64());if(!SetProcessAffinityMask(pi.Process,new UIntPtr(chosen)))throw new Win32Exception(Marshal.GetLastWin32Error(),"SetProcessAffinityMask");
      UIntPtr actual,system;if(!GetProcessAffinityMask(pi.Process,out actual,out system))throw new Win32Exception(Marshal.GetLastWin32Error(),"GetProcessAffinityMask verify");
      if(actual.ToUInt64()!=chosen||(actual.ToUInt64()&~system.ToUInt64())!=0)throw new InvalidOperationException("Effective processor affinity readback failed.");
      return new ReplayChild(pi.Process,pi.Thread,pi.Pid,chosen);
    }catch{TerminateProcess(pi.Process,0xE001);Close(pi.Thread);Close(pi.Process);throw;}
  }
  [DllImport("kernel32.dll",SetLastError=true)] static extern bool TerminateProcess(IntPtr p,UInt32 code);
  public string Affinity(IntPtr p){UIntPtr a,s;if(!GetProcessAffinityMask(p,out a,out s))throw new Win32Exception(Marshal.GetLastWin32Error(),"GetProcessAffinityMask monitor");return a.ToUInt64().ToString("X16")+":"+s.ToUInt64().ToString("X16");}
  public UInt64[] ReadAccounting(){Int32 n=Marshal.SizeOf(typeof(JobAccountingInfo));IntPtr p=Marshal.AllocHGlobal(n);UInt32 r;try{if(!QueryInformationJobObject(job,1,p,(UInt32)n,out r))throw new Win32Exception(Marshal.GetLastWin32Error(),"QueryInformationJobObject");JobAccountingInfo a=(JobAccountingInfo)Marshal.PtrToStructure(p,typeof(JobAccountingInfo));return new UInt64[]{(UInt64)Math.Max(0,a.User),(UInt64)Math.Max(0,a.Kernel),a.Total,a.Active,a.Terminated};}finally{Marshal.FreeHGlobal(p);}}
  public void Kill(UInt32 c){if(job!=IntPtr.Zero)TerminateJobObject(job,c);}
  public void Dispose(){if(job!=IntPtr.Zero){Close(job);job=IntPtr.Zero;}}
  public static void Close(IntPtr h){if(h!=IntPtr.Zero&&h!=new IntPtr(-1))CloseHandle(h);}
}
"@

function Hash-File([string]$p){(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
function Quote-WinArg([string]$v){$b=[Text.StringBuilder]::new();[void]$b.Append('"');$n=0;foreach($c in $v.ToCharArray()){if($c -eq [char]92){$n++;continue};if($c -eq [char]34){[void]$b.Append([char]92,(2*$n+1));[void]$b.Append([char]34);$n=0;continue};if($n){[void]$b.Append([char]92,$n);$n=0};[void]$b.Append($c)};if($n){[void]$b.Append([char]92,(2*$n))};[void]$b.Append('"');$b.ToString()}
function Canonical-Json($v){if($null -eq $v){return 'null'};if($v -is [string]){return (ConvertTo-Json -InputObject $v -Compress -Depth 100)};if($v -is [bool]){if($v){return 'true'}else{return 'false'}};if($v -is [System.Collections.IDictionary]){$a=[Collections.Generic.List[string]]::new();foreach($k in @($v.Keys|Sort-Object -CaseSensitive)){$a.Add((ConvertTo-Json -InputObject ([string]$k) -Compress)+':'+(Canonical-Json $v[$k]))};return '{'+($a -join ',')+'}'};if(($v -is [System.Collections.IEnumerable]) -and -not ($v -is [string])){$a=[Collections.Generic.List[string]]::new();foreach($x in $v){$a.Add((Canonical-Json $x))};return '['+($a -join ',')+']'};if($v -is [double] -or $v -is [single]){return ([IFormattable]$v).ToString('R',[Globalization.CultureInfo]::InvariantCulture)};if($v -is [IFormattable]){return ([IFormattable]$v).ToString($null,[Globalization.CultureInfo]::InvariantCulture)};return (ConvertTo-Json -InputObject $v -Compress -Depth 100)}
function Workspace-Bytes([string]$p){$n=(Get-ChildItem -LiteralPath $p -File -Recurse|Measure-Object Length -Sum).Sum;if($null -eq $n){return [Int64]0};return [Int64]$n}
function Available-Ram{[UInt64](Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory*1KB}

$w='C:\code land\clean-rust\experiments\abyss-chiasma-bci-02-receipt-calculus-v01'
$archive='D:\1Download\CHIASMA-BCI02-passes-II-V-replay-v01.zip';$archiveCopy=Join-Path $w 'sources\original\CHIASMA-BCI02-passes-II-V-replay-v01.zip'
$py='C:\Users\shuga\AppData\Local\Programs\Python\Python313\python.exe';$root=Join-Path $w 'replay\II-V-REPLAY-A008'
$frozen=Join-Path $root 'frozen-extraction';$expected=Join-Path $root 'expected';$run=Join-Path $root 'run';$logs=Join-Path $root 'logs';$progressPath=Join-Path $root 'REPLAY-PROGRESS-A008.jsonl';$res=Join-Path $w 'results'
$execPath=Join-Path $res 'BCI02-II-V-REPLAY-EXECUTION-A008.json';$admPath=Join-Path $res 'BCI02-REPLAY-ADMISSION-A008.json'
$archiveSha='47f3d5250a847a14c27b182202920ba18136dbd6892dd28a258dad140db004fb';$archiveSize=20405L;$manifestSha='bf6223c60086b2f832f64de7f5f4778bf7ed0d9e6b8750dca068fd9e7fea8bd3'
$memLimit=[UInt64](2GB);$memFloor=[UInt64](6GB);$diskFloor=[UInt64](4GB);$evidenceLimit=[Int64](2GB)
$priorCpu=[double]0.546875;$oldCpuReserve=[double]1.0;$a007CpuReserve=[double]4.0;$cpuRemaining=[double]1794
$priorWall=[double]0.948261;$oldWallReserve=[double]1.0;$a007WallReserve=[double]2.0;$wallRemaining=[double]3596
$steps=@(
 @{name='evidence_memory';file='chiasma_bci02_evidence_memory.py';result='chiasma_bci02_evidence_memory_results.json';depends=@()},
 @{name='receipt_algebra';file='chiasma_bci02_receipt_algebra.py';result='chiasma_bci02_receipt_algebra_results.json';depends=@()},
 @{name='geometric_restoration';file='chiasma_bci02_geometric_restoration.py';result='chiasma_bci02_geometric_restoration_results.json';depends=@()},
 @{name='numerical_bloodstream';file='chiasma_bci02_numerical_bloodstream.py';result='chiasma_bci02_numerical_bloodstream_results.json';depends=@()},
 @{name='continuity_ledger';file='chiasma_bci02_continuity_ledger.py';result='chiasma_bci02_continuity_ledger_results.json';depends=@('receipt_algebra','numerical_bloodstream')}
)
if(Test-Path -LiteralPath $root){throw "Refusing to overwrite existing A008 directory: $root"}
if((Test-Path -LiteralPath $execPath)-or(Test-Path -LiteralPath $admPath)){throw 'Refusing to overwrite an A008 receipt.'}
if([IntPtr]::Size -ne 8){throw 'Resource refusal: x64 process required.'}
$groups=[ReplayJob]::GetActiveProcessorGroupCount();$logical=[ReplayJob]::GetActiveProcessorCount([UInt16]0xffff)
if($groups -ne 1 -or $logical -lt 2){throw "Resource refusal: processor topology groups=$groups logical=$logical"}
$ram=Available-Ram;$dFree=[UInt64]([IO.DriveInfo]::new('D:\').AvailableFreeSpace);$treeBytes=Workspace-Bytes $w
if($ram -lt $memFloor){throw "Resource refusal: RAM floor $ram"}
if($dFree -lt $diskFloor){throw "Resource refusal: D: free-space floor $dFree"}
if($treeBytes -gt $evidenceLimit){throw "Resource refusal: workspace ceiling $treeBytes"}
if(!(Test-Path -LiteralPath $py -PathType Leaf)){throw 'Resource refusal: approved Python interpreter missing.'}
if((Get-Item -LiteralPath $archive).Length -ne $archiveSize -or (Hash-File $archive) -ne $archiveSha){throw 'Transferred archive identity mismatch.'}
if((Get-Item -LiteralPath $archiveCopy).Length -ne $archiveSize -or (Hash-File $archiveCopy) -ne $archiveSha){throw 'Preserved archive copy identity mismatch.'}
New-Item -ItemType Directory -Path $root,$frozen,$expected,$run,$logs -Force:$false|Out-Null

Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip=[IO.Compression.ZipFile]::OpenRead($archive)
try{
 $ze=@{};foreach($e in $zip.Entries){if($ze.ContainsKey($e.FullName)){throw "Duplicate zip member $($e.FullName)"};$ze[$e.FullName]=$e}
 $me=$ze['MANIFEST.json'];if($null -eq $me){throw 'Archive manifest missing.'}
 $sr=[IO.StreamReader]::new($me.Open());try{$manifestText=$sr.ReadToEnd()}finally{$sr.Dispose()}
 $manifest=[regex]::Unescape($manifestText)|ConvertFrom-Json -AsHashtable -DateKind String -Depth 20
 $mb=[Text.Encoding]::UTF8.GetBytes($manifestText);$mh=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($mb)).ToLowerInvariant()
 if($mb.Length -ne 2090 -or $mh -ne $manifestSha){throw 'Embedded archive manifest identity mismatch.'}
 $entries=@($manifest.files);if($entries.Count -ne 10){throw "Archive manifest entry count $($entries.Count)"}
 $expectedNames=@(@($entries|ForEach-Object name)+'MANIFEST.json'|Sort-Object)
 if(@(Compare-Object @($ze.Keys|Sort-Object) $expectedNames).Count){throw 'Archive member set differs from manifest.'}
 foreach($e in $entries){
  $name=[string]$e.name;if([IO.Path]::IsPathRooted($name)-or$name.Contains('..')-or$name.Contains('/')-or$name.Contains('\')){throw "Unsafe archive member $name"}
  $member=$ze[$name];$s=$member.Open();$h=[Security.Cryptography.SHA256]::Create();try{$digest=[Convert]::ToHexString($h.ComputeHash($s)).ToLowerInvariant()}finally{$s.Dispose();$h.Dispose()}
  if($member.Length -ne [Int64]$e.bytes-or$digest-ne([string]$e.sha256).ToLowerInvariant()){throw "Archive payload mismatch $name"}
 }
}finally{$zip.Dispose()}
[IO.Compression.ZipFile]::ExtractToDirectory($archive,$frozen)
if((Get-Item (Join-Path $frozen 'MANIFEST.json')).Length-ne 2090-or(Hash-File (Join-Path $frozen 'MANIFEST.json'))-ne$manifestSha){throw 'Extracted manifest mismatch.'}
foreach($e in $entries){
 $src=Join-Path $frozen ([string]$e.name)
 if((Get-Item $src).Length-ne[Int64]$e.bytes-or(Hash-File $src)-ne([string]$e.sha256).ToLowerInvariant()){throw "Extracted payload mismatch $($e.name)"}
 if($e.name-like '*.py'){Copy-Item -LiteralPath $src -Destination (Join-Path $run $e.name)}
 if($e.name-like '*_results.json'){Copy-Item -LiteralPath $src -Destination (Join-Path $expected $e.name)}
}
$pythonHash=Hash-File $py
$admission=[ordered]@{
 schema='CHIASMA-BCI02-REPLAY-ADMISSION-A008';status='ADMITTED_FOR_AFFINITY_GUARDED_REPLAY';amendment='OWNER:GO BCI-02 Foundation Amendment V02'
 archive_sha256=$archiveSha;archive_bytes=$archiveSize;manifest_sha256=$manifestSha;payload_entries=10;verified_payloads=10;python_path=$py;python_sha256=$pythonHash
 assertions='-B -S; assert sys.flags.optimize == 0 before runpy';processor_groups=$groups;available_logical_processors=$logical
 python_thread_limit=4;process_affinity_limit=2;processes_allowed_in_job=1;child_processes_allowed=$false;affinity_set_and_readback_before_resume=$true
 limits=@{job_commit_and_process_bytes=$memLimit;incremental_rss_bytes=$memLimit;host_ram_floor_bytes=$memFloor;D_free_floor_bytes=$diskFloor;evidence_workspace_max_bytes=$evidenceLimit;remaining_campaign_cpu_seconds=$cpuRemaining;remaining_campaign_wall_seconds=$wallRemaining}
 prior_budget=@{measured_python_cpu_seconds=$priorCpu;unmetered_version_probe_reserved_cpu_seconds=$oldCpuReserve;A007_unrecorded_process_cpu_reserved_seconds=$a007CpuReserve;measured_wall_seconds=$priorWall;unmetered_version_probe_reserved_wall_seconds=$oldWallReserve;A007_unrecorded_wall_reserved_seconds=$a007WallReserve;budgets_reset=$false}
 fresh_resource_snapshot=@{RAM_free_bytes=$ram;D_free_bytes=$dFree;evidence_tree_bytes=$treeBytes;G_touched=$false};isolated_directory=$root
 execution_order=@($steps|ForEach-Object name);timestamp_utc=[DateTime]::UtcNow.ToString('o')
}
[IO.File]::WriteAllText($admPath,(ConvertTo-Json $admission -Depth 20)+[Environment]::NewLine,[Text.UTF8Encoding]::new($false))

$envMap=[Collections.Generic.SortedDictionary[string,string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach($k in [Environment]::GetEnvironmentVariables().Keys){$key=[string]$k;if($key-notin@('PYTHONOPTIMIZE','PYTHONPATH','PYTHONHOME','PYTHONSTARTUP')){$envMap[$key]=[string][Environment]::GetEnvironmentVariable($key)}}
$envMap['PYTHONDONTWRITEBYTECODE']='1';$envMap['PYTHONNOUSERSITE']='1';$envLines=[Collections.Generic.List[string]]::new();foreach($k in $envMap.Keys){$envLines.Add($k+'='+$envMap[$k])};$envBlock=($envLines-join[char]0)+[char]0+[char]0
$job=$null;$jobTotalAssigned=[UInt64]0;$records=[Collections.Generic.List[object]]::new();$failed=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal);$guard=$null
$wall=[Diagnostics.Stopwatch]::StartNew();$cpuTotal=[double]0;$supervisor=[Diagnostics.Process]::GetCurrentProcess();$supervisorStart=$supervisor.TotalProcessorTime.TotalSeconds
try{
 $job=[ReplayJob]::new($memLimit,[Int64]($cpuRemaining*10000000))
 foreach($step in $steps){
  if($guard){break}
  if(@($step.depends|Where-Object{$failed.Contains($_)}).Count){$records.Add([ordered]@{name=$step.name;status='SKIPPED_DEPENDENCY_FAILURE';dependencies=$step.depends});$failed.Add($step.name)|Out-Null;continue}
  if($wall.Elapsed.TotalSeconds-ge$wallRemaining){$guard="BEFORE_$($step.name):AGGREGATE_WALL_LIMIT";break}
  $ram=Available-Ram;$dFree=[UInt64]([IO.DriveInfo]::new('D:\').AvailableFreeSpace);$treeBytes=Workspace-Bytes $w
  if($ram-lt$memFloor){$guard="BEFORE_$($step.name):RAM_FLOOR";break};if($dFree-lt$diskFloor){$guard="BEFORE_$($step.name):D_FREE_FLOOR";break};if($treeBytes-gt$evidenceLimit){$guard="BEFORE_$($step.name):EVIDENCE_TREE_LIMIT";break}
  $source=Join-Path $run $step.file;$out=Join-Path $run $step.result;$exp=Join-Path $expected $step.result
  if(Test-Path $out){throw "Refusing to overwrite $out"};if(!(Test-Path $exp)){throw "Missing frozen expected result $exp"}
  $expEntry=$entries|Where-Object name -EQ $step.result|Select-Object -First 1
  if((Hash-File $exp)-ne([string]$expEntry.sha256).ToLowerInvariant()){throw "Expected artifact mismatch $($step.result)"}
  $stdout=Join-Path $logs "$($step.name).stdout.txt";$stderr=Join-Path $logs "$($step.name).stderr.txt"
  if((Test-Path $stdout)-or(Test-Path $stderr)){throw "Refusing to overwrite logs for $($step.name)"}
  $code='import sys,runpy;assert sys.flags.optimize==0;runpy.run_path(sys.argv[1],run_name="__main__")'
  $args=(Quote-WinArg '-B')+' '+(Quote-WinArg '-S')+' '+(Quote-WinArg '-c')+' '+(Quote-WinArg $code)+' '+(Quote-WinArg $source)
  $child=$job.StartSuspended($py,$args,$run,$envBlock,$stdout,$stderr)
  $affBefore=$job.Affinity($child.ProcessHandle).Split(':')
  if($affBefore[0]-ne$child.AllowedMask.ToString('X16')-or(($child.AllowedMask-band($child.AllowedMask-1))-eq 0)){$job.Kill(0xE002);throw 'Affinity readback failed before Python resume.'}
  $proc=[Diagnostics.Process]::GetProcessById([int]$child.ProcessId);$initial=[Int64]$proc.WorkingSet64;$peak=$initial;$peakThreads=0;$minRam=$ram
  $runWall=[Diagnostics.Stopwatch]::StartNew();$ramWatch=[Diagnostics.Stopwatch]::StartNew();$child.Resume();$violation=$null
  try{
   while(-not$proc.HasExited){
    $proc.Refresh();$rss=[Int64]$proc.WorkingSet64;if($rss-gt$peak){$peak=$rss};$threads=$proc.Threads.Count;if($threads-gt$peakThreads){$peakThreads=$threads}
    $cpu=$proc.TotalProcessorTime.TotalSeconds
    if($cpuTotal+$cpu-gt$cpuRemaining){$violation='AGGREGATE_CPU_LIMIT';break}
    if($cpuTotal+$cpu-gt$cpuRemaining){$violation='CONSERVATIVE_CPU_BUDGET';break}
    if($peak-gt$memLimit){$violation='INCREMENTAL_RSS_LIMIT';break};if($threads-gt4){$violation='THREAD_LIMIT';break}
    if(($job.Affinity($child.ProcessHandle).Split(':')[0])-ne$child.AllowedMask.ToString('X16')){$violation='AFFINITY_CHANGED';break}
    if(($job.ReadAccounting())[3]-gt1){$violation='ADDITIONAL_JOB_PROCESS';break}
    if($runWall.Elapsed.TotalSeconds-gt$wallRemaining-or$wall.Elapsed.TotalSeconds-gt$wallRemaining){$violation='AGGREGATE_WALL_LIMIT';break}
    if($ramWatch.ElapsedMilliseconds-ge500){$available=Available-Ram;if($available-lt$minRam){$minRam=$available};if($available-lt$memFloor){$violation='RAM_FLOOR';break};$ramWatch.Restart()}
    Start-Sleep -Milliseconds 100
   }
   if($violation){$job.Kill(0xE003);$guard="$($step.name):$violation"}
   $proc.WaitForExit();$proc.Refresh();$runWall.Stop();$finalCpu=$proc.TotalProcessorTime.TotalSeconds;$cpuTotal+=$finalCpu;$exit=$proc.ExitCode
   $actualHash=$null;$actualBytes=$null;$byteSame=$false;$semanticSame=$false
   if(!$violation-and$exit-eq0-and(Test-Path $out)){
    $actualHash=Hash-File $out;$actualBytes=(Get-Item $out).Length;$expectedHash=Hash-File $exp
    $byteSame=($actualHash-eq$expectedHash-and$actualBytes-eq(Get-Item $exp).Length)
    $actualJson=Get-Content $out -Raw|ConvertFrom-Json -AsHashtable -DateKind String -Depth 100
    $expectedJson=Get-Content $exp -Raw|ConvertFrom-Json -AsHashtable -DateKind String -Depth 100
    $semanticSame=((Canonical-Json $actualJson)-ceq(Canonical-Json $expectedJson))
   }
   $status=if($violation){'STOPPED_RESOURCE_GUARD'}elseif($exit-ne0){'REPLAY_FAILED'}elseif(!(Test-Path $out)){'RESULT_MISSING'}elseif(!$semanticSame){'RESULT_MISMATCH'}else{'PASS'}
   $acc=$job.ReadAccounting();$jobTotalAssigned=$acc[2]
   $record=[ordered]@{name=$step.name;status=$status;exit_code=$exit;assertions_enabled=$true;python_optimize=0;source_sha256=(Hash-File $source);expected_result=$exp;expected_sha256=(Hash-File $exp);actual_result=$out;actual_sha256=$actualHash;actual_bytes=$actualBytes;byte_identical=$byteSame;semantic_json_match=$semanticSame;stdout=$stdout;stderr=$stderr;stdout_sha256=(Hash-File $stdout);stderr_sha256=(Hash-File $stderr);wall_seconds=[Math]::Round($runWall.Elapsed.TotalSeconds,6);process_cpu_seconds=[Math]::Round($finalCpu,6);initial_rss_bytes=$initial;peak_rss_bytes=$peak;incremental_peak_rss_bytes=[Math]::Max([Int64]0,$peak-$initial);peak_python_threads=$peakThreads;minimum_available_ram_bytes=$minRam;affinity_mask=('0x'+$child.AllowedMask.ToString('X'));affinity_verified_before_resume=$true;resource_guard_failure=$violation;process_id=$child.ProcessId;job_active_processes_after_exit=$acc[3];job_total_assigned_processes=$acc[2]};$records.Add($record);[IO.File]::AppendAllText($progressPath,(ConvertTo-Json $record -Depth 20 -Compress)+[Environment]::NewLine,[Text.UTF8Encoding]::new($false))
   if($status-ne'PASS'){$failed.Add($step.name)|Out-Null}
  }finally{$proc.Dispose();$child.Dispose()}
  if($guard){break};if((Workspace-Bytes $w)-gt$evidenceLimit){$guard="AFTER_$($step.name):EVIDENCE_TREE_LIMIT";break}
 }
}catch{if(!$guard){$guard='RUNNER_EXCEPTION: '+$_.Exception.Message}}finally{$wall.Stop();if($null-ne$job){$job.Dispose()}}
$supervisor.Refresh();$supervisorCpu=[Math]::Max(0,$supervisor.TotalProcessorTime.TotalSeconds-$supervisorStart)
$peakPythonRss=[Int64]0;$minimumAvailableRam=[UInt64]::MaxValue;foreach($item in $records){if($item -is [System.Collections.IDictionary]){if($item.Contains('peak_rss_bytes') -and [Int64]$item['peak_rss_bytes'] -gt $peakPythonRss){$peakPythonRss=[Int64]$item['peak_rss_bytes']};if($item.Contains('minimum_available_ram_bytes') -and [UInt64]$item['minimum_available_ram_bytes'] -lt $minimumAvailableRam){$minimumAvailableRam=[UInt64]$item['minimum_available_ram_bytes']}}};if($minimumAvailableRam -eq [UInt64]::MaxValue){$minimumAvailableRam=$ram}
$passed=($records.Count -eq 5 -and @($records | Where-Object { $_.status -ne 'PASS' }).Count -eq 0 -and (-not $guard))
$receipt=[ordered]@{
 schema='CHIASMA-BCI02-II-V-REPLAY-EXECUTION-A008';status=if($passed){'ALL_FIVE_REPLAYS_RECONCILED'}elseif($guard){'STOPPED_OR_REFUSED'}else{'REPLAY_OR_PARITY_FAILURE'}
 amendment='OWNER:GO BCI-02 Foundation Amendment V02';archive_sha256=$archiveSha;archive_bytes=$archiveSize;admission_receipt=$admPath;verified_payloads=10;execution_order=@($steps|ForEach-Object name)
 assertion_mode='-B -S; assert sys.flags.optimize == 0 before runpy';affinity=@{logical_processors_available=$logical;groups=$groups;max_processors=2;applied_while_suspended=$true;readback_before_resume=$true}
 process_policy=@{max_python_threads=4;job_active_process_limit=1;additional_child_processes_allowed=$false;total_assigned_processes=$jobTotalAssigned}
 resource_ledger=@{remaining_cpu_seconds=$cpuRemaining;remaining_wall_seconds=$wallRemaining;prior_measured_cpu=$priorCpu;prior_measured_wall=$priorWall;unmetered_probe_reserve_cpu=$cpuReserve;unmetered_probe_reserve_wall=$wallReserve;budgets_reset=$false;peak_python_rss_bytes=$peakPythonRss;minimum_available_ram_bytes=$minimumAvailableRam;G_touched=$false}
 aggregate_python_cpu_seconds=[Math]::Round($cpuTotal,6);supervisor_cpu_delta_seconds=[Math]::Round($supervisorCpu,6);aggregate_runner_wall_seconds=[Math]::Round($wall.Elapsed.TotalSeconds,6);resource_guard_failure=$guard
 results=@($records);phase_a_replay_gate=$passed;phase_b_started=$false;qualification='HOLD';pass_i_disposition='PASS_I_EXECUTABLE_REPLAY_DEFERRED__ORIGINAL_EVIDENCE_UNAVAILABLE';timestamp_utc=[DateTime]::UtcNow.ToString('o')
}
[IO.File]::WriteAllText($execPath,(ConvertTo-Json -InputObject $receipt -Depth 30)+[Environment]::NewLine,[Text.UTF8Encoding]::new($false))
$receipt|ConvertTo-Json -Depth 8
