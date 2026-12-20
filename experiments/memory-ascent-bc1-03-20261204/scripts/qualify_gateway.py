#!/usr/bin/env python3
"""Independent Windows MCP client, Job Object supervisor, and resource sampler.

The supervisor and its Python allocations are outside the gateway Job Object.
The target is created suspended, assigned to a 256 MiB commit-limited job, then
resumed. No models, network service, or application request queue are started.
"""

from __future__ import annotations

import argparse
import ctypes
import hashlib
import json
import os
import shutil
import statistics
import subprocess
import sys
import threading
import time
from ctypes import wintypes
from datetime import datetime, timezone
from pathlib import Path

if os.name != "nt":
    raise SystemExit("This qualification harness requires Windows Job Objects.")

KERNEL = ctypes.WinDLL("kernel32", use_last_error=True)
PSAPI = ctypes.WinDLL("psapi", use_last_error=True)
SIZE_T = ctypes.c_size_t
ULONG_PTR = ctypes.c_size_t
HANDLE = wintypes.HANDLE


class SecurityAttributes(ctypes.Structure):
    _fields_ = [("nLength", wintypes.DWORD), ("lpSecurityDescriptor", wintypes.LPVOID), ("bInheritHandle", wintypes.BOOL)]


class StartupInfo(ctypes.Structure):
    _fields_ = [
        ("cb", wintypes.DWORD), ("lpReserved", wintypes.LPWSTR), ("lpDesktop", wintypes.LPWSTR), ("lpTitle", wintypes.LPWSTR),
        ("dwX", wintypes.DWORD), ("dwY", wintypes.DWORD), ("dwXSize", wintypes.DWORD), ("dwYSize", wintypes.DWORD),
        ("dwXCountChars", wintypes.DWORD), ("dwYCountChars", wintypes.DWORD), ("dwFillAttribute", wintypes.DWORD),
        ("dwFlags", wintypes.DWORD), ("wShowWindow", wintypes.WORD), ("cbReserved2", wintypes.WORD),
        ("lpReserved2", ctypes.POINTER(ctypes.c_ubyte)), ("hStdInput", HANDLE), ("hStdOutput", HANDLE), ("hStdError", HANDLE),
    ]


class ProcessInformation(ctypes.Structure):
    _fields_ = [("hProcess", HANDLE), ("hThread", HANDLE), ("dwProcessId", wintypes.DWORD), ("dwThreadId", wintypes.DWORD)]


class StartupInfoEx(ctypes.Structure):
    _fields_ = [("StartupInfo", StartupInfo), ("lpAttributeList", ctypes.c_void_p)]


class BasicLimitInformation(ctypes.Structure):
    _fields_ = [
        ("PerProcessUserTimeLimit", ctypes.c_int64), ("PerJobUserTimeLimit", ctypes.c_int64), ("LimitFlags", wintypes.DWORD),
        ("MinimumWorkingSetSize", SIZE_T), ("MaximumWorkingSetSize", SIZE_T), ("ActiveProcessLimit", wintypes.DWORD),
        ("Affinity", ULONG_PTR), ("PriorityClass", wintypes.DWORD), ("SchedulingClass", wintypes.DWORD),
    ]


class IoCounters(ctypes.Structure):
    _fields_ = [(name, ctypes.c_uint64) for name in ("ReadOperationCount", "WriteOperationCount", "OtherOperationCount", "ReadTransferCount", "WriteTransferCount", "OtherTransferCount")]


class JobExtendedLimitInformation(ctypes.Structure):
    _fields_ = [
        ("BasicLimitInformation", BasicLimitInformation), ("IoInfo", IoCounters), ("ProcessMemoryLimit", SIZE_T),
        ("JobMemoryLimit", SIZE_T), ("PeakProcessMemoryUsed", SIZE_T), ("PeakJobMemoryUsed", SIZE_T),
    ]


class ProcessMemoryCountersEx(ctypes.Structure):
    _fields_ = [
        ("cb", wintypes.DWORD), ("PageFaultCount", wintypes.DWORD), ("PeakWorkingSetSize", SIZE_T), ("WorkingSetSize", SIZE_T),
        ("QuotaPeakPagedPoolUsage", SIZE_T), ("QuotaPagedPoolUsage", SIZE_T), ("QuotaPeakNonPagedPoolUsage", SIZE_T),
        ("QuotaNonPagedPoolUsage", SIZE_T), ("PagefileUsage", SIZE_T), ("PeakPagefileUsage", SIZE_T), ("PrivateUsage", SIZE_T),
    ]


class FileTime(ctypes.Structure):
    _fields_ = [("dwLowDateTime", wintypes.DWORD), ("dwHighDateTime", wintypes.DWORD)]


class SystemInfo(ctypes.Structure):
    _fields_ = [("wProcessorArchitecture", wintypes.WORD), ("wReserved", wintypes.WORD), ("dwPageSize", wintypes.DWORD), ("lpMinimumApplicationAddress", wintypes.LPVOID), ("lpMaximumApplicationAddress", wintypes.LPVOID), ("dwActiveProcessorMask", ULONG_PTR), ("dwNumberOfProcessors", wintypes.DWORD), ("dwProcessorType", wintypes.DWORD), ("dwAllocationGranularity", wintypes.DWORD), ("wProcessorLevel", wintypes.WORD), ("wProcessorRevision", wintypes.WORD)]


class ThreadEntry32(ctypes.Structure):
    _fields_ = [("dwSize", wintypes.DWORD), ("cntUsage", wintypes.DWORD), ("th32ThreadID", wintypes.DWORD), ("th32OwnerProcessID", wintypes.DWORD), ("tpBasePri", wintypes.LONG), ("tpDeltaPri", wintypes.LONG), ("dwFlags", wintypes.DWORD)]


class ProcessEntry32(ctypes.Structure):
    _fields_ = [("dwSize", wintypes.DWORD), ("cntUsage", wintypes.DWORD), ("th32ProcessID", wintypes.DWORD), ("th32DefaultHeapID", ULONG_PTR), ("th32ModuleID", wintypes.DWORD), ("cntThreads", wintypes.DWORD), ("th32ParentProcessID", wintypes.DWORD), ("pcPriClassBase", wintypes.LONG), ("dwFlags", wintypes.DWORD), ("szExeFile", wintypes.WCHAR * 260)]


def wincheck(ok: object, message: str) -> None:
    if not ok:
        raise OSError(ctypes.get_last_error(), message)


