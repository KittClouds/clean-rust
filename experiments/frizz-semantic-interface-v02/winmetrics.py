"""Read-only Windows process counters; avoids an extra monitoring dependency."""
import ctypes as c
from ctypes import wintypes as w

class Entry(c.Structure):
    _fields_=[('size',w.DWORD),('usage',w.DWORD),('pid',w.DWORD),('heap',c.c_size_t),
        ('module',w.DWORD),('threads',w.DWORD),('parent',w.DWORD),('priority',w.LONG),('flags',w.DWORD),('exe',w.WCHAR*260)]

class Memory(c.Structure):
    _fields_=[('size',w.DWORD),('faults',w.DWORD)]+[(n,c.c_size_t) for n in
        ('peak_rss','rss','peak_pool','pool','peak_nonpaged','nonpaged','pagefile','peak_pagefile')]

kernel=c.WinDLL('kernel32',use_last_error=True);psapi=c.WinDLL('psapi',use_last_error=True)
kernel.CreateToolhelp32Snapshot.argtypes=[w.DWORD,w.DWORD];kernel.CreateToolhelp32Snapshot.restype=w.HANDLE
kernel.Process32FirstW.argtypes=[w.HANDLE,c.POINTER(Entry)];kernel.Process32NextW.argtypes=[w.HANDLE,c.POINTER(Entry)]
kernel.OpenProcess.argtypes=[w.DWORD,w.BOOL,w.DWORD];kernel.OpenProcess.restype=w.HANDLE
kernel.CloseHandle.argtypes=[w.HANDLE]
psapi.GetProcessMemoryInfo.argtypes=[w.HANDLE,c.POINTER(Memory),w.DWORD]

def process_tree(pid):
    snap=kernel.CreateToolhelp32Snapshot(2,0)
    if snap==c.c_void_p(-1).value:raise OSError(c.get_last_error(),'PROCESS_SNAPSHOT')
    parents={};entry=Entry();entry.size=c.sizeof(entry)
    try:
        good=kernel.Process32FirstW(snap,c.byref(entry))
        while good:
            parents[entry.pid]=entry.parent;good=kernel.Process32NextW(snap,c.byref(entry))
    finally:kernel.CloseHandle(snap)
    ids={pid}
    while True:
        expanded=ids|{i for i,p in parents.items() if p in ids}
        if expanded==ids:return ids
        ids=expanded

def rss(pid):
    handle=kernel.OpenProcess(0x0410,False,pid)
    if not handle:return 0
    counters=Memory();counters.size=c.sizeof(counters)
    try:
        return counters.rss if psapi.GetProcessMemoryInfo(handle,c.byref(counters),c.sizeof(counters)) else 0
    finally:kernel.CloseHandle(handle)
