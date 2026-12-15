import ctypes
import hashlib
import json
import os
import shutil
import socket
import subprocess
import time
import urllib.request
import struct
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(r"D:\orraenix-consolidation-phase-a-20261212-v01")
BIN = ROOT / "copy/bin/gateway.exe"
PROFILE = ROOT / "gateway-profile"
FIXTURE_ROOT = ROOT / "fixtures/library"
STORE = ROOT / "copy/LocalAppData/KammiHybridRuntime/fob01-operational"
MODEL = Path(r"D:\phoenix-models\embeddinggemma-300m-ONNX")
PORT = 4198
BASE = f"http://127.0.0.1:{PORT}"
QUERY = "What computational bottlenecks did FOB-01 Package 04 resolve?"


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def http_json(url: str, payload=None, token=None, timeout=120):
    data = None if payload is None else json.dumps(payload).encode("utf-8")
    headers = {"Accept": "application/json"}
    if data is not None:
        headers["Content-Type"] = "application/json"
    if token is not None:
        headers["Authorization"] = "Bearer " + token
    req = urllib.request.Request(url, data=data, headers=headers)
    with urllib.request.urlopen(req, timeout=timeout) as response:
        return json.loads(response.read().decode("utf-8"))


def image_path(pid: int) -> str:
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    handle = kernel32.OpenProcess(0x1000, False, pid)
    if not handle:
        raise OSError(ctypes.get_last_error(), "OpenProcess failed")
    try:
        buf = ctypes.create_unicode_buffer(32768)
        size = ctypes.c_ulong(len(buf))
        if not kernel32.QueryFullProcessImageNameW(handle, 0, buf, ctypes.byref(size)):
            raise OSError(ctypes.get_last_error(), "QueryFullProcessImageNameW failed")
        return buf.value
    finally:
        kernel32.CloseHandle(handle)


PROFILE.mkdir(parents=True, exist_ok=True)
FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
before_pointer = sha256(STORE / "CURRENT.json")
with socket.socket() as s:
    s.bind(("127.0.0.1", PORT))