KERNEL.CreatePipe.argtypes = [ctypes.POINTER(HANDLE), ctypes.POINTER(HANDLE), ctypes.POINTER(SecurityAttributes), wintypes.DWORD]
KERNEL.CreatePipe.restype = wintypes.BOOL
KERNEL.SetHandleInformation.argtypes = [HANDLE, wintypes.DWORD, wintypes.DWORD]
KERNEL.SetHandleInformation.restype = wintypes.BOOL
KERNEL.CreateJobObjectW.argtypes = [ctypes.c_void_p, wintypes.LPCWSTR]
KERNEL.CreateJobObjectW.restype = HANDLE
KERNEL.SetInformationJobObject.argtypes = [HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD]
KERNEL.SetInformationJobObject.restype = wintypes.BOOL
KERNEL.AssignProcessToJobObject.argtypes = [HANDLE, HANDLE]
KERNEL.AssignProcessToJobObject.restype = wintypes.BOOL
KERNEL.CreateFileW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.POINTER(SecurityAttributes), wintypes.DWORD, wintypes.DWORD, HANDLE]
KERNEL.CreateFileW.restype = HANDLE
KERNEL.QueryInformationJobObject.argtypes = [HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(wintypes.DWORD)]
KERNEL.QueryInformationJobObject.restype = wintypes.BOOL
KERNEL.InitializeProcThreadAttributeList.argtypes = [ctypes.c_void_p, wintypes.DWORD, wintypes.DWORD, ctypes.POINTER(SIZE_T)]
KERNEL.InitializeProcThreadAttributeList.restype = wintypes.BOOL
KERNEL.UpdateProcThreadAttribute.argtypes = [ctypes.c_void_p, wintypes.DWORD, SIZE_T, ctypes.c_void_p, SIZE_T, ctypes.c_void_p, ctypes.POINTER(SIZE_T)]
KERNEL.UpdateProcThreadAttribute.restype = wintypes.BOOL
KERNEL.DeleteProcThreadAttributeList.argtypes = [ctypes.c_void_p]
KERNEL.DeleteProcThreadAttributeList.restype = None
KERNEL.CreateProcessW.argtypes = [wintypes.LPCWSTR, wintypes.LPWSTR, ctypes.c_void_p, ctypes.c_void_p, wintypes.BOOL, wintypes.DWORD, ctypes.c_void_p, wintypes.LPCWSTR, ctypes.c_void_p, ctypes.POINTER(ProcessInformation)]
KERNEL.CreateProcessW.restype = wintypes.BOOL
KERNEL.ResumeThread.argtypes = [HANDLE]
KERNEL.ResumeThread.restype = wintypes.DWORD
KERNEL.CloseHandle.argtypes = [HANDLE]
KERNEL.CloseHandle.restype = wintypes.BOOL
KERNEL.TerminateProcess.argtypes = [HANDLE, wintypes.UINT]
KERNEL.TerminateProcess.restype = wintypes.BOOL
KERNEL.WaitForSingleObject.argtypes = [HANDLE, wintypes.DWORD]
KERNEL.WaitForSingleObject.restype = wintypes.DWORD
KERNEL.GetExitCodeProcess.argtypes = [HANDLE, ctypes.POINTER(wintypes.DWORD)]
KERNEL.GetExitCodeProcess.restype = wintypes.BOOL
KERNEL.ReadFile.argtypes = [HANDLE, ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(wintypes.DWORD), ctypes.c_void_p]
KERNEL.ReadFile.restype = wintypes.BOOL
KERNEL.WriteFile.argtypes = [HANDLE, ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(wintypes.DWORD), ctypes.c_void_p]
KERNEL.WriteFile.restype = wintypes.BOOL
KERNEL.GetProcessTimes.argtypes = [HANDLE, ctypes.POINTER(FileTime), ctypes.POINTER(FileTime), ctypes.POINTER(FileTime), ctypes.POINTER(FileTime)]
KERNEL.GetProcessTimes.restype = wintypes.BOOL
KERNEL.GetSystemInfo.argtypes = [ctypes.POINTER(SystemInfo)]
KERNEL.GetSystemInfo.restype = None
KERNEL.GetProcessHandleCount.argtypes = [HANDLE, ctypes.POINTER(wintypes.DWORD)]
KERNEL.GetProcessHandleCount.restype = wintypes.BOOL
KERNEL.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
KERNEL.OpenProcess.restype = HANDLE
KERNEL.QueryFullProcessImageNameW.argtypes = [HANDLE, wintypes.DWORD, wintypes.LPWSTR, ctypes.POINTER(wintypes.DWORD)]
KERNEL.QueryFullProcessImageNameW.restype = wintypes.BOOL
KERNEL.IsProcessInJob.argtypes = [HANDLE, HANDLE, ctypes.POINTER(wintypes.BOOL)]
KERNEL.IsProcessInJob.restype = wintypes.BOOL
PSAPI.GetProcessMemoryInfo.argtypes = [HANDLE, ctypes.POINTER(ProcessMemoryCountersEx), wintypes.DWORD]
PSAPI.GetProcessMemoryInfo.restype = wintypes.BOOL
PSAPI.EnumProcessModulesEx.argtypes = [HANDLE, ctypes.POINTER(HANDLE), wintypes.DWORD, ctypes.POINTER(wintypes.DWORD), wintypes.DWORD]
PSAPI.EnumProcessModulesEx.restype = wintypes.BOOL
PSAPI.GetModuleBaseNameW.argtypes = [HANDLE, HANDLE, wintypes.LPWSTR, wintypes.DWORD]
PSAPI.GetModuleBaseNameW.restype = wintypes.DWORD
KERNEL.CreateToolhelp32Snapshot.argtypes = [wintypes.DWORD, wintypes.DWORD]
KERNEL.CreateToolhelp32Snapshot.restype = HANDLE
KERNEL.Thread32First.argtypes = [HANDLE, ctypes.POINTER(ThreadEntry32)]
KERNEL.Thread32First.restype = wintypes.BOOL
KERNEL.Thread32Next.argtypes = [HANDLE, ctypes.POINTER(ThreadEntry32)]
KERNEL.Thread32Next.restype = wintypes.BOOL
KERNEL.Process32FirstW.argtypes = [HANDLE, ctypes.POINTER(ProcessEntry32)]
KERNEL.Process32FirstW.restype = wintypes.BOOL
KERNEL.Process32NextW.argtypes = [HANDLE, ctypes.POINTER(ProcessEntry32)]
KERNEL.Process32NextW.restype = wintypes.BOOL


def filetime_value(value: FileTime) -> int:
    return (value.dwHighDateTime << 32) | value.dwLowDateTime


def host_page_size() -> int:
    info = SystemInfo()
    KERNEL.GetSystemInfo(ctypes.byref(info))
    if info.dwPageSize == 0:
        raise RuntimeError("Windows reported a zero page size")
    return info.dwPageSize


def process_counters(process: HANDLE, job: HANDLE, pid: int, include_thread_count: bool = True) -> dict[str, int | None]:
    memory = ProcessMemoryCountersEx()
    memory.cb = ctypes.sizeof(memory)
    wincheck(PSAPI.GetProcessMemoryInfo(process, ctypes.byref(memory), memory.cb), "GetProcessMemoryInfo")
    handles = wintypes.DWORD()
    wincheck(KERNEL.GetProcessHandleCount(process, ctypes.byref(handles)), "GetProcessHandleCount")
    created, exited, kernel, user = FileTime(), FileTime(), FileTime(), FileTime()
    wincheck(KERNEL.GetProcessTimes(process, ctypes.byref(created), ctypes.byref(exited), ctypes.byref(kernel), ctypes.byref(user)), "GetProcessTimes")
    job_info = JobExtendedLimitInformation()
    wincheck(KERNEL.QueryInformationJobObject(job, 9, ctypes.byref(job_info), ctypes.sizeof(job_info), None), "QueryInformationJobObject")
    return {
        "working_set_bytes": memory.WorkingSetSize,
        "peak_working_set_lifetime_bytes": memory.PeakWorkingSetSize,
        "private_commit_bytes": memory.PrivateUsage,
        "process_commit_charge_bytes": memory.PagefileUsage,
        "peak_process_commit_charge_lifetime_bytes": memory.PeakPagefileUsage,
        "job_commit_limit_bytes": job_info.JobMemoryLimit,
        "peak_job_commit_lifetime_bytes": job_info.PeakJobMemoryUsed,
        "handle_count": handles.value,
        "cpu_100ns": filetime_value(kernel) + filetime_value(user),
        "thread_count": thread_count(pid) if include_thread_count else None,
    }


def thread_count(pid: int) -> int:
    snapshot = KERNEL.CreateToolhelp32Snapshot(0x00000004, 0)
    if snapshot == HANDLE(-1).value:
        return -1
    count = 0
    entry = ThreadEntry32()
    entry.dwSize = ctypes.sizeof(entry)
    try:
        if KERNEL.Thread32First(snapshot, ctypes.byref(entry)):
            while True:
                if entry.th32OwnerProcessID == pid:
                    count += 1
                if not KERNEL.Thread32Next(snapshot, ctypes.byref(entry)):
                    break
    finally:
        KERNEL.CloseHandle(snapshot)
    return count


