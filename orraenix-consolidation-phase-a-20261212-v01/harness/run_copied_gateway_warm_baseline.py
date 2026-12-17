import ctypes
import hashlib
import json
import os
import shutil
import socket
import struct
import subprocess
import threading
import time
import urllib.request
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(r"D:\orraenix-consolidation-phase-a-20261212-v01")
BIN = ROOT / "copy/bin/gateway.exe"
STORE = ROOT / "copy/LocalAppData/KammiHybridRuntime/fob01-operational"
MODEL = Path(r"D:\phoenix-models\embeddinggemma-300m-ONNX")
FIXTURE_ROOT = ROOT / "fixtures/library"
QUERY = "What computational bottlenecks did FOB-01 Package 04 resolve?"
REPEATS = 100
RUNS = 3


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def endpoint(port: int, payload=None, token=None, timeout=120):
    data = None if payload is None else json.dumps(payload).encode("utf-8")
    headers = {"Accept": "application/json"}
    if data is not None:
        headers["Content-Type"] = "application/json"
    if token is not None:
        headers["Authorization"] = "Bearer " + token
    request = urllib.request.Request(f"http://127.0.0.1:{port}/mcp/library/v1", data=data, headers=headers)
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return json.loads(response.read().decode("utf-8"))


class MemoryCounters(ctypes.Structure):
    _fields_ = [
        ("cb", ctypes.c_ulong), ("PageFaultCount", ctypes.c_ulong),
        ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
        ("PrivateUsage", ctypes.c_size_t),
    ]


def sample_memory(pid: int, stop: threading.Event, output: dict):
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    kernel.OpenProcess.restype = ctypes.c_void_p
    kernel.OpenProcess.argtypes = [ctypes.c_ulong, ctypes.c_bool, ctypes.c_ulong]
    kernel.CloseHandle.argtypes = [ctypes.c_void_p]
    psapi.GetProcessMemoryInfo.restype = ctypes.c_bool
    psapi.GetProcessMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(MemoryCounters), ctypes.c_ulong]
    handle = kernel.OpenProcess(0x0400, False, pid)
    if not handle:
        output["error"] = "OpenProcess failed"
        return
    try:
        counters = MemoryCounters()
        counters.cb = ctypes.sizeof(counters)
        while not stop.is_set():
            if psapi.GetProcessMemoryInfo(handle, ctypes.byref(counters), counters.cb):
                output["private_bytes_peak_sampled"] = max(output.get("private_bytes_peak_sampled", 0), int(counters.PrivateUsage))
                output["working_set_peak_sampled"] = max(output.get("working_set_peak_sampled", 0), int(counters.WorkingSetSize))
                output["os_peak_working_set_bytes"] = int(counters.PeakWorkingSetSize)
            time.sleep(0.1)
    finally:
        kernel.CloseHandle(handle)


def call_result(response):
    result = response.get("result", {})
    text = next((c.get("text", "") for c in result.get("content", []) if c.get("type") == "text"), "")
    return json.loads(text) if text else result.get("structuredContent", {})


