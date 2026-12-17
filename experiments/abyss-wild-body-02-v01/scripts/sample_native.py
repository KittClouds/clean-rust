"""Counterbalanced-by-repetition warm-cache process measurements for the native runner."""
from __future__ import annotations
import hashlib, json, os, pathlib, subprocess, time, statistics
import ctypes

ROOT=pathlib.Path(__file__).resolve().parents[1]
EXE=pathlib.Path("D:/abyss-wild-body-02-target/release/abyss-wild-body-02.exe")
OUT=ROOT/"results"/"WBII-NATIVE-RESOURCE-SAMPLES-V01.json"
class FILETIME(ctypes.Structure):
    _fields_=[("low",ctypes.c_uint32),("high",ctypes.c_uint32)]
class PMC(ctypes.Structure):
    _fields_=[("cb",ctypes.c_uint32),("PageFaultCount",ctypes.c_uint32),
              ("PeakWorkingSetSize",ctypes.c_size_t),("WorkingSetSize",ctypes.c_size_t),
              ("QuotaPeakPagedPoolUsage",ctypes.c_size_t),("QuotaPagedPoolUsage",ctypes.c_size_t),
              ("QuotaPeakNonPagedPoolUsage",ctypes.c_size_t),("QuotaNonPagedPoolUsage",ctypes.c_size_t),
              ("PagefileUsage",ctypes.c_size_t),("PeakPagefileUsage",ctypes.c_size_t)]
kernel32=ctypes.WinDLL("kernel32",use_last_error=True) if os.name=="nt" else None
psapi=ctypes.WinDLL("psapi",use_last_error=True) if os.name=="nt" else None
if kernel32:
    kernel32.OpenProcess.argtypes=[ctypes.c_uint32,ctypes.c_int,ctypes.c_uint32];kernel32.OpenProcess.restype=ctypes.c_void_p
    psapi.GetProcessMemoryInfo.argtypes=[ctypes.c_void_p,ctypes.POINTER(PMC),ctypes.c_uint32];psapi.GetProcessMemoryInfo.restype=ctypes.c_int
    kernel32.GetProcessTimes.argtypes=[ctypes.c_void_p,ctypes.POINTER(FILETIME),ctypes.POINTER(FILETIME),ctypes.POINTER(FILETIME),ctypes.POINTER(FILETIME)];kernel32.GetProcessTimes.restype=ctypes.c_int
    kernel32.CloseHandle.argtypes=[ctypes.c_void_p];kernel32.CloseHandle.restype=ctypes.c_int

def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
samples=[]
for run in range(31):
    start=time.perf_counter_ns(); p=subprocess.Popen([str(EXE)],stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
    peak_rss=0;peak_workingset=0;last_cpu_s=None;polls=0
    handle=kernel32.OpenProcess(0x0400|0x0010,False,p.pid) if kernel32 else None
    while p.poll() is None:
        polls+=1
        if handle:
            counters=PMC();counters.cb=ctypes.sizeof(PMC)
            if psapi.GetProcessMemoryInfo(handle,ctypes.byref(counters),counters.cb):
                peak_rss=max(peak_rss,int(counters.PeakWorkingSetSize));peak_workingset=max(peak_workingset,int(counters.WorkingSetSize))
            create=FILETIME();exit=FILETIME();kernel=FILETIME();user=FILETIME()
            if kernel32.GetProcessTimes(handle,ctypes.byref(create),ctypes.byref(exit),ctypes.byref(kernel),ctypes.byref(user)):
                last_cpu_s=((kernel.high<<32|kernel.low)+(user.high<<32|user.low))/1e7
        time.sleep(0.001)
    stdout,stderr=p.communicate();elapsed=time.perf_counter_ns()-start
    if handle:kernel32.CloseHandle(handle)
    if p.returncode!=0:raise RuntimeError(f"native attempt {run} failed: {stderr}")
    receipt=json.loads((ROOT/"results"/"WBII-RUST-EXECUTION-V01.json").read_text(encoding="utf-8"))
    task_times={x["task_id"]:{"graph_resolution_ns":x["graph_resolution_ns"],"candidate_exact_ns":x["candidate_exact_ns"],"direct_exact_filter_ns":x["direct_exact_filter_ns"]} for x in receipt["cooperative"]}
    samples.append({"run":run+1,"process_wall_ns":elapsed,"runner_compute_ns":receipt["compute_wall_ns"],"task_times":task_times,"process_peak_working_set_bytes":peak_rss if handle or kernel32 else None,"last_sampled_working_set_bytes":peak_workingset if handle or kernel32 else None,"last_sampled_cpu_seconds":last_cpu_s,"rss_poll_count":polls,"exit_code":p.returncode,"result_sha256":sha(ROOT/"results"/"WBII-RUST-EXECUTION-V01.json")})
wall=sorted(x["process_wall_ns"] for x in samples)
compute=sorted(x["runner_compute_ns"] for x in samples)
rss=[x["process_peak_working_set_bytes"] for x in samples if x["process_peak_working_set_bytes"] is not None]
task_summary={}
for task_id in samples[0]["task_times"]:
    task_summary[task_id]={}
    for metric in ("graph_resolution_ns","candidate_exact_ns","direct_exact_filter_ns"):
        values=sorted(x["task_times"][task_id][metric] for x in samples)
        task_summary[task_id][metric]={"n":len(values),"min":values[0],"median":values[len(values)//2],"p90":values[int(.9*(len(values)-1))],"max":values[-1]}
report={"schema":"abyss.wild_body_ii.native_resource_samples.v1","campaign":"abyss-wild-body-02-v01","runs":samples,"summary":{"n":len(samples),"process_wall_ns_min":min(wall),"process_wall_ns_median":wall[len(wall)//2],"process_wall_ns_p90":wall[int(.9*(len(wall)-1))],"process_wall_ns_max":max(wall),"runner_compute_ns_median":compute[len(compute)//2],"runner_compute_ns_p90":compute[int(.9*(len(compute)-1))],"sampled_process_peak_working_set_max_bytes":max(rss) if rss else None,"task_timing_distributions":task_summary,"resource_monitor":"GetProcessMemoryInfo and GetProcessTimes at 1ms polling" if kernel32 else "unavailable","cache_regime":"warm OS cache by repetition; not controlled cold I/O","hard_process_cap":False}}
OUT.write_text(json.dumps(report,sort_keys=True,indent=2)+"\n",encoding="utf-8")
print(json.dumps({"output":str(OUT),"n":len(samples),"wall_median_ns":report["summary"]["process_wall_ns_median"],"sampled_peak_working_set_max_bytes":report["summary"]["sampled_process_peak_working_set_max_bytes"],"monitor":report["summary"]["resource_monitor"]},sort_keys=True))