def loaded_modules(process: HANDLE) -> list[str]:
    modules = (HANDLE * 1024)()
    required = wintypes.DWORD()
    wincheck(PSAPI.EnumProcessModulesEx(process, modules, ctypes.sizeof(modules), ctypes.byref(required), 3), "EnumProcessModulesEx")
    count = min(required.value // ctypes.sizeof(HANDLE), len(modules))
    names: list[str] = []
    for module in modules[:count]:
        buffer = ctypes.create_unicode_buffer(512)
        if PSAPI.GetModuleBaseNameW(process, module, buffer, len(buffer)):
            names.append(buffer.value)
    return sorted(set(names), key=str.casefold)


def process_children(parent_pid: int, job: HANDLE) -> list[dict[str, int | str | bool | None]]:
    snapshot = KERNEL.CreateToolhelp32Snapshot(0x00000002, 0)
    if snapshot == HANDLE(-1).value:
        raise OSError(ctypes.get_last_error(), "CreateToolhelp32Snapshot(process census)")
    entries: list[tuple[int, int, str]] = []
    entry = ProcessEntry32()
    entry.dwSize = ctypes.sizeof(entry)
    try:
        if KERNEL.Process32FirstW(snapshot, ctypes.byref(entry)):
            while True:
                entries.append((entry.th32ProcessID, entry.th32ParentProcessID, entry.szExeFile))
                if not KERNEL.Process32NextW(snapshot, ctypes.byref(entry)):
                    break
    finally:
        KERNEL.CloseHandle(snapshot)
    descendants: list[dict[str, int | str | bool | None]] = []
    frontier = [parent_pid]
    visited = {parent_pid}
    while frontier:
        parent = frontier.pop()
        for pid, actual_parent, image in entries:
            if actual_parent != parent or pid in visited:
                continue
            visited.add(pid)
            frontier.append(pid)
            child: dict[str, int | str | bool | None] = {"pid": pid, "parent_pid": actual_parent, "image": image, "image_path": None, "in_gateway_job": None}
            handle = KERNEL.OpenProcess(0x1000, False, pid)
            if handle:
                try:
                    name_buffer = ctypes.create_unicode_buffer(1024)
                    name_length = wintypes.DWORD(len(name_buffer))
                    if KERNEL.QueryFullProcessImageNameW(handle, 0, name_buffer, ctypes.byref(name_length)):
                        child["image_path"] = name_buffer.value
                    in_job = wintypes.BOOL()
                    wincheck(KERNEL.IsProcessInJob(handle, job, ctypes.byref(in_job)), "IsProcessInJob(process-tree census)")
                    child["in_gateway_job"] = bool(in_job.value)
                finally:
                    KERNEL.CloseHandle(handle)
            descendants.append(child)
    return descendants


class JobProcess:
    def __init__(self, executable: Path, database: Path, writer: bool, scope: str, prefix: str, cwd: Path):
        self.job = KERNEL.CreateJobObjectW(None, None)
        wincheck(self.job, "CreateJobObjectW")
        limit = JobExtendedLimitInformation()
        limit.BasicLimitInformation.LimitFlags = 0x00000200 | 0x00002000  # JOB_MEMORY | KILL_ON_JOB_CLOSE
        limit.JobMemoryLimit = 256 * 1024 * 1024
        wincheck(KERNEL.SetInformationJobObject(self.job, 9, ctypes.byref(limit), ctypes.sizeof(limit)), "SetInformationJobObject")
        security = SecurityAttributes(ctypes.sizeof(SecurityAttributes), None, True)
        child_stdin_read, parent_stdin_write = HANDLE(), HANDLE()
        parent_stdout_read, child_stdout_write = HANDLE(), HANDLE()
        wincheck(KERNEL.CreatePipe(ctypes.byref(child_stdin_read), ctypes.byref(parent_stdin_write), ctypes.byref(security), 0), "CreatePipe(stdin)")
        wincheck(KERNEL.CreatePipe(ctypes.byref(parent_stdout_read), ctypes.byref(child_stdout_write), ctypes.byref(security), 0), "CreatePipe(stdout)")
        wincheck(KERNEL.SetHandleInformation(parent_stdin_write, 1, 0), "SetHandleInformation(stdin writer)")
        wincheck(KERNEL.SetHandleInformation(parent_stdout_read, 1, 0), "SetHandleInformation(stdout reader)")
        null_stderr = KERNEL.CreateFileW("NUL", 0x40000000, 0x00000001 | 0x00000002, ctypes.byref(security), 3, 0x80, None)
        wincheck(null_stderr, "open NUL stderr")
        args = [str(executable), "--database", str(database), "--policy", "writer" if writer else "read-only"]
        if writer:
            args += ["--write-scope-id", scope, "--write-resource-prefix", prefix]
        startup = StartupInfo()
        startup.cb = ctypes.sizeof(startup)
        startup.dwFlags = 0x00000100  # STARTF_USESTDHANDLES
        startup.hStdInput, startup.hStdOutput, startup.hStdError = child_stdin_read, child_stdout_write, null_stderr
        startup_ex = StartupInfoEx()
        startup_ex.StartupInfo = startup
        startup_ex.StartupInfo.cb = ctypes.sizeof(startup_ex)
        attribute_bytes = SIZE_T()
        KERNEL.InitializeProcThreadAttributeList(None, 1, 0, ctypes.byref(attribute_bytes))
        attribute_storage = ctypes.create_string_buffer(attribute_bytes.value)
        startup_ex.lpAttributeList = ctypes.cast(attribute_storage, ctypes.c_void_p)
        wincheck(KERNEL.InitializeProcThreadAttributeList(startup_ex.lpAttributeList, 1, 0, ctypes.byref(attribute_bytes)), "InitializeProcThreadAttributeList")
        inherited_handles = (HANDLE * 3)(child_stdin_read, child_stdout_write, null_stderr)
        wincheck(KERNEL.UpdateProcThreadAttribute(startup_ex.lpAttributeList, 0, 0x00020002, ctypes.byref(inherited_handles), ctypes.sizeof(inherited_handles), None, None), "UpdateProcThreadAttribute(handle allowlist)")
        info = ProcessInformation()
        command_line = ctypes.create_unicode_buffer(subprocess.list2cmdline(args))
        flags = 0x00000004 | 0x08000000 | 0x00080000  # suspended, no window, STARTUPINFOEX
        try:
            wincheck(KERNEL.CreateProcessW(str(executable), command_line, None, None, True, flags, None, str(cwd), ctypes.byref(startup_ex), ctypes.byref(info)), "CreateProcessW")
            wincheck(KERNEL.AssignProcessToJobObject(self.job, info.hProcess), "AssignProcessToJobObject (hard 256 MiB cap)")
            if KERNEL.ResumeThread(info.hThread) == 0xFFFFFFFF:
                raise OSError(ctypes.get_last_error(), "ResumeThread")
        except Exception:
            if info.hProcess:
                KERNEL.TerminateProcess(info.hProcess, 1)
                KERNEL.CloseHandle(info.hProcess)
            for handle in (child_stdin_read, parent_stdin_write, parent_stdout_read, child_stdout_write, null_stderr):
                if handle:
                    KERNEL.CloseHandle(handle)
            KERNEL.CloseHandle(self.job)
            raise
        finally:
            KERNEL.DeleteProcThreadAttributeList(startup_ex.lpAttributeList)
        KERNEL.CloseHandle(info.hThread)
        KERNEL.CloseHandle(child_stdin_read)
        KERNEL.CloseHandle(child_stdout_write)
        KERNEL.CloseHandle(null_stderr)
        self.process, self.pid = info.hProcess, info.dwProcessId
        self.stdin, self.stdout = parent_stdin_write, parent_stdout_read
        self.read_buffer = bytearray()
        self.next_id = 1

    def send_raw(self, data: bytes) -> None:
        view = memoryview(data)
        while view:
            written = wintypes.DWORD()
            chunk = bytes(view[: min(len(view), 64 * 1024)])
            buffer = ctypes.create_string_buffer(chunk)
            wincheck(KERNEL.WriteFile(self.stdin, buffer, len(chunk), ctypes.byref(written), None), "WriteFile(stdin)")
            if written.value <= 0:
                raise RuntimeError("WriteFile made no progress")
            view = view[written.value:]

    def read_line(self, max_bytes: int = 1_048_576) -> bytes:
        while True:
            newline = self.read_buffer.find(b"\n")
            if newline >= 0:
                if newline > max_bytes:
                    raise RuntimeError("server response exceeded 1 MiB")
                line = bytes(self.read_buffer[:newline])
                del self.read_buffer[: newline + 1]
                return line
            if len(self.read_buffer) > max_bytes:
                raise RuntimeError("server response exceeded 1 MiB")
            block = ctypes.create_string_buffer(8192)
            read = wintypes.DWORD()
            ok = KERNEL.ReadFile(self.stdout, block, len(block), ctypes.byref(read), None)
            if not ok or read.value == 0:
                raise RuntimeError("gateway closed stdout before a complete response")
            self.read_buffer.extend(block.raw[: read.value])

    def rpc(self, method: str, params: dict | None = None, timeout: float = 15.0) -> tuple[dict, int]:
        request_id = self.next_id
        self.next_id += 1
        request = {"jsonrpc": "2.0", "id": request_id, "method": method}
        if params is not None:
            request["params"] = params
        started = time.perf_counter_ns()
        request_bytes = json.dumps(request, ensure_ascii=False, separators=(",", ":")).encode("utf-8") + b"\n"
        self.send_raw(request_bytes)
        timer = threading.Timer(timeout, self.kill)
        timer.daemon = True
        timer.start()
        try:
            response_bytes = self.read_line()
            response = json.loads(response_bytes)
        finally:
            timer.cancel()
        self.last_request_bytes = len(request_bytes)
        self.last_response_bytes = len(response_bytes) + 1
        return response, time.perf_counter_ns() - started

    def notify_initialized(self) -> None:
        self.send_raw(b'{"jsonrpc":"2.0","method":"notifications/initialized"}\n')

    def call(self, name: str, arguments: dict, timeout: float = 15.0) -> tuple[dict, int]:
        return self.rpc("tools/call", {"name": name, "arguments": arguments}, timeout)

    def sample(self, phase: str, include_thread_count: bool = True) -> dict:
        result = process_counters(self.process, self.job, self.pid, include_thread_count)
        result.update({"event": "sample", "phase": phase, "time_ns": time.perf_counter_ns()})
        return result

    def kill(self) -> None:
        KERNEL.TerminateProcess(self.process, 124)

    def close_input(self) -> None:
        if self.stdin:
            KERNEL.CloseHandle(self.stdin)
            self.stdin = None

    def wait(self, seconds: float = 8.0) -> int:
        wait_ms = int(seconds * 1000)
        if KERNEL.WaitForSingleObject(self.process, wait_ms) != 0:
            self.kill()
            KERNEL.WaitForSingleObject(self.process, 3000)
            raise TimeoutError("gateway did not exit after stdin EOF")
        code = wintypes.DWORD()
        wincheck(KERNEL.GetExitCodeProcess(self.process, ctypes.byref(code)), "GetExitCodeProcess")
        return code.value

    def close(self) -> None:
        self.close_input()
        if self.process:
            KERNEL.CloseHandle(self.process)
            self.process = None
        if self.stdout:
            KERNEL.CloseHandle(self.stdout)
            self.stdout = None
        if self.job:
            KERNEL.CloseHandle(self.job)
            self.job = None


class Sampler:
    def __init__(self, gateway: JobProcess, output: Path):
        self.gateway = gateway
        self.output = output
        self.phase = "launch"
        self.lock = threading.Lock()
        self.stop_event = threading.Event()
        self.rows: list[dict] = []
        self.thread = threading.Thread(target=self._run, name="gateway-resource-sampler", daemon=True)

    def start(self) -> None:
        self.thread.start()

    def set_phase(self, phase: str) -> None:
        with self.lock:
            self.phase = phase
        self.record_boundary(phase)

    def record_boundary(self, phase: str) -> None:
        try:
            row = self.gateway.sample(phase)
            row["event"] = "phase_boundary"
            self.rows.append(row)
        except OSError:
            pass

    def _run(self) -> None:
        period_ns = 100_000_000
        next_sample_ns = time.perf_counter_ns()
        sample_index = 0
        while True:
            next_sample_ns += period_ns
            delay = max(0.0, (next_sample_ns - time.perf_counter_ns()) / 1_000_000_000)
            if self.stop_event.wait(delay):
                break
            with self.lock:
                phase = self.phase
            try:
                self.rows.append(self.gateway.sample(phase, include_thread_count=sample_index % 10 == 0))
            except OSError:
                break
            sample_index += 1
            if time.perf_counter_ns() > next_sample_ns:
                next_sample_ns = time.perf_counter_ns()

    def stop(self) -> None:
        self.stop_event.set()
        self.thread.join(timeout=2)
        with self.output.open("w", encoding="utf-8", newline="\n") as stream:
            for row in self.rows:
                stream.write(json.dumps(row, separators=(",", ":")) + "\n")


def expect_ok(response: dict, description: str) -> dict:
    if "error" in response:
        raise RuntimeError(f"{description}: JSON-RPC error {response['error']}")
    result = response.get("result")
    if not isinstance(result, dict):
        raise RuntimeError(f"{description}: malformed MCP result")
    return result


def tool_data(response: dict, description: str, *, error_code: str | None = None) -> dict:
    result = expect_ok(response, description)
    structured = result.get("structuredContent", {})
    if error_code:
        actual = structured.get("error", {}).get("code")
        if not result.get("isError") or actual != error_code:
            raise RuntimeError(f"{description}: expected tool error {error_code}; got {result}")
        return structured["error"]
    if result.get("isError"):
        raise RuntimeError(f"{description}: unexpected tool error {structured}")
    return structured.get("data", {})


def handshake(client: JobProcess) -> list[str]:
    response, _ = client.rpc("initialize", {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "bc1-03-independent-supervisor", "version": "1"}})
    result = expect_ok(response, "initialize")
    if result.get("protocolVersion") != "2025-11-25" or set(result.get("capabilities", {})) != {"tools"}:
        raise RuntimeError("protocol handshake/capability mismatch")
    client.notify_initialized()
    response, _ = client.rpc("tools/list", {})
    names = [tool["name"] for tool in expect_ok(response, "tools/list")["tools"]]
    expected = ["resource_get", "revision_get", "payload_read", "relation_trace", "generation_inspect", "coordinate_resolve", "changeset_apply", "system_status"]
    if names != expected:
        raise RuntimeError(f"tool list mismatch: {names}")
    return names