def one_run(run_number: int):
    profile = ROOT / f"gateway-profile/run-{run_number}"
    profile.mkdir(parents=True, exist_ok=True)
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        port = s.getsockname()[1]
    before = sha256(STORE / "CURRENT.json")
    args = [
        str(BIN), "--bind", f"127.0.0.1:{port}", "--public-origin", f"http://127.0.0.1:{port}",
        "--data-dir", str(profile), "--enable-hybrid-runtime-exp", "--hybrid-store-dir", str(STORE),
        "--hybrid-model-dir", str(MODEL), "--library-root", f"synthetic={FIXTURE_ROOT}",
        "--no-default-phoenix-vault", "--no-v3-bridge", "--no-live-library",
        "--no-live-hybrid-refresh", "--live-no-reconcile-on-start", "--live-repo-root", str(FIXTURE_ROOT),
    ]
    p = subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, creationflags=subprocess.CREATE_NO_WINDOW)
    memory = {}
    stop = threading.Event()
    sampler = threading.Thread(target=sample_memory, args=(p.pid, stop, memory), daemon=True)
    sampler.start()
    try:
        healthy = False
        deadline = time.perf_counter() + 120
        while time.perf_counter() < deadline:
            if p.poll() is not None:
                raise RuntimeError(f"copied gateway process exited with {p.returncode}")
            try:
                request = urllib.request.Request(f"http://127.0.0.1:{port}/health", headers={"Accept": "application/json"})
                with urllib.request.urlopen(request, timeout=2) as response:
                    health = json.loads(response.read().decode("utf-8"))
                healthy = health.get("status") == "ok"
                if healthy:
                    break
            except Exception:
                time.sleep(0.2)
        if not healthy:
            raise TimeoutError("health endpoint did not become ready")
        token = (profile / "secrets/readonly_probe.token").read_text(encoding="utf-8").strip()
        listed = endpoint(port, {"jsonrpc": "2.0", "id": 1, "method": "tools/list"}, token)
        tool = next((t for t in listed.get("result", {}).get("tools", []) if t.get("name") == "library_search_hybrid_exp"), None)
        if tool is None:
            raise RuntimeError("read-only hybrid tool was not exposed")
        latencies = []
        normalized = []
        first_payload = None
        for i in range(REPEATS):
            start = time.perf_counter()
            response = endpoint(port, {
                "jsonrpc": "2.0", "id": i + 2, "method": "tools/call",
                "params": {"name": "library_search_hybrid_exp", "arguments": {"query": QUERY, "limit": 10, "fallback_fts5": False}},
            }, token)
            elapsed = (time.perf_counter() - start) * 1000
            payload = call_result(response)
            rows = [
                {"rank": h.get("rank"), "span_id": h.get("span_id"),
                 "score_bits": struct.pack(">d", h.get("final_score", 0.0)).hex(),
                 "content_sha256": h.get("content_sha256")}
                for h in payload.get("hits", [])
            ]
            sample = {"status": str(payload.get("status", "")).upper(), "hybrid_active": payload.get("hybrid_active"),
                      "backend": payload.get("actual_backend_used"), "fallback_used": payload.get("fallback_used"),
                      "generation_id": payload.get("generation_id"), "rows": rows}
            if i == 0:
                first_payload = {k: v for k, v in sample.items() if k != "rows"}
                first_payload["hit_count"] = len(rows)
            latencies.append(elapsed)
            normalized.append(sample)
        fingerprint = json.dumps(normalized[0], sort_keys=True, separators=(",", ":"))
        stable = all(json.dumps(x, sort_keys=True, separators=(",", ":")) == fingerprint for x in normalized)
        sorted_ms = sorted(latencies)
        percentile = lambda q: round(sorted_ms[min(len(sorted_ms) - 1, int((len(sorted_ms) - 1) * q))], 3)
        result = {
            "run": run_number,
            "pid": p.pid,
            "port": port,
            "binary_sha256": sha256(BIN),
            "generation_id": first_payload.get("generation_id"),
            "first_run_state": first_payload,
            "requests": REPEATS,
            "latency_ms": {"p50": percentile(0.50), "p95": percentile(0.95), "p99": percentile(0.99),
                           "min": round(sorted_ms[0], 3), "max": round(sorted_ms[-1], 3),
                           "mean": round(sum(sorted_ms) / len(sorted_ms), 3)},
            "throughput_per_second": round(1000 * len(latencies) / sum(latencies), 3),
            "replies_bitwise_stable_within_run": stable,
            "reference_rows": normalized[0]["rows"],
            "memory": memory,
            "tool_schema": tool.get("inputSchema"),
            "synthetic_read_only_identity": "isolated clone-local readonly_probe",
            "no_live_credentials_used": True,
        }
        if first_payload["status"] != "OK" or first_payload["hybrid_active"] is not True or first_payload["fallback_used"] is not False or not normalized[0]["rows"]:
            result["status"] = "FAIL"
        else:
            result["status"] = "PASS"
        return result
    finally:
        stop.set()
        sampler.join(timeout=2)
        if p.poll() is None:
            p.terminate()
            try:
                p.wait(timeout=10)
            except subprocess.TimeoutExpired:
                p.kill()
                p.wait(timeout=10)
        secret_dir = (profile / "secrets").resolve()
        if secret_dir.exists():
            if profile.resolve() not in secret_dir.parents:
                raise RuntimeError("refusing to remove secrets outside the isolated run profile")
            shutil.rmtree(secret_dir)
        (profile / "board.sqlite").unlink(missing_ok=True)
        (profile / "board.sqlite-shm").unlink(missing_ok=True)
        (profile / "board.sqlite-wal").unlink(missing_ok=True)


runs = []
pointer_before = sha256(STORE / "CURRENT.json")
for index in range(1, RUNS + 1):
    runs.append(one_run(index))

all_refs = [json.dumps(r["reference_rows"], sort_keys=True, separators=(",", ":")) for r in runs]
pointer_after = sha256(STORE / "CURRENT.json")
receipt = {
    "schema": "orraenix-consolidation/copied-gateway-warm-baseline-v1",
    "captured_utc": datetime.now(timezone.utc).isoformat(),
    "overall_status": "PASS" if all(r["status"] == "PASS" and r["replies_bitwise_stable_within_run"] for r in runs) and len(set(all_refs)) == 1 and pointer_before == pointer_after else "PARTIAL",
    "population": {"generation_id": runs[0]["generation_id"], "requests_per_run": REPEATS, "independent_runs": RUNS,
                    "query_mode": "hybrid TQ4", "fallback": False},
    "copy_current_pointer_hash_after": pointer_after,
    "copy_current_pointer_hash_before": pointer_before,
    "copy_current_pointer_unchanged": pointer_before == pointer_after,
    "runs": runs,
    "run_to_run_exact_results_match": len(set(all_refs)) == 1,
    "limitations": [
        "Warm-only latency is measured after one cold first request; first-request timing is retained in the separate exploratory receipt.",
        "Synthetic clone-local read-only credentials were generated and removed after each run.",
        "No live gateway, token, watcher, publication or source resolver was used.",
        "This covers one hybrid mode only; other modes require their own native probes.",
    ],
}
out = ROOT / "receipts/COPIED-GATEWAY-WARM-BASELINE-V01.json"
out.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(json.dumps({"receipt": str(out), "status": receipt["overall_status"],
                  "runs": [r["status"] for r in runs], "warm_p50_ms": [r["latency_ms"]["p50"] for r in runs],
                  "warm_p95_ms": [r["latency_ms"]["p95"] for r in runs],
                  "run_to_run_exact_results_match": receipt["run_to_run_exact_results_match"]}, indent=2))