args = [
    str(BIN),
    "--bind", f"127.0.0.1:{PORT}",
    "--public-origin", BASE,
    "--data-dir", str(PROFILE),
    "--enable-hybrid-runtime-exp",
    "--hybrid-store-dir", str(STORE),
    "--hybrid-model-dir", str(MODEL),
    "--library-root", f"synthetic={FIXTURE_ROOT}",
    "--no-default-phoenix-vault",
    "--no-v3-bridge",
    "--no-live-library",
    "--no-live-hybrid-refresh",
    "--live-no-reconcile-on-start",
    "--live-repo-root", str(FIXTURE_ROOT),
]
stdout_path = ROOT / "scratch/copied-gateway.stdout.log"
stderr_path = ROOT / "scratch/copied-gateway.stderr.log"
stdout_path.parent.mkdir(parents=True, exist_ok=True)
out = stdout_path.open("wb")
err = stderr_path.open("wb")
p = subprocess.Popen(args, stdout=out, stderr=err, creationflags=subprocess.CREATE_NO_WINDOW)
started = time.perf_counter()
receipt = {"schema": "orraenix-consolidation/copied-gateway-probe-v1", "captured_utc": datetime.now(timezone.utc).isoformat(), "status": "FAILED"}
try:
    actual_image = image_path(p.pid)
    if Path(actual_image).resolve() != BIN.resolve():
        raise RuntimeError("child image did not match isolated copied executable")
    healthy = False
    while time.perf_counter() - started < 120:
        if p.poll() is not None:
            raise RuntimeError(f"copied gateway exited before health check ({p.returncode})")
        try:
            health = http_json(BASE + "/health", timeout=2)
            healthy = health.get("status") == "ok"
            if healthy:
                break
        except Exception:
            time.sleep(0.2)
    if not healthy:
        raise TimeoutError("copied gateway health endpoint did not become ready")

    token_path = PROFILE / "secrets/readonly_probe.token"
    token = token_path.read_text(encoding="utf-8").strip()
    t0 = time.perf_counter()
    listed = http_json(BASE + "/mcp/library/v1", {"jsonrpc": "2.0", "id": 1, "method": "tools/list"}, token)
    list_ms = (time.perf_counter() - t0) * 1000
    tools = listed.get("result", {}).get("tools", [])
    search_tool = next((t for t in tools if t.get("name") == "library_search_hybrid_exp"), None)
    if search_tool is None:
        raise RuntimeError("read-only library surface did not expose hybrid search")

    t0 = time.perf_counter()
    response = http_json(
        BASE + "/mcp/library/v1",
        {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "library_search_hybrid_exp", "arguments": {"query": QUERY, "limit": 24, "fallback_fts5": False}}},
        token,
    )
    search_ms = (time.perf_counter() - t0) * 1000
    content = response.get("result", {}).get("content", [])
    body = next((c.get("text", "") for c in content if c.get("type") == "text"), "")
    payload = json.loads(body) if body else response.get("result", {}).get("structuredContent", {})
    hits = payload.get("hits", [])
    safe_hits = [
        {
            "rank": h.get("rank"),
            "span_id": h.get("span_id"),
            "score_bits": struct.pack(">d", h.get("final_score", 0.0)).hex(),
            "content_sha256": h.get("content_sha256"),
        }
        for h in hits
    ]
    receipt = {
        "schema": "orraenix-consolidation/copied-gateway-probe-v1",
        "captured_utc": datetime.now(timezone.utc).isoformat(),
        "status": "PASS" if payload.get("status") == "ok" and bool(hits) else "PARTIAL",
        "isolation": {
            "binary": str(BIN),
            "binary_sha256": sha256(BIN),
            "loopback": "127.0.0.1",
            "port": PORT,
            "pid": p.pid,
            "image_verified": str(Path(actual_image).resolve()) == str(BIN.resolve()),
            "profile": str(PROFILE),
            "fixture_root": str(FIXTURE_ROOT),
            "hybrid_store": str(STORE),
            "model_path": str(MODEL),
            "live_features_disabled": ["watcher", "hybrid_refresh", "V3 bridge", "default Phoenix vault"],
            "current_pointer_hash_before": before_pointer,
        },
        "tool_surface": {
            "endpoint": "/mcp/library/v1",
            "authenticated_as": "isolated synthetic read-only probe token; token value not retained",
            "list_wall_ms": round(list_ms, 3),
            "hybrid_tool_schema": search_tool.get("inputSchema"),
        },
        "query": QUERY,
        "search_wall_ms": round(search_ms, 3),
        "status_from_runtime": payload.get("status"),
        "hybrid_active": payload.get("hybrid_active"),
        "actual_backend_used": payload.get("actual_backend_used"),
        "fallback_used": payload.get("fallback_used"),
        "generation_id": payload.get("generation_id"),
        "hit_count": len(safe_hits),
        "hits": safe_hits,
        "credential_handling": "Synthetic clone-local token used in memory; generated secret files are removed after child exit.",
    }
except Exception as exc:
    receipt["error_type"] = type(exc).__name__
    receipt["error"] = str(exc)
finally:
    if p.poll() is None:
        p.terminate()
        try:
            p.wait(timeout=10)
        except subprocess.TimeoutExpired:
            if Path(image_path(p.pid)).resolve() == BIN.resolve():
                p.kill()
                p.wait(timeout=10)
    out.close()
    err.close()
    secret_dir = (PROFILE / "secrets").resolve()
    profile_root = PROFILE.resolve()
    if secret_dir.exists():
        if profile_root not in secret_dir.parents:
            raise RuntimeError("refusing to remove secret path outside isolated clone profile")
        shutil.rmtree(secret_dir)
    receipt["child_exit_code"] = p.returncode
    receipt["current_pointer_hash_after"] = sha256(STORE / "CURRENT.json")
    receipt["copied_store_pointer_unchanged"] = receipt["current_pointer_hash_after"] == before_pointer
    receipt["stdout_log_sha256"] = sha256(stdout_path)
    receipt["stderr_log_sha256"] = sha256(stderr_path)
    destination = ROOT / "receipts/COPIED-DEPLOYED-GATEWAY-PROBE-V01.json"
    destination.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"receipt": str(destination), "status": receipt["status"], "pid": receipt.get("isolation", {}).get("pid"), "hit_count": receipt.get("hit_count"), "error_type": receipt.get("error_type")}, indent=2))