def rpc_tool(client: JobProcess, name: str, args: dict, description: str, *, expected_error: str | None = None) -> tuple[dict, int]:
    response, elapsed = client.call(name, args)
    return tool_data(response, description, error_code=expected_error), elapsed


def payload_args(resource: str, revision: str, mode: str, offset: str, length: int) -> dict:
    return {"reference": {"resource_id": resource, "revision_id": revision}, "mode": mode, "ranges": [{"offset": offset, "length": length}]}


def gateway_mutation() -> dict:
    return {
        "scope_id": "bc1-03-interruption", "operation_class": "resource_revision_publish",
        "change": {
            "commit_id": "gateway-interrupted-commit", "idempotency_key": "gateway-interrupted-key",
            "resources": [{"resource_id": "interrupted:resource", "expected_current": None, "revision": {"revision_id": "interrupted:revision-1", "format_id": "application/octet-stream", "schema_id": "bc1-03-interruption/v1", "payload_hex": "00ff01002a"}}],
            "relations": [],
        },
        "expected_heads": [{"resource_id": "interrupted:resource", "current_revision_id": None}],
    }


def external_restore_check(gateway: Path, fixture_tool: Path, fixture_db: Path, root: Path) -> dict:
    backup = root / "supported-backup.sqlite"
    restored = root / "restored-mcp.sqlite"
    for path in (restored, Path(str(restored) + "-wal"), Path(str(restored) + "-shm")):
        path.unlink(missing_ok=True)
    backup.unlink(missing_ok=True)
    result = subprocess.run([str(fixture_tool.resolve()), "--backup", str(fixture_db.resolve()), str(backup)], capture_output=True, text=True, timeout=60, check=True)
    shutil.copyfile(backup, restored)
    client = JobProcess(gateway, restored, False, "", "", root)
    try:
        handshake(client)
        resource, _ = rpc_tool(client, "resource_get", {"resource_id": "fixture:text-4k"}, "restored resource")
        coordinate, _ = rpc_tool(client, "coordinate_resolve", {"generation": {"resource_id": "fixture:generation-4k", "revision_id": "generation-4k-r1"}, "ordinals": [0], "mode": "current_only"}, "restored coordinate")
        payload, _ = rpc_tool(client, "payload_read", payload_args("fixture:text-4k", "rev-text-4k", "ordinary_range", "0", 4), "restored payload")
        if resource.get("resource", {}).get("current_revision_id") != "rev-text-4k" or coordinate.get("coordinates", [{}])[0].get("source_bytes_hex") != "c3a9" or payload.get("ranges_hex") != ["c3a90d0a"]:
            raise RuntimeError("restored MCP identity, coordinate, or byte receipt mismatched")
        client.close_input()
        if client.wait() != 0:
            raise RuntimeError("restored gateway did not shut down cleanly")
    finally:
        client.close()

    import sqlite3
    corrupt = root / "corrupt-representation.sqlite"
    copy_clean_database(fixture_db, corrupt)
    with sqlite3.connect(corrupt) as connection:
        connection.execute("DROP TRIGGER payload_immutable_update")
        connection.execute("UPDATE payload SET bytes=zeroblob(byte_length) WHERE payload_id=(SELECT payload_id FROM revision WHERE resource_id=? AND revision_id=?)", ("fixture:representation-4k", "representation-4k-r1"))
        connection.execute("CREATE TRIGGER payload_immutable_update BEFORE UPDATE ON payload BEGIN SELECT RAISE(ABORT, 'payload is immutable'); END")
        connection.commit()
    client = JobProcess(gateway, corrupt, False, "", "", root)
    try:
        handshake(client)
        corruption, _ = rpc_tool(client, "generation_inspect", {"generation": {"resource_id": "fixture:generation-4k", "revision_id": "generation-4k-r1"}}, "corrupt representation inspection")
        if corruption.get("validity", {}).get("state") != "INVALID":
            raise RuntimeError(f"corrupt representation was not classified INVALID: {corruption}")
        wrong_generation = client.call("generation_inspect", {"generation": {"resource_id": "fixture:generation-4k", "revision_id": "generation-1m-r1"}})[0]
        if wrong_generation.get("result", {}).get("isError") is not True:
            raise RuntimeError("generation identity mismatch was not refused")
        client.close_input()
        if client.wait() != 0:
            raise RuntimeError("corruption-probe gateway did not shut down cleanly")
    finally:
        client.close()
    return {
        "supported_backup_receipt": json.loads(result.stdout),
        "backup_bytes": backup.stat().st_size,
        "restored_database_sha256": sha256_file(restored),
        "restored_mcp_resource_coordinate_payload": "PASS",
        "corrupt_representation": {"expected": "INVALID", "observed": corruption["validity"]["state"], "result": "PASS"},
        "wrong_generation_identity": "REFUSED",
        "corrupt_fixture_sha256": sha256_file(corrupt),
    }


