import argparse
import ctypes
import hashlib
import json
import shutil
import socket
import struct
import subprocess
import time
import urllib.request
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(r"D:\orraenix-consolidation-phase-a-20261212-v01")
BIN = ROOT / "copy/bin/gateway.exe"
MODEL = Path(r"D:\phoenix-models\embeddinggemma-300m-ONNX")
QUERY = "unique quartzvane proofmark benchmark signal"


def sha256(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def http_json(url, payload=None, token=None, timeout=120):
    data = None if payload is None else json.dumps(payload).encode("utf-8")
    headers = {"Accept": "application/json"}
    if data is not None:
        headers["Content-Type"] = "application/json"
    if token is not None:
        headers["Authorization"] = "Bearer " + token
    request = urllib.request.Request(url, data=data, headers=headers)
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return json.loads(response.read().decode("utf-8"))


def image_path(pid):
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.OpenProcess.restype = ctypes.c_void_p
    kernel.OpenProcess.argtypes = [ctypes.c_ulong, ctypes.c_bool, ctypes.c_ulong]
    kernel.CloseHandle.argtypes = [ctypes.c_void_p]
    kernel.QueryFullProcessImageNameW.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_wchar_p, ctypes.POINTER(ctypes.c_ulong)]
    handle = kernel.OpenProcess(0x1000, False, pid)
    if not handle:
        raise OSError(ctypes.get_last_error(), "OpenProcess failed")
    try:
        buf = ctypes.create_unicode_buffer(32768)
        size = ctypes.c_ulong(len(buf))
        if not kernel.QueryFullProcessImageNameW(handle, 0, buf, ctypes.byref(size)):
            raise OSError(ctypes.get_last_error(), "QueryFullProcessImageNameW failed")
        return buf.value
    finally:
        kernel.CloseHandle(handle)


def call_result(response):
    result = response.get("result", {})
    body = next((c.get("text", "") for c in result.get("content", []) if c.get("type") == "text"), "")
    return json.loads(body) if body else result.get("structuredContent", {})


parser = argparse.ArgumentParser()
parser.add_argument("--case", required=True)
args = parser.parse_args()
case_root = ROOT / "publication" / args.case
store = case_root / "LocalAppData/KammiHybridRuntime/fob01-operational"
pointer = json.loads((store / "CURRENT.json").read_text(encoding="utf-8"))
generation = pointer["generation_id"]
generation_dir = store / "generations" / generation
snapshot = json.loads((generation_dir / "corpus_snapshot.json").read_text(encoding="utf-8"))
prep = json.loads((case_root / "PREPARATION-RECEIPT.json").read_text(encoding="utf-8"))
artifact_id = prep["fixture"]["expected_artifact_id"]
expected_spans = [
    {"span_id": s["span_id"], "artifact_id": s.get("artifact_id"),
     "content_sha256": s.get("content_sha256"), "source_sha256": s.get("source_sha256"),
     "start_byte": s.get("start_byte"), "end_byte": s.get("end_byte")}
    for s in snapshot["spans"] if s.get("artifact_id") == artifact_id
]
del snapshot
if len(expected_spans) != 1:
    raise SystemExit(f"expected exactly one synthetic span in generation, found {len(expected_spans)}")
