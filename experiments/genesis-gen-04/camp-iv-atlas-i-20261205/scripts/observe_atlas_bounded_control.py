#!/usr/bin/env python3
"""Observe process names/ancestry during one already-bound ATLAS control.

No command lines or environment values are collected. Run from the same x64
Visual Studio developer environment used to prepare the manifest.
"""
from __future__ import annotations

import argparse
import ctypes
from ctypes import wintypes
import json
import os
from pathlib import Path
import subprocess
import sys
import time

import prepare_atlas_bounded_controls_v3 as common


class ProcessEntry(ctypes.Structure):
    _fields_ = [
        ("size", wintypes.DWORD), ("usage", wintypes.DWORD),
        ("pid", wintypes.DWORD), ("heap", ctypes.c_size_t),
        ("module", wintypes.DWORD), ("threads", wintypes.DWORD),
        ("parent", wintypes.DWORD), ("priority", wintypes.LONG),
        ("flags", wintypes.DWORD), ("name", wintypes.WCHAR * 260),
    ]


def snapshot() -> dict[int, tuple[int, str]]:
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.CreateToolhelp32Snapshot.argtypes = [wintypes.DWORD, wintypes.DWORD]
    kernel.CreateToolhelp32Snapshot.restype = wintypes.HANDLE
    kernel.Process32FirstW.argtypes = [wintypes.HANDLE, ctypes.POINTER(ProcessEntry)]
    kernel.Process32NextW.argtypes = [wintypes.HANDLE, ctypes.POINTER(ProcessEntry)]
    kernel.CloseHandle.argtypes = [wintypes.HANDLE]
    handle = kernel.CreateToolhelp32Snapshot(2, 0)
    if handle == ctypes.c_void_p(-1).value:
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        entry = ProcessEntry()
        entry.size = ctypes.sizeof(entry)
        found = kernel.Process32FirstW(handle, ctypes.byref(entry))
        result = {}
        while found:
            result[int(entry.pid)] = (int(entry.parent), entry.name)
            found = kernel.Process32NextW(handle, ctypes.byref(entry))
        return result
    finally:
        kernel.CloseHandle(handle)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    args = parser.parse_args()
    manifest = args.manifest.resolve()
    sha = common.digest(manifest)
    admission = common.host()
    admission.update({"manifest_sha256": sha, "unix_time": time.time()})
    common.write_new(common.RECEIPTS / f"{manifest.stem}-HOST.json", admission)
    log = common.OUTPUT / f"{manifest.stem}.log"
    trace = common.OUTPUT / f"{manifest.stem}-PROCESS-TRACE.jsonl"
    started = time.monotonic()
    with log.open("xb") as out, trace.open("x", encoding="utf-8", newline="\n") as events:
        proc = subprocess.Popen([sys.executable, "-B", str(common.HERE / "atlas_bound_run_v3.py"),
                                 str(manifest), "--manifest-sha256", sha], cwd=common.ROOT,
                                stdout=out, stderr=subprocess.STDOUT)
        known = {os.getpid(), proc.pid}
        previous = None
        while True:
            processes = snapshot()
            while True:
                new = {pid for pid, (parent, _) in processes.items() if parent in known} - known
                if not new:
                    break
                known.update(new)
            live = sorted((pid, *processes[pid]) for pid in known if pid in processes)
            if live != previous:
                events.write(json.dumps({"elapsed_seconds": round(time.monotonic() - started, 3),
                                         "processes": live}, separators=(",", ":")) + "\n")
                events.flush()
                if events.tell() > 1 << 20:
                    raise RuntimeError("process trace exceeded 1 MiB")
                previous = live
            code = proc.poll()
            if code is not None:
                break
            time.sleep(0.2)
    with log.open("rb") as stream:
        matched = any(b"test result: ok. 1 passed; 0 failed;" in line for line in stream)
    receipt = {"manifest_sha256": sha, "gate_exit": code, "one_test_passed": matched,
               "log": str(log), "log_sha256": common.digest(log),
               "process_trace": str(trace), "process_trace_sha256": common.digest(trace),
               "observer_sha256": common.digest(Path(__file__).resolve())}
    common.write_new(common.RECEIPTS / f"{manifest.stem}-OBSERVED-RESULT.json", receipt)
    print(json.dumps(receipt), flush=True)
    return 0 if code == 0 and matched else 5


if __name__ == "__main__":
    raise SystemExit(main())