def interruption_check(gateway: Path, interruption_tool: Path, fixture_db: Path, root: Path, stage: str) -> dict:
    path = root / f"interruption-{stage}.sqlite"
    copy_clean_database(fixture_db, path)
    child = subprocess.run([str(interruption_tool.resolve()), stage, str(path)], capture_output=True, text=True, timeout=60)
    if child.returncode == 0:
        raise RuntimeError(f"interruption child unexpectedly exited successfully at {stage}")
    client = JobProcess(gateway, path, True, "bc1-03-interruption", "interrupted:", root)
    try:
        handshake(client)
        mutation = gateway_mutation()
        response, _ = client.call("changeset_apply", mutation)
        data = tool_data(response, f"external retry after {stage}")
        receipt = data.get("receipt", {})
        expected_replay = stage == "after-commit-before-ack"
        if receipt.get("replayed") is not expected_replay:
            raise RuntimeError(f"interruption retry receipt mismatch at {stage}: {receipt}")
        resource, _ = rpc_tool(client, "resource_get", {"resource_id": "interrupted:resource"}, "interruption recovery resource")
        payload, _ = rpc_tool(client, "payload_read", payload_args("interrupted:resource", "interrupted:revision-1", "ordinary_range", "0", 5), "interruption recovery bytes")
        if resource.get("resource", {}).get("current_revision_id") != "interrupted:revision-1" or payload.get("ranges_hex") != ["00ff01002a"]:
            raise RuntimeError(f"interruption recovery state mismatch at {stage}")
        client.close_input()
        if client.wait() != 0:
            raise RuntimeError(f"gateway did not shut down after interruption recovery {stage}")
    finally:
        client.close()
    return {"stage": stage, "child_exit_code_nonzero": child.returncode, "gateway_retry_replayed": receipt.get("replayed"), "external_state_and_payload": "PASS", "database_sha256_after_recovery": sha256_file(path)}


def resource_mutation(scope: str, resource: str, revision: str, key: str, commit: str, payload_hex: str) -> dict:
    return {
        "scope_id": scope,
        "operation_class": "resource_revision_publish",
        "change": {
            "commit_id": commit,
            "idempotency_key": key,
            "resources": [{"resource_id": resource, "expected_current": None, "revision": {"revision_id": revision, "format_id": "application/octet-stream", "schema_id": "harness/v1", "payload_hex": payload_hex}}],
            "relations": [],
        },
        "expected_heads": [{"resource_id": resource, "current_revision_id": None}],
    }


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def copy_clean_database(source: Path, destination: Path) -> str:
    for suffix in ("-wal", "-shm"):
        sidecar = Path(str(source) + suffix)
        if sidecar.exists() and sidecar.stat().st_size:
            raise RuntimeError(f"fixture still has a nonempty SQLite sidecar: {sidecar}")
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.unlink(missing_ok=True)
    for suffix in ("-wal", "-shm"):
        Path(str(destination) + suffix).unlink(missing_ok=True)
    shutil.copyfile(source, destination)
    return sha256_file(destination)