profile = ROOT / "gateway-profile" / f"query-{args.case}"
profile.mkdir(parents=True, exist_ok=True)
fixture_root = ROOT / "fixtures/library"
fixture_root.mkdir(parents=True, exist_ok=True)
with socket.socket() as sock:
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
base = f"http://127.0.0.1:{port}"
pointer_before = sha256(store / "CURRENT.json")
launch_args = [
    str(BIN), "--bind", f"127.0.0.1:{port}", "--public-origin", base,
    "--data-dir", str(profile), "--enable-hybrid-runtime-exp", "--hybrid-store-dir", str(store),
    "--hybrid-model-dir", str(MODEL), "--library-root", f"synthetic={fixture_root}",
    "--no-default-phoenix-vault", "--no-v3-bridge", "--no-live-library",
    "--no-live-hybrid-refresh", "--live-no-reconcile-on-start", "--live-repo-root", str(fixture_root),
]
stdout_path = ROOT / "scratch" / f"query-{case_root.name}.stdout.log"
stderr_path = ROOT / "scratch" / f"query-{case_root.name}.stderr.log"
stdout_path.parent.mkdir(parents=True, exist_ok=True)
out, err = stdout_path.open("wb"), stderr_path.open("wb")
process = subprocess.Popen(launch_args, stdout=out, stderr=err, creationflags=subprocess.CREATE_NO_WINDOW)
start = time.perf_counter()
receipt = {"schema": "orraenix-consolidation/generation-query-v2", "captured_utc": datetime.now(timezone.utc).isoformat(), "status": "FAILED"}
try:
    actual_image = image_path(process.pid)
    if Path(actual_image).resolve() != BIN.resolve():
        raise RuntimeError("gateway child image identity mismatch")
    health = False
    while time.perf_counter() - start < 120:
        if process.poll() is not None:
            raise RuntimeError(f"gateway exited before health check ({process.returncode})")
        try:
            health_payload = http_json(base + "/health", timeout=2)
            health = health_payload.get("status") == "ok"
            if health:
                break
        except Exception:
            time.sleep(0.2)
    if not health:
        raise TimeoutError("isolated copied gateway health endpoint was not ready")
    token_path = profile / "secrets/readonly_probe.token"
    token = token_path.read_text(encoding="utf-8").strip()
    listing = http_json(base + "/mcp/library/v1", {"jsonrpc": "2.0", "id": 1, "method": "tools/list"}, token)
    tools = listing.get("result", {}).get("tools", [])
    tool = next((item for item in tools if item.get("name") == "library_search_hybrid_exp"), None)
    if tool is None:
        raise RuntimeError("copied gateway lacks expected hybrid search tool")
    t0 = time.perf_counter()
    response = http_json(base + "/mcp/library/v1", {
        "jsonrpc": "2.0", "id": 2, "method": "tools/call",
        "params": {"name": "library_search_hybrid_exp", "arguments": {"query": QUERY, "limit": 24, "fallback_fts5": False}},
    }, token)
    query_ms = (time.perf_counter() - t0) * 1000
    payload = call_result(response)
    hits = [{"rank": hit.get("rank"), "span_id": hit.get("span_id"),
             "score_bits": struct.pack(">d", hit.get("final_score", 0.0)).hex(),
             "artifact_id": hit.get("artifact_id"), "content_sha256": hit.get("content_sha256"),
             "source_uri": hit.get("source_uri")} for hit in payload.get("hits", [])]
    returned = {hit["span_id"] for hit in hits}
    expected_ids = {item["span_id"] for item in expected_spans}
    receipt = {
        "schema": "orraenix-consolidation/generation-query-v2",
        "captured_utc": datetime.now(timezone.utc).isoformat(),
        "status": "PASS" if str(payload.get("status", "")).lower() == "ok" and expected_ids.issubset(returned) else "PARTIAL",
        "isolation": {"binary_sha256": sha256(BIN), "pid": process.pid, "image_matches_frozen_copy": True,
                      "loopback_only": True, "port": port, "profile": str(profile), "store": str(store),
                      "generation_id": generation, "pointer_sha256_before": pointer_before,
                      "live_features_disabled": ["watcher", "refresh", "V3 bridge", "default vault"]},
        "synthetic_fixture": {"artifact_id": artifact_id, "expected_spans": expected_spans,
                              "returned": bool(expected_ids & returned)},
        "query": QUERY, "query_ms": round(query_ms, 3),
        "result": {"runtime_status": payload.get("status"), "actual_backend_used": payload.get("actual_backend_used"),
                   "hybrid_active": payload.get("hybrid_active"), "fallback_used": payload.get("fallback_used"),
                   "generation_id": payload.get("generation_id"), "hit_count": len(hits), "hits": hits},
        "tool_schema": tool.get("inputSchema"),
        "credentials": "isolated read-only test identity only; value not retained",
    }
except Exception as exc:
    receipt["error_type"] = type(exc).__name__
    receipt["error"] = str(exc)
finally:
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            if Path(image_path(process.pid)).resolve() == BIN.resolve():
                process.kill()
                process.wait(timeout=10)
    out.close()
    err.close()
    secrets = (profile / "secrets").resolve()
    if secrets.exists() and profile.resolve() in secrets.parents:
        shutil.rmtree(secrets)
    (profile / "board.sqlite").unlink(missing_ok=True)
    (profile / "board.sqlite-shm").unlink(missing_ok=True)
    (profile / "board.sqlite-wal").unlink(missing_ok=True)
    receipt["gateway_exit_code"] = process.returncode
    receipt["pointer_sha256_after"] = sha256(store / "CURRENT.json")
    receipt["store_pointer_unchanged_during_query"] = receipt["pointer_sha256_after"] == pointer_before
    receipt["stdout_log_sha256"] = sha256(stdout_path)
    receipt["stderr_log_sha256"] = sha256(stderr_path)
    destination = ROOT / "receipts" / f"GENERATION-QUERY-{case_root.name}.json"
    destination.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"receipt": str(destination), "status": receipt.get("status"),
                      "generation": generation, "hit_count": receipt.get("result", {}).get("hit_count"),
                      "synthetic_returned": receipt.get("synthetic_fixture", {}).get("returned"),
                      "backend": receipt.get("result", {}).get("actual_backend_used")}, indent=2))
