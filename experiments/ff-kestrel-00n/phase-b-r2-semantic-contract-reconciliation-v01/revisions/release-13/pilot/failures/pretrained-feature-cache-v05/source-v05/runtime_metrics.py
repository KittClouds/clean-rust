"""Small dependency-free process-memory snapshot helpers for R13 receipts."""
from __future__ import annotations
import ctypes,os

def process_memory_stats()->dict[str,int|None]:
    if os.name=="nt":
        from ctypes import wintypes
        class Counters(ctypes.Structure):
            _fields_=[("cb",wintypes.DWORD),("PageFaultCount",wintypes.DWORD),
                      ("PeakWorkingSetSize",ctypes.c_size_t),("WorkingSetSize",ctypes.c_size_t),
                      ("QuotaPeakPagedPoolUsage",ctypes.c_size_t),("QuotaPagedPoolUsage",ctypes.c_size_t),
                      ("QuotaPeakNonPagedPoolUsage",ctypes.c_size_t),("QuotaNonPagedPoolUsage",ctypes.c_size_t),
                      ("PagefileUsage",ctypes.c_size_t),("PeakPagefileUsage",ctypes.c_size_t),
                      ("PrivateUsage",ctypes.c_size_t)]
        counters=Counters();counters.cb=ctypes.sizeof(Counters)
        psapi=ctypes.WinDLL("Psapi.dll",use_last_error=True)
        kernel32=ctypes.WinDLL("Kernel32.dll",use_last_error=True)
        fn=psapi.GetProcessMemoryInfo;fn.argtypes=[wintypes.HANDLE,ctypes.POINTER(Counters),wintypes.DWORD];fn.restype=wintypes.BOOL
        if not fn(kernel32.GetCurrentProcess(),ctypes.byref(counters),counters.cb):
            raise ctypes.WinError(ctypes.get_last_error())
        return {"working_set_bytes":int(counters.WorkingSetSize),"peak_working_set_bytes":int(counters.PeakWorkingSetSize),
                "private_bytes":int(counters.PrivateUsage)}
    try:
        import resource
        peak=int(resource.getrusage(resource.RUSAGE_SELF).ru_maxrss)
        if os.uname().sysname=="Darwin":peak*=1024
        return {"working_set_bytes":None,"peak_working_set_bytes":peak,"private_bytes":None}
    except Exception:
        return {"working_set_bytes":None,"peak_working_set_bytes":None,"private_bytes":None}