def run_one(executable: Path, native_probe: Path, fixture_db: Path, root: Path, run_name: str, run_index: int) -> dict:
    db_path = root / f"{run_name}-run-{run_index}.sqlite"
    fixture_sha = copy_clean_database(fixture_db, db_path)
    native_db = root / f"{run_name}-native-{run_index}.sqlite"
    native_sha = copy_clean_database(fixture_db, native_db)
    if native_sha != fixture_sha:
        raise RuntimeError("native and MCP comparison databases are not byte-identical at start")
    native_process = subprocess.run([str(native_probe.resolve()), str(native_db.resolve()), str(run_index)], capture_output=True, text=True, timeout=60, check=True)
    native_result = json.loads(native_process.stdout)
    native_db.unlink(missing_ok=True)
    for suffix in ("-wal", "-shm"):
        Path(str(native_db) + suffix).unlink(missing_ok=True)
    client = JobProcess(executable, db_path, True, "bc1-03-local-fixture", "fixture:", root)
    series_path = root / f"{run_name}-run-{run_index}-memory.jsonl"
    sampler = Sampler(client, series_path)
    sampler.start()
    phase_latencies: dict[str, int] = {}
    sqlite_snapshots: dict[str, dict] = {}
    regular_latencies: list[int] = []
    matched_latencies: dict[str, list[int]] = {name: [] for name in ("resource_get", "revision_get", "range_verified_16m", "relation_trace", "coordinate_resolve_64", "system_status")}
    matched_wire_sizes: dict[str, list[dict[str, int]]] = {name: [] for name in matched_latencies}
    stress_latencies: list[int] = []
    slow_memory: dict | None = None
    module_names: list[str] = []
    try:
        def capture_sqlite(phase: str) -> None:
            status, elapsed = rpc_tool(client, "system_status", {}, f"SQLite snapshot {phase}")
            sqlite_snapshots[phase] = {
                "latency_ns": elapsed,
                "sqlite_memory": status.get("sqlite_memory"),
                "sqlite_settings": status.get("sqlite_settings"),
                "persistent_footprint": status.get("persistent_footprint"),
                "transport_memory": status.get("transport_memory"),
            }
            row = client.sample(phase)
            row.update({"event": "sqlite_snapshot", "sqlite": sqlite_snapshots[phase]})
            sampler.rows.append(row)

        sampler.set_phase("initialize")
        response, elapsed = client.rpc("initialize", {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "independent-probe", "version": "1"}})
        expect_ok(response, "initialize")
        phase_latencies["initialize"] = elapsed
        client.notify_initialized()
        sampler.set_phase("tool_discovery")
        response, elapsed = client.rpc("tools/list", {})
        names = [tool["name"] for tool in expect_ok(response, "tools/list")["tools"]]
        if len(names) != 8:
            raise RuntimeError("expected exactly eight exposed tools")
        phase_latencies["tools_list"] = elapsed
        capture_sqlite("database_open_initialized")

        sampler.set_phase("first_resource_get")
        _, phase_latencies["first_resource_get"] = rpc_tool(client, "resource_get", {"resource_id": "fixture:text-4k"}, "first resource metadata")
        capture_sqlite("after_first_resource_get")
        sampler.set_phase("first_revision_get")
        _, phase_latencies["first_revision_get"] = rpc_tool(client, "revision_get", {"reference": {"resource_id": "fixture:text-4k", "revision_id": "rev-text-4k"}}, "first revision metadata")
        sampler.set_phase("first_payload_read")
        payload, phase_latencies["first_payload_read"] = rpc_tool(client, "payload_read", payload_args("fixture:text-4k", "rev-text-4k", "ordinary_range", "0", 4), "first text range")
        if payload.get("ranges_hex") != ["c3a90d0a"]:
            raise RuntimeError(f"UTF-8/CRLF fixture bytes mismatch: {payload.get('ranges_hex')}")
        capture_sqlite("after_first_payload_read")
        sampler.set_phase("first_coordinate_resolve")
        _, phase_latencies["first_coordinate_resolve"] = rpc_tool(client, "coordinate_resolve", {"generation": {"resource_id": "fixture:generation-4k", "revision_id": "generation-4k-r1"}, "ordinals": [0], "mode": "current_only"}, "first coordinate")
        capture_sqlite("after_first_coordinate_resolve")
        sampler.set_phase("first_authorized_mutation")
        op = resource_mutation("bc1-03-local-fixture", f"fixture:phase-run-{run_index}", f"phase-run-{run_index}-r1", f"phase-run-{run_index}-key", f"phase-run-{run_index}-commit", "676f")
        _, phase_latencies["first_authorized_mutation"] = rpc_tool(client, "changeset_apply", op, "first authorized mutation")
        capture_sqlite("after_first_authorized_mutation")

        sampler.set_phase("initialized_idle_5s")
        time.sleep(5.1)
        sampler.record_boundary("initialized_idle_complete")
        capture_sqlite("initialized_idle_end")

        sampler.set_phase("ordinary_1000_small")
        for index in range(1000):
            _, elapsed = rpc_tool(client, "resource_get", {"resource_id": "fixture:text-4k"}, "ordinary resource_get")
            regular_latencies.append(elapsed)
            if index < 100:
                matched_latencies["resource_get"].append(elapsed)
                matched_wire_sizes["resource_get"].append({"request_bytes": client.last_request_bytes, "response_bytes": client.last_response_bytes})
        sampler.record_boundary("ordinary_1000_complete")
        sampler.set_phase("ordinary_recovery_5s")
        time.sleep(5.1)
        sampler.record_boundary("ordinary_recovery_complete")
        capture_sqlite("ordinary_recovery_end")

        sampler.set_phase("matched_native_mcp_comparison")
        for _ in range(100):
            _, elapsed = rpc_tool(client, "revision_get", {"reference": {"resource_id": "fixture:text-4k", "revision_id": "rev-text-4k"}}, "matched revision_get")
            matched_latencies["revision_get"].append(elapsed)
            matched_wire_sizes["revision_get"].append({"request_bytes": client.last_request_bytes, "response_bytes": client.last_response_bytes})
        for _ in range(3):
            _, elapsed = rpc_tool(client, "payload_read", payload_args("fixture:binary-16m", "rev-binary-16m", "verified_blob_batch", "0", 128 * 1024), "matched verified 16 MiB range")
            matched_latencies["range_verified_16m"].append(elapsed)
            matched_wire_sizes["range_verified_16m"].append({"request_bytes": client.last_request_bytes, "response_bytes": client.last_response_bytes})
        for _ in range(100):
            _, elapsed = rpc_tool(client, "relation_trace", {"reference": {"resource_id": "fixture:text-4k", "revision_id": "rev-text-4k"}, "direction": "outgoing", "limit": 32}, "matched relation_trace")
            matched_latencies["relation_trace"].append(elapsed)
            matched_wire_sizes["relation_trace"].append({"request_bytes": client.last_request_bytes, "response_bytes": client.last_response_bytes})
        for _ in range(3):
            _, elapsed = rpc_tool(client, "coordinate_resolve", {"generation": {"resource_id": "fixture:generation-4k", "revision_id": "generation-4k-r1"}, "ordinals": list(range(64)), "mode": "current_only"}, "matched coordinate_resolve 64")
            matched_latencies["coordinate_resolve_64"].append(elapsed)
            matched_wire_sizes["coordinate_resolve_64"].append({"request_bytes": client.last_request_bytes, "response_bytes": client.last_response_bytes})
        for _ in range(100):
            _, elapsed = rpc_tool(client, "system_status", {}, "matched system_status")
            matched_latencies["system_status"].append(elapsed)
            matched_wire_sizes["system_status"].append({"request_bytes": client.last_request_bytes, "response_bytes": client.last_response_bytes})

        sampler.set_phase("stress_payload_size_probes")
        for resource, revision, length in [
            ("fixture:text-4k", "rev-text-4k", 4096),
            ("fixture:text-1m", "rev-text-1m", 128 * 1024),
            ("fixture:binary-16m", "rev-binary-16m", 128 * 1024),
        ]:
            _, elapsed = rpc_tool(client, "payload_read", payload_args(resource, revision, "verified_blob_batch", "0", length), f"verified payload probe {length}")
            stress_latencies.append(elapsed)
        _, maximum_generation_inspection = rpc_tool(client, "generation_inspect", {"generation": {"resource_id": "fixture:generation-16m", "revision_id": "generation-16m-r1"}}, "maximum admitted 256-entry 16 MiB generation")
        _, maximum_generation_resolution = rpc_tool(client, "coordinate_resolve", {"generation": {"resource_id": "fixture:generation-16m", "revision_id": "generation-16m-r1"}, "ordinals": list(range(64)), "mode": "current_only"}, "maximum admitted source coordinate batch")
        phase_latencies["maximum_generation_inspect_256_16m"] = maximum_generation_inspection
        phase_latencies["maximum_generation_resolve_64_16m"] = maximum_generation_resolution
        for cycle in range(20):
            _, elapsed = rpc_tool(client, "payload_read", payload_args("fixture:text-4k", "rev-text-4k", "ordinary_range", "0", 4096), f"stress small cycle {cycle}")
            stress_latencies.append(elapsed)
            _, elapsed = rpc_tool(client, "payload_read", payload_args("fixture:binary-16m", "rev-binary-16m", "ordinary_range", "0", 128 * 1024), f"stress maximum cycle {cycle}")
            stress_latencies.append(elapsed)

        # Trigger real stdout backpressure with a 256 KiB wire reply, then queue
        # only small client frames in the OS pipe while deliberately not reading.
        sampler.set_phase("slow_reader_blocked")
        large_request = {"jsonrpc": "2.0", "id": 50000, "method": "tools/call", "params": {"name": "payload_read", "arguments": payload_args("fixture:binary-16m", "rev-binary-16m", "ordinary_range", "0", 128 * 1024)}}
        client.send_raw(json.dumps(large_request, separators=(",", ":")).encode() + b"\n")
        time.sleep(0.5)
        for request_id in range(50001, 50005):
            client.send_raw(json.dumps({"jsonrpc": "2.0", "id": request_id, "method": "ping", "params": {}}, separators=(",", ":")).encode() + b"\n")
        slow_memory = client.sample("slow_reader_stalled")
        replies = [json.loads(client.read_line()) for _ in range(5)]
        if [reply.get("id") for reply in replies] != list(range(50000, 50005)):
            raise RuntimeError("slow-reader backpressure lost or reordered a response")
        sampler.record_boundary("slow_reader_drained")
        capture_sqlite("after_slow_reader_drain")

        sampler.set_phase("admission_and_errors")
        malformed = b'{"jsonrpc":"2.0","id":70000,"method":"tools/list","method":"ping"}\n'
        client.send_raw(malformed)
        duplicate = json.loads(client.read_line())
        if duplicate.get("error", {}).get("code") != -32700:
            raise RuntimeError("duplicate-key JSON was not rejected as a parse error")
        client.send_raw(b"{broken}\n")
        malformed_response = json.loads(client.read_line())
        if malformed_response.get("error", {}).get("code") != -32700:
            raise RuntimeError("malformed JSON did not return a parse error")
        client.send_raw(b"x" * (1024 * 1024 + 1) + b"\n")
        oversized = json.loads(client.read_line())
        if oversized.get("error", {}).get("code") != -32600:
            raise RuntimeError("oversized frame was not refused")
        protocol_refusal, protocol_time = client.rpc("tools/call", {"name": "relation_trace", "arguments": {"reference": {"resource_id": "fixture:text-4k", "revision_id": "rev-text-4k"}, "direction": "incoming", "limit": 129}})
        if protocol_refusal.get("error", {}).get("code") != -32602:
            raise RuntimeError(f"excessive relation bound was not rejected as invalid params: {protocol_refusal}")
        phase_latencies["excessive_relation_limit"] = protocol_time
        coordinate_refusal, coordinate_time = client.rpc("tools/call", {"name": "coordinate_resolve", "arguments": {"generation": {"resource_id": "fixture:generation-4k", "revision_id": "generation-4k-r1"}, "ordinals": list(range(65)), "mode": "current_only"}})
        if coordinate_refusal.get("error", {}).get("code") != -32602:
            raise RuntimeError(f"excessive coordinate batch was not rejected as invalid params: {coordinate_refusal}")
        phase_latencies["excessive_coordinate_batch"] = coordinate_time
        large_payload = "00" * (256 * 1024 + 1)
        oversized_mutation = resource_mutation("bc1-03-local-fixture", "fixture:oversize", "oversize-r1", "oversize-key", "oversize-commit", large_payload)
        oversize_response, _ = client.call("changeset_apply", oversized_mutation)
        if "error" in oversize_response:
            if oversize_response["error"].get("code") != -32602 or "payload_hex" not in oversize_response["error"].get("message", ""):
                raise RuntimeError(f"oversized decoded mutation refusal was unexpected: {oversize_response}")
        else:
            tool_data(oversize_response, "oversized decoded mutation", error_code="LIMIT_EXCEEDED")

        overflow, _ = rpc_tool(client, "payload_read", payload_args("fixture:binary-16m", "rev-binary-16m", "ordinary_range", "18446744073709551615", 4), "overflow range", expected_error="BAD_RANGE")
        _, _ = rpc_tool(client, "revision_get", {"reference": {"resource_id": "fixture:missing", "revision_id": "absent"}}, "missing revision", expected_error="NOT_FOUND")
        _, _ = rpc_tool(client, "generation_inspect", {"generation": {"resource_id": "fixture:generation-4k", "revision_id": "generation-4k-r1"}}, "generation inspect")
        _, _ = rpc_tool(client, "generation_inspect", {"generation": {"resource_id": "fixture:generation-overflow-refusal", "revision_id": "generation-overflow-refusal-r1"}}, "oversized internal generation validation refusal", expected_error="LIMIT_EXCEEDED")
        _, _ = rpc_tool(client, "generation_inspect", {"generation": {"resource_id": "fixture:generation-source-overflow", "revision_id": "generation-source-overflow-r1"}}, "excessive source-byte internal validation refusal", expected_error="LIMIT_EXCEEDED")
        _, _ = rpc_tool(client, "coordinate_resolve", {"generation": {"resource_id": "fixture:generation-4k", "revision_id": "generation-4k-r1"}, "ordinals": list(range(64)), "mode": "current_only"}, "bounded 64 coordinate batch")

        # A source update invalidates the generation for current reads but leaves
        # its explicit historical interpretation available.
        stale_op = {
            "scope_id": "bc1-03-local-fixture", "operation_class": "resource_revision_publish",
            "change": {"commit_id": "fixture-source-update", "idempotency_key": "fixture-source-update-key", "resources": [{"resource_id": "fixture:text-4k", "expected_current": {"resource_id": "fixture:text-4k", "revision_id": "rev-text-4k"}, "revision": {"revision_id": "rev-text-4k-r2", "format_id": "text/utf-8", "schema_id": "fixture/v1", "payload_hex": "c3a90d0a" + "61" * (4096 - 4)}}], "relations": []},
            "expected_heads": [{"resource_id": "fixture:text-4k", "current_revision_id": "rev-text-4k"}],
        }
        rpc_tool(client, "changeset_apply", stale_op, "source revision update")
        _, _ = rpc_tool(client, "coordinate_resolve", {"generation": {"resource_id": "fixture:generation-4k", "revision_id": "generation-4k-r1"}, "ordinals": [0], "mode": "current_only"}, "stale generation refusal", expected_error="STALE")
        _, _ = rpc_tool(client, "coordinate_resolve", {"generation": {"resource_id": "fixture:generation-4k", "revision_id": "generation-4k-r1"}, "ordinals": [0], "mode": "historical_explicit"}, "explicit historical generation")

        status, _ = rpc_tool(client, "system_status", {}, "system status")
        transport_memory = status.get("transport_memory", {})
        if transport_memory.get("persistent_payload_snapshots") != 0 or transport_memory.get("queued_requests") != 0:
            raise RuntimeError(f"unexpected retained snapshot or application queue: {transport_memory}")
        module_names = loaded_modules(client.process)
        child_processes = process_children(client.pid, client.job)
        console_hosts = [item for item in child_processes if item["image"] == "conhost.exe" and str(item.get("image_path", "")).casefold().endswith("\\system32\\conhost.exe")]
        application_children = [item for item in child_processes if item not in console_hosts]
        if application_children:
            raise RuntimeError(f"gateway unexpectedly spawned application child processes: {application_children}")
        sampler.set_phase("post_stress_recovery_5s")
        time.sleep(5.1)
        sampler.record_boundary("post_stress_recovery_complete")
        capture_sqlite("post_stress_recovery_end")
        final_counters = process_counters(client.process, client.job, client.pid)
        sampler.stop()
        client.close_input()
        exit_code = client.wait()
        if exit_code != 0:
            raise RuntimeError(f"gateway exit code {exit_code}")
    finally:
        sampler.stop()
        client.close()

    samples = sampler.rows
    phase_rows: dict[str, list[dict]] = {}
    for row in samples:
        if row["event"] == "sample":
            phase_rows.setdefault(row["phase"], []).append(row)
    idle = phase_rows.get("initialized_idle_5s", [])
    post_idle = phase_rows.get("post_stress_recovery_5s", [])
    if len(idle) < 40 or len(post_idle) < 40:
        raise RuntimeError("one or both required five-second observations have fewer than 40 periodic samples")
    idle_median = {key: int(statistics.median(row[key] for row in idle)) for key in ("working_set_bytes", "private_commit_bytes")}
    recovered_median = {key: int(statistics.median(row[key] for row in post_idle)) for key in ("working_set_bytes", "private_commit_bytes")}
    maxima = {}
    for phase in ("initialized_idle_5s", "ordinary_1000_small", "stress_payload_size_probes", "slow_reader_blocked", "post_stress_recovery_5s"):
        rows = phase_rows.get(phase, [])
        maxima[phase] = {key: max((row[key] for row in rows), default=None) for key in ("working_set_bytes", "private_commit_bytes", "peak_job_commit_lifetime_bytes")}
    return {
        "run": run_index,
        "fixture_database_sha256": fixture_sha,
        "gateway_pid": client.pid,
        "job_commit_limit_enforced": 256 * 1024 * 1024,
        "job_process_only": True,
        "sampler_period_ms": 100,
        "phase_latencies_ns": phase_latencies,
        "sqlite_snapshots": sqlite_snapshots,
        "ordinary_resource_get_1000": latency_summary(regular_latencies),
        "matched_native_vs_mcp": {
            "native_dispatch_only": native_result,
            "mcp_round_trip_includes_client_json_parse": {key: latency_summary(value) for key, value in matched_latencies.items()},
            "wire_bytes": {key: {"count": len(value), "request_bytes": latency_summary([row["request_bytes"] for row in value]), "response_bytes": latency_summary([row["response_bytes"] for row in value])} for key, value in matched_wire_sizes.items()},
            "comparison_database_sha256": fixture_sha,
        },
        "stress_roundtrips": latency_summary(stress_latencies),
        "initialized_idle_median": idle_median,
        "post_workload_idle_median": recovered_median,
        "retained_increase_bytes": {key: recovered_median[key] - idle_median[key] for key in idle_median},
        "sampled_phase_maxima": maxima,
        "lifetime_counters_at_close": final_counters,
        "slow_reader_sample": slow_memory,
        "loaded_modules_after_max_workload": module_names,
        "direct_child_processes_after_max_workload": child_processes,
        "windows_console_host_processes_after_max_workload": console_hosts,
        "application_child_processes_after_max_workload": application_children,
        "application_queue_observed": 0,
        "persistent_snapshots_observed": 0,
        "timeseries_file": series_path.name,
    }


