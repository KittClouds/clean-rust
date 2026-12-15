"""Measure the pinned large CPU evaluator's startup without sending task data."""

from contextlib import closing
import ctypes
from ctypes import wintypes
import http.client
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import time

from check_public_evaluator_render_v05 import PINNED, file_sha, wait_for_listener


class Memory(ctypes.Structure):
    _fields_ = [("size", wintypes.DWORD), ("faults", wintypes.DWORD)] + [
        (field, ctypes.c_size_t) for field in (
            "peak_working", "working", "peak_paged", "paged", "peak_nonpaged",
            "nonpaged", "pagefile", "peak_pagefile", "private",
        )
    ]


class Io(ctypes.Structure):
    _fields_ = [(field, ctypes.c_ulonglong) for field in (
        "read_ops", "write_ops", "other_ops", "read_bytes", "write_bytes", "other_bytes",
    )]


def health(port, key):
    with closing(http.client.HTTPConnection("127.0.0.1", port, timeout=2)) as conn:
        conn.request("GET", "/health", headers={"Authorization": f"Bearer {key}"})
        with conn.getresponse() as response:
            data = response.read(8193)
            if len(data) > 8192:
                raise ValueError("HEALTH_RESPONSE_LIMIT")
            if response.status not in (200, 503):
                raise ValueError(f"HEALTH_HTTP_{response.status}")
            body = json.loads(data)
            return {"http": response.status, "progress": body.get("progress"), "status": body.get("status")}


def counters(pid):
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.OpenProcess.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.DWORD)
    kernel.OpenProcess.restype = wintypes.HANDLE
    kernel.CloseHandle.argtypes = (wintypes.HANDLE,)
    memory_info = ctypes.WinDLL("psapi", use_last_error=True).GetProcessMemoryInfo
    memory_info.argtypes = (wintypes.HANDLE, ctypes.POINTER(Memory), wintypes.DWORD)
    kernel.GetProcessIoCounters.argtypes = (wintypes.HANDLE, ctypes.POINTER(Io))
    kernel.GetProcessTimes.argtypes = (wintypes.HANDLE,) + (ctypes.POINTER(wintypes.FILETIME),) * 4
    handle = kernel.OpenProcess(0x0410, False, pid)
    if not handle:
        return {"counters_available": False}
    try:
        io, mem = Io(), Memory(size=ctypes.sizeof(Memory))
        stamps = tuple(wintypes.FILETIME() for _ in range(4))
        result = {}
        if memory_info(handle, ctypes.byref(mem), ctypes.sizeof(mem)):
            result.update(working_bytes=mem.working, private_bytes=mem.private, page_faults=mem.faults)
        if kernel.GetProcessIoCounters(handle, ctypes.byref(io)):
            result.update(read_bytes=io.read_bytes, read_ops=io.read_ops)
        if kernel.GetProcessTimes(handle, *(ctypes.byref(t) for t in stamps)):
            result["cpu_seconds"] = round(sum((t.dwHighDateTime << 32) + t.dwLowDateTime for t in stamps[2:]) / 1e7, 3)
        return result
    finally:
        kernel.CloseHandle(handle)


def main(out):
    out.mkdir()
    image, image_hash, model, model_hash = PINNED["large"]
    report = {"schema": "kammi.e012.large.cpu-startup-diagnostic.v1", "state": "INCOMPLETE",
              "image_sha256": image_hash, "model_sha256": model_hash, "sampled_route": "/health",
              "task_requests_sent": 0, "protected_inputs_opened": False,
              "script_sha256": file_sha(Path(__file__)), "samples": []}
    try:
        print("Hashing the pinned CPU diagnostic inputs", flush=True)
        if file_sha(image) != image_hash or file_sha(model) != model_hash:
            raise ValueError("MODEL_OR_RUNTIME_IDENTITY_MISMATCH")
        with socket.socket() as probe:
            probe.bind(("127.0.0.1", 0))
            port = probe.getsockname()[1]
        env = {name: os.environ[name] for name in ("SystemRoot", "WINDIR", "SYSTEMDRIVE") if name in os.environ}
        env.update(PATH=str(image.parent) + ";" + os.environ["SystemRoot"] + "\\System32", TEMP=str(out), TMP=str(out),
                   LLAMA_CACHE=str(out), CUDA_VISIBLE_DEVICES="-1")
        args = [str(image), "--model", str(model), "--alias", "e009-large-v5", "--host", "127.0.0.1",
                "--port", str(port), "--ctx-size", "4096", "--reasoning", "off", "--no-warmup",
                "--device", "none", "--n-gpu-layers", "0", "--offline", "--no-webui", "--log-verbosity", "5"]
        report["arguments"] = [*args[1:], "--api-key", "<ephemeral>"]
        key = secrets.token_hex(32)
        print("Sampling baseline startup for up to 210 seconds", flush=True)
        with (out / "startup.log").open("xb") as log:
            started = time.monotonic()
            process = subprocess.Popen([*args, "--api-key", key], cwd=out, env=env, stdin=subprocess.DEVNULL,
                                       stdout=log, stderr=subprocess.STDOUT, creationflags=subprocess.CREATE_NO_WINDOW)
            try:
                wait_for_listener(process, port)
                while time.monotonic() - started < 210:
                    result = health(port, key)
                    result.update(counters(process.pid), elapsed_seconds=round(time.monotonic() - started, 3),
                                  log_bytes=(out / "startup.log").stat().st_size)
                    report["samples"].append(result)
                    if result["http"] == 200:
                        report["state"] = "READY"
                        break
                    time.sleep(5)
                else:
                    report["state"] = "LOADING_AT_DEADLINE"
            finally:
                if process.poll() is None:
                    process.terminate()
                    process.wait(timeout=25)
    except (OSError, ValueError, RuntimeError, http.client.HTTPException, subprocess.SubprocessError) as error:
        report["failure_type"] = type(error).__name__
        report["state"] = "DIAGNOSTIC_REFUSED"
    finally:
        log_path = out / "startup.log"
        if log_path.is_file():
            report["startup_log_sha256"] = file_sha(log_path)
        with (out / "receipt.json").open("x", encoding="utf-8") as file:
            json.dump(report, file, indent=2)
            file.write("\n")
    print(report["state"], flush=True)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Pass one new public diagnostic directory.")
    main(Path(sys.argv[1]).resolve())
