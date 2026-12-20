"""Resource supervisor for ES-00 cells (Windows, ctypes only; no third-party packages).

run_cell(module, func, args, deadline_s, mem_cap_mib) runs `module.func(**args)` in a fresh Python process.
The parent polls the child by PID every 50 ms (working set, private commit) and enforces the wall deadline
and the memory cap by terminating that child PID only. Unrelated processes are never touched.
The child reports its own CPU time, peak working set and peak commit at exit, plus the cell's result.

Outcome classes: OK, TIMEOUT (deadline), RESOURCE_STOP (memory cap), FAILED (exception or no result).
A TIMEOUT or RESOURCE_STOP is a measured stop, not a scientific falsification.
"""
from __future__ import annotations

import ctypes
import ctypes.wintypes as wt
import json
import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
PROCESS_VM_READ = 0x0010


class PMC(ctypes.Structure):
    _fields_ = [("cb", wt.DWORD), ("PageFaultCount", wt.DWORD), ("PeakWorkingSetSize", ctypes.c_size_t),
                ("WorkingSetSize", ctypes.c_size_t), ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
                ("QuotaPagedPoolUsage", ctypes.c_size_t), ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
                ("QuotaNonPagedPoolUsage", ctypes.c_size_t), ("PagefileUsage", ctypes.c_size_t),
                ("PeakPagefileUsage", ctypes.c_size_t)]


class MEMSTAT(ctypes.Structure):
    _fields_ = [("dwLength", wt.DWORD), ("dwMemoryLoad", wt.DWORD), ("ullTotalPhys", ctypes.c_ulonglong),
                ("ullAvailPhys", ctypes.c_ulonglong), ("ullTotalPageFile", ctypes.c_ulonglong),
                ("ullAvailPageFile", ctypes.c_ulonglong), ("ullTotalVirtual", ctypes.c_ulonglong),
                ("ullAvailVirtual", ctypes.c_ulonglong), ("ullAvailExtendedVirtual", ctypes.c_ulonglong)]


_k32 = ctypes.WinDLL("kernel32", use_last_error=True)
_psapi = ctypes.WinDLL("psapi", use_last_error=True)


def machine_memory():
    m = MEMSTAT()
    m.dwLength = ctypes.sizeof(MEMSTAT)
    _k32.GlobalMemoryStatusEx(ctypes.byref(m))
    return {"total_phys_mib": m.ullTotalPhys / 2**20, "avail_phys_mib": m.ullAvailPhys / 2**20,
            "commit_limit_mib": m.ullTotalPageFile / 2**20, "commit_avail_mib": m.ullAvailPageFile / 2**20,
            "memory_load_pct": m.dwMemoryLoad}


def proc_memory(pid):
    h = _k32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_VM_READ, False, pid)
    if not h:
        return None
    try:
        c = PMC()
        c.cb = ctypes.sizeof(PMC)
        if not _psapi.GetProcessMemoryInfo(h, ctypes.byref(c), c.cb):
            return None
        return {"ws": c.WorkingSetSize, "peak_ws": c.PeakWorkingSetSize, "commit": c.PagefileUsage,
                "peak_commit": c.PeakPagefileUsage}
    finally:
        _k32.CloseHandle(h)


def self_report():
    """Called inside the child: own CPU times and peaks."""
    t = os.times()
    m = proc_memory(os.getpid()) or {}
    return {"cpu_user_s": t.user, "cpu_sys_s": t.system, "peak_ws_mib": m.get("peak_ws", 0) / 2**20,
            "peak_commit_mib": m.get("peak_commit", 0) / 2**20}


def run_cell(module, func, args, deadline_s=120.0, mem_cap_mib=2048, label=None):
    import uuid
    outdir = ROOT / "raw" / "cell_out"
    outdir.mkdir(parents=True, exist_ok=True)
    out_path = outdir / f"{uuid.uuid4().hex}.json"
    payload = json.dumps({"module": module, "func": func, "args": args, "dump_after_s": max(5.0, deadline_s - 3.0),
                          "out": str(out_path)})
    t0 = time.perf_counter()
    p = subprocess.Popen([sys.executable, "-B", str(ROOT / "es00" / "cell_child.py"), payload],
                         stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, cwd=str(ROOT))
    peak_ws = peak_commit = 0
    samples = 0
    outcome = None
    while True:
        if p.poll() is not None:
            break
        m = proc_memory(p.pid)
        if m:
            samples += 1
            peak_ws = max(peak_ws, m["peak_ws"])
            peak_commit = max(peak_commit, m["peak_commit"])
            if m["commit"] / 2**20 > mem_cap_mib:
                p.kill()   # this child PID only
                outcome = "RESOURCE_STOP"
                break
        if time.perf_counter() - t0 > deadline_s:
            p.kill()       # this child PID only
            outcome = "TIMEOUT"
            break
        time.sleep(0.05)
    out, err = p.communicate()
    if outcome:
        rec_err = err[-3000:]
    else:
        rec_err = None
    wall = time.perf_counter() - t0
    rec = {"label": label, "module": module, "func": func, "args": args, "deadline_s": deadline_s,
           "mem_cap_mib": mem_cap_mib, "wall_s": wall, "poll_samples": samples,
           "observed_peak_ws_mib": peak_ws / 2**20, "observed_peak_commit_mib": peak_commit / 2**20}
    if outcome:
        rec["outcome"] = outcome
        rec["result"] = None
        rec["stderr_tail"] = rec_err
        return rec
    if p.returncode != 0 or not out_path.exists():
        rec["outcome"] = "FAILED"
        rec["stderr_tail"] = err[-1500:]
        rec["result"] = None
        return rec
    body = json.loads(out_path.read_text(encoding="utf-8"))
    out_path.unlink()
    rec["outcome"] = "OK"
    rec["result"] = body["result"]
    rec["child"] = body["self"]
    rec["observed_peak_ws_mib"] = max(rec["observed_peak_ws_mib"], body["self"]["peak_ws_mib"])
    rec["observed_peak_commit_mib"] = max(rec["observed_peak_commit_mib"], body["self"]["peak_commit_mib"])
    return rec