def latency_summary(samples: list[int]) -> dict[str, int]:
    ordered = sorted(samples)
    if not ordered:
        return {"count": 0}
    return {"count": len(ordered), "p50_ns": ordered[len(ordered) // 2], "p95_ns": ordered[min(len(ordered) - 1, (len(ordered) * 95 + 99) // 100 - 1)], "min_ns": ordered[0], "max_ns": ordered[-1]}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--gateway", type=Path, required=True)
    parser.add_argument("--native-probe", type=Path, required=True)
    parser.add_argument("--fixture-tool", type=Path, required=True)
    parser.add_argument("--interruption-tool", type=Path, required=True)
    parser.add_argument("--fixture-db", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--run-name", default="bc1-03")
    parser.add_argument("--runs", type=int, default=3)
    args = parser.parse_args()
    if args.runs != 3:
        raise SystemExit("The frozen measurement design requires exactly three fresh gateway runs.")
    args.out.mkdir(parents=True, exist_ok=True)
    if not all(path.is_file() for path in (args.gateway, args.native_probe, args.fixture_tool, args.interruption_tool, args.fixture_db)):
        raise SystemExit("gateway, native probe, fixture tool, interruption tool and representative fixture database must exist")
    boundary_receipts = {
        "restore_and_corruption": external_restore_check(args.gateway.resolve(), args.fixture_tool.resolve(), args.fixture_db.resolve(), args.out.resolve()),
        "interruption_before_commit": interruption_check(args.gateway.resolve(), args.interruption_tool.resolve(), args.fixture_db.resolve(), args.out.resolve(), "before-commit"),
        "interruption_after_commit_before_ack": interruption_check(args.gateway.resolve(), args.interruption_tool.resolve(), args.fixture_db.resolve(), args.out.resolve(), "after-commit-before-ack"),
    }
    boundary_path = args.out / f"{args.run_name}-boundary-receipts.json"
    boundary_path.write_text(json.dumps(boundary_receipts, indent=2) + "\n", encoding="utf-8")
    results = []
    progress_path = args.out / f"{args.run_name}-progress.json"
    for index in range(1, 4):
        try:
            result = run_one(args.gateway.resolve(), args.native_probe.resolve(), args.fixture_db.resolve(), args.out.resolve(), args.run_name, index)
        except Exception as error:
            failure = {
                "run_name": args.run_name,
                "failed_run_index": index,
                "status": "INCOMPLETE_PRESERVED",
                "error_type": type(error).__name__,
                "error": str(error),
                "boundary_receipts_file": boundary_path.name,
                "completed_runs": [item["run"] for item in results],
                "timeseries_file": f"{args.run_name}-run-{index}-memory.jsonl",
                "no_retry_performed": True,
            }
            (args.out / f"{args.run_name}-failure-run-{index}.json").write_text(json.dumps(failure, indent=2) + "\n", encoding="utf-8")
            progress_path.write_text(json.dumps({"status": "incomplete", "boundary_receipts": boundary_receipts, "runs": results, "failure": failure}, indent=2) + "\n", encoding="utf-8")
            raise
        results.append(result)
        progress_path.write_text(json.dumps({"status": "in_progress", "boundary_receipts": boundary_receipts, "runs": results}, indent=2) + "\n", encoding="utf-8")
    output = args.out / f"{args.run_name}-resource-summary.json"
    output.write_text(json.dumps({"created_utc": datetime.now(timezone.utc).isoformat(), "python_version": sys.version, "host_page_size_bytes": host_page_size(), "boundary_receipts": boundary_receipts, "runs": results}, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"summary": str(output), "runs": len(results), "status": "complete"}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

