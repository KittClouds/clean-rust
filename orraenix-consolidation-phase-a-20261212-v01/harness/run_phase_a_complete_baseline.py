"""Unified isolated benchmark, parity, warm, and idle harness for ORRÆNIX Consolidation.

Runs strictly against an isolated binary and isolated store copy on an ephemeral loopback
port. Never touches live port 4196, live credentials, live tasks, or live data.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import json
import os
import shutil
import socket
import struct
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

HARNESS_DIR = Path(__file__).resolve().parent
LAB_ROOT = HARNESS_DIR.parent
DATA_ROOT = Path(r"D:\orraenix-consolidation-phase-a-20261212-v01")
DEFAULT_BIN = DATA_ROOT / "copy/bin/gateway.exe"
DEFAULT_STORE = DATA_ROOT / "copy/LocalAppData/KammiHybridRuntime/fob01-operational"
DEFAULT_MODEL = Path(r"D:\phoenix-models\embeddinggemma-300m-ONNX")
DEFAULT_FIXTURE = DATA_ROOT / "fixtures/library"
WORKLOAD_PATH = HARNESS_DIR / "QUERY-WORKLOAD-V02.json"

sys.path.insert(0, str(HARNESS_DIR))
import gateway_control  # noqa: E402
import parity_checker  # noqa: E402


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def pick_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def http_json_raw(
    url: str,
    payload: dict[str, Any] | None = None,
    token: str | None = None,
    timeout: float = 180.0,
) -> tuple[int, dict[str, Any]]:
    data = None if payload is None else json.dumps(payload).encode("utf-8")
    headers = {"Accept": "application/json"}
    if data is not None:
        headers["Content-Type"] = "application/json"
    if token is not None:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, data=data, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            body = resp.read().decode("utf-8", errors="replace")
            return resp.status, (json.loads(body) if body else {})
    except urllib.error.HTTPError as e:
        body = e.read().decode("utf-8", errors="replace")
        try:
            parsed = json.loads(body) if body else {}
        except Exception:
            parsed = {"raw": body[:200]}
        return e.code, parsed


def extract_tool_payload(rpc_response: dict[str, Any]) -> dict[str, Any]:
    result = rpc_response.get("result", {})
    content = result.get("content", [])
    text = next((c.get("text", "") for c in content if c.get("type") == "text"), "")
    if text:
        return json.loads(text)
    return result.get("structuredContent", {})


def normalize_hits(hits: list[dict[str, Any]]) -> list[dict[str, Any]]:
    return [
        {
            "rank": h.get("rank"),
            "span_id": h.get("span_id"),
            "artifact_id": h.get("artifact_id"),
            "rel_path": h.get("rel_path"),
            "start_byte": h.get("start_byte"),
            "end_byte": h.get("end_byte"),
            "content_sha256": h.get("content_sha256"),
            "score_bits": struct.pack(">d", float(h.get("final_score", 0.0))).hex(),
        }
        for h in hits
    ]


def start_isolated_gateway(
    binary: Path,
    store_dir: Path,
    model_dir: Path,
    profile_dir: Path,
    fixture_dir: Path,
    extra_args: list[str] | None = None,
    enable_live_library: bool = False,
) -> tuple[subprocess.Popen[Any], int, str, Path, Path]:
    profile_dir.mkdir(parents=True, exist_ok=True)
    fixture_dir.mkdir(parents=True, exist_ok=True)
    port = pick_port()
    base = f"http://127.0.0.1:{port}"
    args = [
        str(binary),
        "--bind", f"127.0.0.1:{port}",
        "--public-origin", base,
        "--data-dir", str(profile_dir),
        "--enable-hybrid-runtime-exp",
        "--hybrid-store-dir", str(store_dir),
        "--hybrid-model-dir", str(model_dir),
        "--library-root", f"synthetic={fixture_dir}",
        "--no-default-phoenix-vault",
        "--no-v3-bridge",
        "--live-no-reconcile-on-start",
        "--live-repo-root", str(fixture_dir),
    ]
    if not enable_live_library:
        args.extend(["--no-live-library", "--no-live-hybrid-refresh"])
    if extra_args:
        args.extend(extra_args)

    stdout_path = profile_dir / "gateway.stdout.log"
    stderr_path = profile_dir / "gateway.stderr.log"
    out = stdout_path.open("wb")
    err = stderr_path.open("wb")
    flags = subprocess.CREATE_NO_WINDOW | subprocess.CREATE_NEW_PROCESS_GROUP
    proc = subprocess.Popen(args, stdout=out, stderr=err, creationflags=flags)
    proc._log_handles = (out, err)  # type: ignore[attr-defined]

    # Wait for /health
    deadline = time.perf_counter() + 120.0
    healthy = False
    while time.perf_counter() < deadline:
        if proc.poll() is not None:
            raise RuntimeError(f"gateway exited early before /health with code {proc.returncode}")
        try:
            st, body = http_json_raw(f"{base}/health", timeout=2.0)
            if st == 200 and body.get("status") == "ok":
                healthy = True
                break
        except Exception:
            time.sleep(0.15)
    if not healthy:
        raise TimeoutError("gateway /health did not become ready within 120s")

    token = (profile_dir / "secrets/readonly_probe.token").read_text(encoding="utf-8").strip()
    return proc, port, token, stdout_path, stderr_path


def cleanup_gateway(proc: subprocess.Popen[Any], binary: Path, profile_dir: Path) -> dict[str, Any]:
    lifecycle = gateway_control.stop_gateway_cleanly(proc, binary)
    handles = getattr(proc, "_log_handles", None)
    if handles:
        for h in handles:
            try:
                h.close()
            except Exception:
                pass
    secrets = (profile_dir / "secrets").resolve()
    if secrets.exists() and profile_dir.resolve() in secrets.parents:
        shutil.rmtree(secrets, ignore_errors=True)
    for fname in ("board.sqlite", "board.sqlite-shm", "board.sqlite-wal"):
        (profile_dir / fname).unlink(missing_ok=True)
    return lifecycle


def call_hybrid(
    port: int,
    token: str,
    query: str,
    backend: str,
    limit: int = 10,
    fallback_fts5: bool = False,
    req_id: int = 2,
) -> tuple[float, dict[str, Any]]:
    t0 = time.perf_counter()
    st, resp = http_json_raw(
        f"http://127.0.0.1:{port}/mcp/library/v1",
        {
            "jsonrpc": "2.0",
            "id": req_id,
            "method": "tools/call",
            "params": {
                "name": "library_search_hybrid_exp",
                "arguments": {
                    "query": query,
                    "backend": backend,
                    "limit": limit,
                    "fallback_fts5": fallback_fts5,
                },
            },
        },
        token=token,
        timeout=180.0,
    )
    dt_ms = (time.perf_counter() - t0) * 1000.0
    if st != 200 or "error" in resp:
        raise RuntimeError(f"hybrid MCP call failed http={st} resp={resp}")
    return dt_ms, extract_tool_payload(resp)


def run_parity_mode(args: argparse.Namespace) -> dict[str, Any]:
    workload = json.loads(WORKLOAD_PATH.read_text(encoding="utf-8"))
    binary = Path(args.binary)
    store = Path(args.store)
    profile = DATA_ROOT / "gateway-profile" / f"parity-{args.tag}"
    if profile.exists():
        shutil.rmtree(profile, ignore_errors=True)
    ptr_before = sha256_file(store / "CURRENT.json")

    proc, port, token, _, _ = start_isolated_gateway(
        binary, store, Path(args.model), profile, DEFAULT_FIXTURE
    )
    results_by_qid: dict[str, Any] = {}
    security_results: dict[str, Any] = {}
    mem_peak = {"private_bytes": 0, "working_set_bytes": 0, "os_peak_working_set_bytes": 0}
    try:
        # Security controls: missing bearer + invalid bearer
        st_no, _ = http_json_raw(
            f"http://127.0.0.1:{port}/mcp/library/v1",
            {"jsonrpc": "2.0", "id": 1, "method": "tools/list"},
            token=None,
        )
        st_bad, _ = http_json_raw(
            f"http://127.0.0.1:{port}/mcp/library/v1",
            {"jsonrpc": "2.0", "id": 1, "method": "tools/list"},
            token="invalid_synthetic_token_0000",
        )
        security_results["auth-missing-bearer"] = {"http_status": st_no, "passed": st_no == 401}
        security_results["auth-invalid-bearer"] = {"http_status": st_bad, "passed": st_bad == 401}

        req_id = 10
        for mode in workload["modes"]:
            backend = mode["backend"]
            expected_actual = mode.get("expected_actual_backend", backend)
            limit = int(mode.get("limit", 10))
            fb = bool(mode.get("fallback_fts5", False))
            for q in mode["queries"]:
                req_id += 1
                dt_ms, payload = call_hybrid(port, token, q["query"], backend, limit, fb, req_id)
                hits = normalize_hits(payload.get("hits", []))
                m = gateway_control.sample_process_memory(proc.pid)
                if m:
                    for k in mem_peak:
                        mem_peak[k] = max(mem_peak[k], m[k])
                results_by_qid[q["id"]] = {
                    "generation_id": payload.get("generation_id"),
                    "query_id": q["id"],
                    "mode_id": mode["id"],
                    "requested_backend": backend,
                    "expected_actual_backend": expected_actual,
                    "actual_backend_used": payload.get("actual_backend_used"),
                    "packing_mode_used": payload.get("packing_mode_used"),
                    "backend_verified": payload.get("actual_backend_used") == expected_actual,
                    "status": str(payload.get("status", "")).lower(),
                    "complete": str(payload.get("status", "")).lower() == "ok" and payload.get("fallback_used") is False,
                    "fallback_used": payload.get("fallback_used"),
                    "hit_count": len(hits),
                    "wall_ms": round(dt_ms, 3),
                    "results": hits,
                }
    finally:
        lifecycle = cleanup_gateway(proc, binary, profile)

    # Revocation test using lightweight junction store copy (0 MB duplicated!)
    rev_passed = False
    rev_detail: dict[str, Any] = {}
    top_hit = None
    first_hyb = results_by_qid.get("hyb-fob01-pkg04", {})
    if first_hyb.get("results"):
        top_hit = first_hyb["results"][0]
    if top_hit and top_hit.get("artifact_id"):
        rev_store = DATA_ROOT / "scratch" / f"rev-store-{args.tag}"
        if rev_store.exists():
            # remove junction safely without deleting target!
            gens_link = rev_store / "generations"
            if gens_link.exists():
                subprocess.run(["cmd", "/c", "rmdir", str(gens_link)], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            shutil.rmtree(rev_store, ignore_errors=True)
        rev_store.mkdir(parents=True, exist_ok=True)
        shutil.copy2(store / "CURRENT.json", rev_store / "CURRENT.json")
        if (store / "PREVIOUS.json").exists():
            shutil.copy2(store / "PREVIOUS.json", rev_store / "PREVIOUS.json")
        subprocess.run(
            ["cmd", "/c", "mklink", "/J", str(rev_store / "generations"), str(store / "generations")],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        rev_payload = {
            "policy_revision": "fob01-b1-access-policy-v1",
            "revoked_artifact_ids": [top_hit["artifact_id"]],
            "revoked_sha256s": [],
            "revoked_path_substrings": [],
        }
        (rev_store / "revocations.json").write_text(json.dumps(rev_payload, indent=2), encoding="utf-8")
        rev_prof = DATA_ROOT / "gateway-profile" / f"rev-{args.tag}"
        if rev_prof.exists():
            shutil.rmtree(rev_prof, ignore_errors=True)
        rproc, rport, rtok, _, _ = start_isolated_gateway(
            binary, rev_store, Path(args.model), rev_prof, DEFAULT_FIXTURE
        )
        try:
            _, p_rev = call_hybrid(
                rport, rtok,
                "What computational bottlenecks did FOB-01 Package 04 resolve?",
                "hybrid_rrf_3way_tq4_rerank64", 10, False, 50,
            )
            rev_hits = normalize_hits(p_rev.get("hits", []))
            redacted_cnt = int(p_rev.get("redacted_by_policy_count", 0))
            still_present = any(h.get("artifact_id") == top_hit["artifact_id"] for h in rev_hits)
            rev_passed = (not still_present) and (redacted_cnt >= 1)
            rev_detail = {
                "revoked_artifact_id": top_hit["artifact_id"],
                "redacted_by_policy_count": redacted_cnt,
                "revoked_still_present": still_present,
                "passed": rev_passed,
            }
        finally:
            cleanup_gateway(rproc, binary, rev_prof)
            subprocess.run(["cmd", "/c", "rmdir", str(rev_store / "generations")], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            shutil.rmtree(rev_store, ignore_errors=True)
    security_results["revoked-artifact-redacted"] = rev_detail or {"passed": False, "error": "no top hit with artifact_id"}

    # Compare against reference golden if supplied
    comparison: dict[str, Any] = {"compared": False}
    if args.reference:
        ref = json.loads(Path(args.reference).read_text(encoding="utf-8"))
        ref_q = ref["queries"]
        mismatches = {}
        for qid, cur_rec in results_by_qid.items():
            if qid not in ref_q:
                mismatches[qid] = ["missing from reference"]
                continue
            errs = parity_checker.compare(ref_q[qid], cur_rec)
            if cur_rec["actual_backend_used"] != ref_q[qid]["actual_backend_used"]:
                errs.append(f"backend differs: {ref_q[qid]['actual_backend_used']} vs {cur_rec['actual_backend_used']}")
            if errs:
                mismatches[qid] = errs
        comparison = {
            "compared": True,
            "reference_path": str(args.reference),
            "queries_compared": len(results_by_qid),
            "mismatch_count": len(mismatches),
            "mismatches": mismatches,
            "exact_parity": len(mismatches) == 0,
        }

    all_backends_ok = all(r["backend_verified"] for r in results_by_qid.values())
    all_sec_ok = all(v.get("passed") is True for v in security_results.values())
    parity_ok = (not comparison["compared"]) or comparison["exact_parity"]
    ptr_after = sha256_file(store / "CURRENT.json")

    receipt = {
        "schema": "orraenix-consolidation/parity-suite-v2",
        "captured_utc": datetime.now(timezone.utc).isoformat(),
        "tag": args.tag,
        "binary": str(binary),
        "binary_sha256": sha256_file(binary),
        "store_pointer_unchanged": ptr_before == ptr_after,
        "lifecycle": lifecycle,
        "all_backends_verified": all_backends_ok,
        "security_controls": security_results,
        "all_security_controls_passed": all_sec_ok,
        "peak_memory": mem_peak,
        "comparison": comparison,
        "queries": results_by_qid,
        "status": "PASS" if (lifecycle["clean_lifecycle"] and all_backends_ok and all_sec_ok and parity_ok and ptr_before == ptr_after) else "FAIL",
    }
    return receipt


def percentile(sorted_vals: list[float], q: float) -> float:
    if not sorted_vals:
        return 0.0
    idx = min(len(sorted_vals) - 1, int((len(sorted_vals) - 1) * q))
    return round(sorted_vals[idx], 3)


def run_warm_mode(args: argparse.Namespace) -> dict[str, Any]:
    binary = Path(args.binary)
    store = Path(args.store)
    runs_out = []
    modes = [
        ("hybrid_tq4", "hybrid_rrf_3way_tq4_rerank64", "hybrid_rrf_3way_tq4_rerank64", "What computational bottlenecks did FOB-01 Package 04 resolve?"),
        ("hybrid_exact", "hybrid_rrf_3way_exact", "hybrid_rrf_3way_exact", "What computational bottlenecks did FOB-01 Package 04 resolve?"),
        ("hybrid_tq4_ord", "hybrid_rrf_3way_tq4_rerank64_ordpack", "hybrid_rrf_3way_tq4_rerank64", "What computational bottlenecks did FOB-01 Package 04 resolve?"),
    ]
    if args.only_modes:
        want = set(args.only_modes.split(","))
        modes = [m for m in modes if m[0] in want]

    for run_idx in range(1, args.runs + 1):
        profile = DATA_ROOT / "gateway-profile" / f"warm-{args.tag}-r{run_idx}"
        if profile.exists():
            shutil.rmtree(profile, ignore_errors=True)
        proc, port, token, _, _ = start_isolated_gateway(
            binary, store, Path(args.model), profile, DEFAULT_FIXTURE
        )
        mem_stats = {"private_bytes_peak": 0, "working_set_peak": 0, "os_peak_working_set_bytes": 0}
        stop_ev = threading.Event()

        def sampler():
            while not stop_ev.is_set():
                m = gateway_control.sample_process_memory(proc.pid)
                if m:
                    mem_stats["private_bytes_peak"] = max(mem_stats["private_bytes_peak"], m["private_bytes"])
                    mem_stats["working_set_peak"] = max(mem_stats["working_set_peak"], m["working_set_bytes"])
                    mem_stats["os_peak_working_set_bytes"] = max(mem_stats["os_peak_working_set_bytes"], m["os_peak_working_set_bytes"])
                time.sleep(0.1)

        t_samp = threading.Thread(target=sampler, daemon=True)
        t_samp.start()
        mode_results: dict[str, Any] = {}
        try:
            # Cold warmup call before timing
            call_hybrid(port, token, modes[0][3], modes[0][1], 10, False, 1)
            mem_after_warmup = gateway_control.sample_process_memory(proc.pid)

            for mid, backend, expected_actual, qtext in modes:
                for clients in (1, 4):
                    if clients == 4 and args.skip_4client:
                        continue
                    count = args.requests
                    latencies: list[float] = []
                    t_start = time.perf_counter()

                    def worker(i: int) -> float:
                        dt, pl = call_hybrid(port, token, qtext, backend, 10, False, 100 + i)
                        if str(pl.get("status", "")).lower() != "ok" or pl.get("actual_backend_used") != expected_actual:
                            raise RuntimeError(f"bad response in warm run: {pl.get('status')} / {pl.get('actual_backend_used')}")
                        return dt

                    if clients == 1:
                        for i in range(count):
                            latencies.append(worker(i))
                    else:
                        with concurrent.futures.ThreadPoolExecutor(max_workers=clients) as pool:
                            futs = [pool.submit(worker, i) for i in range(count)]
                            for f in concurrent.futures.as_completed(futs):
                                latencies.append(f.result())

                    wall_s = time.perf_counter() - t_start
                    latencies.sort()
                    m_now = gateway_control.sample_process_memory(proc.pid)
                    mode_results[f"{mid}_c{clients}"] = {
                        "mode": mid,
                        "backend": backend,
                        "clients": clients,
                        "requests": count,
                        "wall_seconds": round(wall_s, 3),
                        "throughput_rps": round(count / wall_s, 3),
                        "latency_ms": {
                            "p50": percentile(latencies, 0.50),
                            "p95": percentile(latencies, 0.95),
                            "p99": percentile(latencies, 0.99),
                            "min": round(latencies[0], 3),
                            "max": round(latencies[-1], 3),
                            "mean": round(sum(latencies) / len(latencies), 3),
                        },
                        "private_bytes_post_mode": m_now["private_bytes"] if m_now else None,
                    }
        finally:
            stop_ev.set()
            t_samp.join(timeout=2)
            lifecycle = cleanup_gateway(proc, binary, profile)

        runs_out.append({
            "run": run_idx,
            "lifecycle": lifecycle,
            "memory_after_warmup": mem_after_warmup,
            "memory_peak": mem_stats,
            "modes": mode_results,
        })

    max_warm_private = max(r["memory_peak"]["private_bytes_peak"] for r in runs_out)
    max_peak_ws = max(r["memory_peak"]["os_peak_working_set_bytes"] for r in runs_out)
    return {
        "schema": "orraenix-consolidation/warm-suite-v2",
        "captured_utc": datetime.now(timezone.utc).isoformat(),
        "tag": args.tag,
        "binary": str(binary),
        "binary_sha256": sha256_file(binary),
        "runs_count": args.runs,
        "requests_per_mode": args.requests,
        "max_warm_private_bytes": max_warm_private,
        "max_warm_private_mib": round(max_warm_private / (1024 * 1024), 2),
        "max_os_peak_working_set_bytes": max_peak_ws,
        "max_os_peak_working_set_mib": round(max_peak_ws / (1024 * 1024), 2),
        "runs": runs_out,
        "status": "PASS" if all(r["lifecycle"]["clean_lifecycle"] for r in runs_out) else "FAIL",
    }


def run_idle_mode(args: argparse.Namespace) -> dict[str, Any]:
    binary = Path(args.binary)
    store = Path(args.store)
    profile = DATA_ROOT / "gateway-profile" / f"idle-{args.tag}"
    if profile.exists():
        shutil.rmtree(profile, ignore_errors=True)

    extra = [
        "--no-live-hybrid-refresh",
        "--live-embedder-idle-unload-s", str(args.idle_unload_s),
    ]
    proc, port, token, _, _ = start_isolated_gateway(
        binary, store, Path(args.model), profile, DEFAULT_FIXTURE,
        extra_args=extra, enable_live_library=True,
    )
    try:
        mem_cold = gateway_control.sample_process_memory(proc.pid)
        q_text = "What computational bottlenecks did FOB-01 Package 04 resolve?"
        dt1, p1 = call_hybrid(port, token, q_text, "hybrid_rrf_3way_tq4_rerank64", 10, False, 1)
        hits_before = normalize_hits(p1.get("hits", []))
        mem_warm = gateway_control.sample_process_memory(proc.pid)

        # Wait idle_seconds
        wait_start = time.perf_counter()
        while time.perf_counter() - wait_start < args.idle_seconds:
            if proc.poll() is not None:
                raise RuntimeError(f"gateway exited during idle wait with code {proc.returncode}")
            time.sleep(min(2.0, max(0.1, args.idle_seconds - (time.perf_counter() - wait_start))))

        # Measure over observation window (default 60s)
        idle_samples = []
        obs_start = time.perf_counter()
        while time.perf_counter() - obs_start < args.observe_seconds:
            if proc.poll() is not None:
                raise RuntimeError(f"gateway exited during idle observation with code {proc.returncode}")
            m = gateway_control.sample_process_memory(proc.pid)
            if m:
                idle_samples.append(m)
            time.sleep(1.0)

        max_idle_priv = max(s["private_bytes"] for s in idle_samples)
        min_idle_priv = min(s["private_bytes"] for s in idle_samples)

        # Reactivation query + exact parity check
        dt2, p2 = call_hybrid(port, token, q_text, "hybrid_rrf_3way_tq4_rerank64", 10, False, 2)
        hits_after = normalize_hits(p2.get("hits", []))
        mem_reactivated = gateway_control.sample_process_memory(proc.pid)
        reactivation_exact = json.dumps(hits_before, sort_keys=True) == json.dumps(hits_after, sort_keys=True)
    finally:
        lifecycle = cleanup_gateway(proc, binary, profile)

    return {
        "schema": "orraenix-consolidation/idle-suite-v2",
        "captured_utc": datetime.now(timezone.utc).isoformat(),
        "tag": args.tag,
        "binary": str(binary),
        "binary_sha256": sha256_file(binary),
        "idle_wait_seconds": args.idle_seconds,
        "idle_observe_seconds": args.observe_seconds,
        "idle_unload_config_seconds": args.idle_unload_s,
        "memory_cold_before_query": mem_cold,
        "memory_warm_after_query": mem_warm,
        "idle_window_samples": len(idle_samples),
        "idle_window_max_private_bytes": max_idle_priv,
        "idle_window_max_private_mib": round(max_idle_priv / (1024 * 1024), 2),
        "idle_window_min_private_bytes": min_idle_priv,
        "idle_window_min_private_mib": round(min_idle_priv / (1024 * 1024), 2),
        "first_query_wall_ms": round(dt1, 3),
        "reactivation_query_wall_ms": round(dt2, 3),
        "reactivation_exact_match": reactivation_exact,
        "memory_after_reactivation": mem_reactivated,
        "lifecycle": lifecycle,
        "status": "PASS" if (lifecycle["clean_lifecycle"] and reactivation_exact) else "FAIL",
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", choices=["parity", "warm", "idle"], required=True)
    ap.add_argument("--tag", required=True)
    ap.add_argument("--binary", default=str(DEFAULT_BIN))
    ap.add_argument("--store", default=str(DEFAULT_STORE))
    ap.add_argument("--model", default=str(DEFAULT_MODEL))
    ap.add_argument("--reference", default=None)
    ap.add_argument("--out", required=True)
    ap.add_argument("--runs", type=int, default=3)
    ap.add_argument("--requests", type=int, default=100)
    ap.add_argument("--only-modes", default=None)
    ap.add_argument("--skip-4client", action="store_true")
    ap.add_argument("--idle-seconds", type=int, default=600)
    ap.add_argument("--observe-seconds", type=int, default=60)
    ap.add_argument("--idle-unload-s", type=int, default=600)
    args = ap.parse_args()

    if args.mode == "parity":
        receipt = run_parity_mode(args)
    elif args.mode == "warm":
        receipt = run_warm_mode(args)
    else:
        receipt = run_idle_mode(args)

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    summary = {k: v for k, v in receipt.items() if k not in ("queries", "runs")}
    print(json.dumps(summary, indent=2))
    return 0 if receipt["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
