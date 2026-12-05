"""Run one Stage B phase with the existing Win32 Job Object primitives (v04: scratch-scoped USERNAME/cache env)."""

from __future__ import annotations

import ctypes
from ctypes import wintypes
import importlib.util
import math
import msvcrt
import os
from pathlib import Path
import subprocess
import time


def read_platform_helper(path):
    spec = importlib.util.spec_from_file_location("stage_b_win32_job_primitives", path)
    helper = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(helper)
    return helper


def run_job(helper, command, work_dir, env, cpu_budget_ms, wall_budget_ms, memory_bytes=16 << 30):
    api = helper.kernel32
    terminate_process = api.TerminateProcess
    terminate_process.argtypes = [wintypes.HANDLE, wintypes.UINT]
    terminate_process.restype = wintypes.BOOL

    def checked(result, action):
        if not result:
            raise helper._win_error(action)

    job = api.CreateJobObjectW(None, None)
    checked(job, "CreateJobObjectW")
    proc = helper.PROCESS_INFORMATION()
    assigned = False
    limits = helper.JOBOBJECT_EXTENDED_LIMIT_INFORMATION()
    limits.BasicLimitInformation.LimitFlags = (
        helper.JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        | helper.JOB_OBJECT_LIMIT_JOB_TIME
        | helper.JOB_OBJECT_LIMIT_JOB_MEMORY
    )
    limits.BasicLimitInformation.PerJobUserTimeLimit.QuadPart = cpu_budget_ms * 10_000
    limits.JobMemoryLimit = memory_bytes

    def query(info_class, info):
        checked(api.QueryInformationJobObject(
            job, info_class, ctypes.byref(info), ctypes.sizeof(info), None
        ), "QueryInformationJobObject")
        return info

    def accounting():
        return query(helper.JobObjectBasicAccountingInformation, helper.JOBOBJECT_BASIC_ACCOUNTING_INFORMATION())

    def cpu_ms(info):
        return math.ceil((info.TotalUserTime.QuadPart + info.TotalKernelTime.QuadPart) / 10_000)

    try:
        checked(api.SetInformationJobObject(
            job, helper.JobObjectExtendedLimitInformation, ctypes.byref(limits), ctypes.sizeof(limits)
        ), "SetInformationJobObject")
        with (work_dir / "child.log").open("xb") as log, open(os.devnull, "rb") as null:
            startup = helper.STARTUPINFOW()
            startup.cb = ctypes.sizeof(startup)
            startup.dwFlags = helper.STARTF_USESTDHANDLES
            startup.hStdInput = msvcrt.get_osfhandle(null.fileno())
            startup.hStdOutput = startup.hStdError = msvcrt.get_osfhandle(log.fileno())
            for handle in (startup.hStdInput, startup.hStdOutput):
                os.set_handle_inheritable(handle, True)
            args = ctypes.create_unicode_buffer(subprocess.list2cmdline([str(value) for value in command]))
            environment = ctypes.create_unicode_buffer(
                "\0".join(f"{name}={env[name]}" for name in sorted(env, key=str.casefold)) + "\0\0"
            )
            checked(api.CreateProcessW(
                str(command[0]), args, None, None, True,
                helper.CREATE_SUSPENDED | helper.CREATE_UNICODE_ENVIRONMENT | 0x08000000,
                environment, str(work_dir), ctypes.byref(startup), ctypes.byref(proc),
            ), "CreateProcessW")
            for handle in (startup.hStdInput, startup.hStdOutput):
                os.set_handle_inheritable(handle, False)
            checked(api.AssignProcessToJobObject(job, proc.hProcess), "AssignProcessToJobObject")
            assigned = True
            started = time.monotonic()
            if api.ResumeThread(proc.hThread) == 0xFFFFFFFF:
                raise helper._win_error("ResumeThread")
            stop = None
            while True:
                wall_ms = math.ceil((time.monotonic() - started) * 1000)
                budget_now = accounting()
                if cpu_ms(budget_now) >= cpu_budget_ms:
                    stop = "CPU_BUDGET"
                    break
                if wall_ms >= wall_budget_ms:
                    stop = "WALL_BUDGET"
                    break
                result = api.WaitForSingleObject(proc.hProcess, min(50, wall_budget_ms - wall_ms))
                if result == helper.WAIT_OBJECT_0:
                    break
                if result != helper.WAIT_TIMEOUT:
                    raise helper._win_error("WaitForSingleObject")
            after_signal = accounting()
            if stop is None and after_signal.ActiveProcesses:
                settle_until = time.monotonic() + 0.1
                while after_signal.ActiveProcesses and time.monotonic() < settle_until:
                    time.sleep(0.005)
                    after_signal = accounting()
            if after_signal.ActiveProcesses:
                if stop is None:
                    stop = "LIVE_DESCENDANTS_AT_PHASE_EXIT"
                checked(api.TerminateJobObject(job, 124), "TerminateJobObject")
            deadline = time.monotonic() + 5
            final = accounting()
            while final.ActiveProcesses:
                if time.monotonic() >= deadline:
                    raise RuntimeError("Job teardown could not be verified")
                time.sleep(0.01)
                final = accounting()
            exit_code = wintypes.DWORD()
            checked(api.GetExitCodeProcess(proc.hProcess, ctypes.byref(exit_code)), "GetExitCodeProcess")
            peak = query(helper.JobObjectExtendedLimitInformation, helper.JOBOBJECT_EXTENDED_LIMIT_INFORMATION())
            return {
                "exit_code": exit_code.value,
                "wall_ms": math.ceil((time.monotonic() - started) * 1000),
                "cpu_ms": cpu_ms(final),
                "stop": stop,
                "peak_job_memory_bytes": int(peak.PeakJobMemoryUsed),
                "processes": final.TotalProcesses,
                "active_at_exit": final.ActiveProcesses,
            }
    finally:
        if proc.hProcess and not assigned:
            terminate_process(proc.hProcess, 1)
        api.CloseHandle(job)
        if proc.hThread:
            api.CloseHandle(proc.hThread)
        if proc.hProcess:
            api.CloseHandle(proc.hProcess)


def child_environment(python, scratch, gpu):
    windows = os.environ["SystemRoot"]
    env = {
        "SystemRoot": windows, "WINDIR": windows,
        "PATH": os.pathsep.join((str(python.parent), str(Path(windows) / "System32"))),
        "TEMP": str(scratch), "TMP": str(scratch),
        "USERNAME": os.environ.get("USERNAME", "stageb"),
        "USERPROFILE": str(scratch),
        "TORCHINDUCTOR_CACHE_DIR": str(scratch / "torchinductor"),
        "HF_HOME": str(scratch / "hf"),
        "HF_HUB_OFFLINE": "1", "TRANSFORMERS_OFFLINE": "1",
    }
    if not gpu:
        env["CUDA_VISIBLE_DEVICES"] = ""
    return env
