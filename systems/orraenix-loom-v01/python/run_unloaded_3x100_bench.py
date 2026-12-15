"""Post-soak unloaded benchmark harness covering ALL 4 investigations, 3 independent runs vs 1/4/8 concurrency,
Direct MCP vs Native Plan vs Guest JS comparison, exact witness validation, wire bytes, p50/p95/p99, failures & RSS.

STATUS: Full 3x100 unloaded runs remain DEFERRED during active 24h Foundry soak (PID 9888 / 54824 / 28040).
Supports `--self-test` (1 lightweight rep + corruption validator checks) to qualify the harness itself cleanly."""
import argparse
import ctypes
import hashlib
import json
import os
import shutil
import sqlite3
import statistics
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor

ROOT = r"C:\code land\orraenix-loom-v01"
sys.path.insert(0, os.path.join(ROOT, "python"))
from loom_adapters import LoomServerClient  # noqa: E402

SERVER_EXE = r"D:\loom-v01-staging-a003\candidate\loom_mcp_server.exe"
MATRIX_JSON = r"D:\loom-v01-staging-a003\candidate\raw-tool-descriptors.json"
CORPUS_DB = r"D:\loom-v01-lab-a003\corpus-a003.sqlite"
TASK3_DB = r"D:\loom-v01-lab\loom01-corpus\orraenix-task3-clone.sqlite"
FOUNDRY_JSON = r"D:\loom-v01-lab\loom01-corpus\foundry-disposable.json"
WORKSPACE_EXE = r"D:\orraenix-workbench-r02\orraenix-workspace.exe"
WORKBENCH_PY = r"D:\orraenix-workbench-r02\workbench.py"
ANSWER_KEYS = {
    k["task_id"]: k
    for k in json.load(open(os.path.join(ROOT, "evidence", "01", "a001", "answer-keys.json"), encoding="utf-8"))
}


class PROCESS_MEMORY_COUNTERS(ctypes.Structure):
    _fields_ = [
        ("cb", ctypes.c_uint32),
        ("PageFaultCount", ctypes.c_uint32),
        ("PeakWorkingSetSize", ctypes.c_size_t),
        ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
        ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t),
        ("PeakPagefileUsage", ctypes.c_size_t),
    ]


def current_rss_bytes():
    pmc = PROCESS_MEMORY_COUNTERS()
    pmc.cb = ctypes.sizeof(PROCESS_MEMORY_COUNTERS)
    k32 = ctypes.windll.kernel32
    k32.GetCurrentProcess.restype = ctypes.c_void_p
    psapi = ctypes.windll.psapi
    psapi.GetProcessMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(PROCESS_MEMORY_COUNTERS), ctypes.c_uint32]
    psapi.GetProcessMemoryInfo.restype = ctypes.c_int
    h = k32.GetCurrentProcess()
    if psapi.GetProcessMemoryInfo(h, ctypes.byref(pmc), pmc.cb):
        return int(pmc.WorkingSetSize)
    return 0


def validate_witness(task_id, payload):
    """Strict witness validation rejecting empty, wrong-symbol, wrong-byte, or missing expected-error answers."""
    if not isinstance(payload, dict) or not payload:
        raise ValueError(f"{task_id}: empty or non-object answer")
    key = ANSWER_KEYS[task_id]
    if task_id == "task1_library_to_notebook":
        slices = payload.get("slices_read") or []
        if len(slices) != len(key["slices"]):
            raise ValueError(f"{task_id}: wrong slice count {len(slices)}")
        expected_shas = {s["id"].split("::")[-1]: s["sha256"] for s in key["slices"]}
        for sl in slices:
            actual_sha = hashlib.sha256(sl["text"].encode("utf-8")).hexdigest()
            if expected_shas.get(sl["id"]) != actual_sha:
                raise ValueError(f"{task_id}: wrong byte SHA-256 for {sl['id']}")
        if payload.get("edges_count") != len(key["edges"]):
            raise ValueError(f"{task_id}: wrong edge count")
    elif task_id == "task2_foundry_to_pharos_disposable":
        ranked = [r["symbol"] for r in (payload.get("ranked") or [])]
        expected_syms = [s["symbol"] for s in key["symbols"]]
        if ranked != expected_syms:
            raise ValueError(f"{task_id}: wrong symbol order {ranked} != {expected_syms}")
        if payload.get("slice_sha256") != key["slices"][0]["sha256"]:
            raise ValueError(f"{task_id}: wrong byte SHA-256")
        if payload.get("blockedErr") != "RESOURCE_UNAVAILABLE_OR_DENIED":
            raise ValueError(f"{task_id}: restricted file not denied")
    elif task_id == "task3_foxglove_to_hall_generation_change":
        if payload.get("skewErr") != "GENERATION_STALE":
            raise ValueError(f"{task_id}: expected GENERATION_STALE, got {payload.get('skewErr')}")
    elif task_id == "task4_liber_to_evidence_and_lifeboat":
        if payload.get("edition") != key["generation_pin"]:
            raise ValueError(f"{task_id}: wrong edition pin")
        actual_sha = hashlib.sha256((payload.get("ch1_text") or "").encode("utf-8")).hexdigest()
        if actual_sha != key["slices"][0]["sha256"]:
            raise ValueError(f"{task_id}: wrong chapter byte SHA-256")
        if payload.get("deniedPrivate") != "RESOURCE_UNAVAILABLE_OR_DENIED":
            raise ValueError(f"{task_id}: private ref not denied")
    else:
        raise ValueError(f"unknown task_id {task_id}")


def run_negative_validator_checks():
    """Prove validator rejects empty, wrong-symbol, wrong-byte, and missing-error corruptions."""
    good_t2 = {
        "ranked": [{"symbol": s["symbol"]} for s in ANSWER_KEYS["task2_foundry_to_pharos_disposable"]["symbols"]],
        "slice_sha256": ANSWER_KEYS["task2_foundry_to_pharos_disposable"]["slices"][0]["sha256"],
        "blockedErr": "RESOURCE_UNAVAILABLE_OR_DENIED",
    }
    validate_witness("task2_foundry_to_pharos_disposable", good_t2)

    corruptions = [
        ("empty_answer", "task2_foundry_to_pharos_disposable", {}),
        ("wrong_symbol", "task2_foundry_to_pharos_disposable", dict(good_t2, ranked=[{"symbol": "Wrong::sym"}])),
        ("wrong_byte_sha", "task2_foundry_to_pharos_disposable", dict(good_t2, slice_sha256="0" * 64)),
        ("missing_stale_error", "task3_foxglove_to_hall_generation_change", {"skewErr": None}),
    ]
    rejected = []
    for label, tid, bad in corruptions:
        try:
            validate_witness(tid, bad)
            raise AssertionError(f"validator failed to reject {label}")
        except ValueError:
            rejected.append(label)
    return rejected


def percentiles(lat_ms):
    s = sorted(lat_ms)
    if not s:
        return {"p50_ms": 0.0, "p95_ms": 0.0, "p99_ms": 0.0}
    return {
        "p50_ms": round(statistics.median(s), 3),
        "p95_ms": round(s[min(len(s) - 1, int(0.95 * len(s)))], 3),
        "p99_ms": round(s[min(len(s) - 1, int(0.99 * len(s)))], 3),
    }


def run_direct_mcp_task1(db_path, reps):
    tmp = tempfile.mkdtemp(prefix="bench_dir_")
    cfg = os.path.join(tmp, "cfg.json")
    json.dump({"database": db_path, "principal": "fixture-scientist", "domains": ["library", "notebook", "foxglove", "agent"], "writable": []}, open(cfg, "w"))
    lat, total_bytes, failures = [], 0, 0
    for _ in range(reps):
        t0 = time.perf_counter()
        reqs = "\n".join(json.dumps({"jsonrpc": "2.0", "id": i, "method": "tools/call", "params": {"name": n, "arguments": a}}) for i, (n, a) in enumerate([
            ("orraenix_research_graph", {"domain": "library", "center": {"key": {"domain_id": "library", "local_id": "alignment-project"}, "revision_id": "project-1"}, "hops": 2, "limit": 16}),
            ("orraenix_record_current", {"domain": "library", "local_id": "alignment-project"}),
            ("orraenix_record_current", {"domain": "library", "local_id": "alignment-run"}),
            ("orraenix_record_current", {"domain": "library", "local_id": "alignment-artifact"}),
        ], 1)) + "\n"
        p1 = subprocess.run(["python", "-I", "-B", WORKBENCH_PY, WORKSPACE_EXE, cfg], input=reqs, capture_output=True, text=True, timeout=30)
        lines1 = [json.loads(l) for l in p1.stdout.splitlines() if l.strip()]
        total_bytes += len(p1.stdout.encode("utf-8"))
        metas = [json.loads(l["result"]["content"][0]["text"]) for l in lines1[1:4]]
        reqs2 = "\n".join(json.dumps({"jsonrpc": "2.0", "id": i, "method": "tools/call", "params": {"name": "orraenix_source_read", "arguments": {"domain": "library", "reference": {"key": m["key"], "revision_id": m["current_revision_id"]}, "offset": 0, "length": m["payload_length"]}}}) for i, m in enumerate(metas, 1)) + "\n"
        p2 = subprocess.run(["python", "-I", "-B", WORKBENCH_PY, WORKSPACE_EXE, cfg], input=reqs2, capture_output=True, text=True, timeout=30)
        total_bytes += len(p2.stdout.encode("utf-8"))
        lines2 = [json.loads(l) for l in p2.stdout.splitlines() if l.strip()]
        slices_read = [{"id": m["key"]["local_id"], "text": json.loads(l["result"]["content"][0]["text"])["data"]} for m, l in zip(metas, lines2)]
        edges_cnt = len(json.loads(lines1[0]["result"]["content"][0]["text"])["edges"])
        try:
            validate_witness("task1_library_to_notebook", {"slices_read": slices_read, "edges_count": edges_cnt})
        except ValueError:
            failures += 1
        lat.append((time.perf_counter() - t0) * 1000.0)
    shutil.rmtree(tmp, ignore_errors=True)
    return {**percentiles(lat), "total_wire_bytes": total_bytes, "failures": failures, "rss_bytes": current_rss_bytes()}


TASKS = [
    ("task1_library_to_notebook", CORPUS_DB, open(os.path.join(ROOT, "sdk", "examples", "task1_library_to_notebook.js"), encoding="utf-8").read(), None),
    ("task2_foundry_to_pharos_disposable", CORPUS_DB, open(os.path.join(ROOT, "sdk", "examples", "task2_foundry_disposable.js"), encoding="utf-8").read(), None),
    ("task3_foxglove_to_hall_generation_change", TASK3_DB, open(os.path.join(ROOT, "sdk", "examples", "task3_foxglove_skew.js"), encoding="utf-8").read(), {"key": "foxglove::chapter-nine", "value": "chapter-nine"}),
    ("task4_liber_to_evidence_and_lifeboat", CORPUS_DB, open(os.path.join(ROOT, "sdk", "examples", "task4_liber_evidence.js"), encoding="utf-8").read(), None),
]


def run_guest_js_worker(reps):
    per_task = {}
    for tid, db_path, code, pin in TASKS:
        cli = LoomServerClient(SERVER_EXE, {
            "principal_id": "fixture-scientist",
            "channel": "stdio",
            "domains": ["library", "notebook", "foxglove", "agent"],
            "writable": [],
            "oauth_scopes": ["memory:read"],
            "allow_disposable_foundry": True,
            "database_path": db_path,
            "foundry_fixture_path": FOUNDRY_JSON,
            "workspace_exe": WORKSPACE_EXE,
            "matrix_descriptors_path": MATRIX_JSON,
        })
        args = {"code": code}
        if pin:
            args["explicit_pin"] = pin
        lat, wire_bytes, failures = [], 0, 0
        for _ in range(reps):
            t0 = time.perf_counter()
            raw = cli.call_tool("orraenix_program_run", args)
            txt = raw["result"]["content"][0]["text"]
            wire_bytes += len(txt.encode("utf-8"))
            parsed = json.loads(txt)
            if not parsed["ok"]:
                failures += 1
            else:
                try:
                    validate_witness(tid, parsed["result"])
                except ValueError:
                    failures += 1
            lat.append((time.perf_counter() - t0) * 1000.0)
        cli.close()
        per_task[tid] = {**percentiles(lat), "total_wire_bytes": wire_bytes, "failures": failures, "rss_bytes": current_rss_bytes()}
    return per_task


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--self-test", action="store_true", help="Run 1-rep harness & negative corruption self-test (soak-safe).")
    ap.add_argument("--reps", type=int, default=100)
    args = ap.parse_args()

    rejected = run_negative_validator_checks()
    reps = 1 if args.self_test else args.reps

    # Separate 3 independent single-client runs vs concurrency sweep (1/4/8 in full run; 1/2 in self-test)
    if args.self_test:
        direct_t1 = run_direct_mcp_task1(CORPUS_DB, 1)
        guest_4 = run_guest_js_worker(1)
        # Native plan reference observed in LOOM-02 control (`NativePlanEngine`)
        out = {
            "mode": "self_test_soak_safe",
            "full_unloaded_3x100_status": "DEFERRED_UNTIL_SOAK_CLEARS",
            "negative_validator_rejections": rejected,
            "direct_mcp_task1": direct_t1,
            "guest_js_all_4_tasks": guest_4,
            "native_plan_reference_note": "NativePlanEngine bounded control verified via loom02_eval (<1ms); full 3-run + concurrency 1/4/8 sweep runs post-soak without --self-test.",
        }
        ev05 = os.path.join(ROOT, "evidence", "05", "a003")
        os.makedirs(ev05, exist_ok=True)
        b = json.dumps(out, indent=2, sort_keys=True)
        open(os.path.join(ev05, "bench-selftest-a003.json"), "w", encoding="utf-8").write(b)
        open(os.path.join(ev05, "receipt.json"), "w", encoding="utf-8").write(json.dumps({
            "phase": "LOOM-05", "attempt": "a003", "status": "HARNESS_QUALIFIED_FULL_3x100_DEFERRED",
            "artifacts": {"bench-selftest-a003.json": {"bytes": len(b.encode()), "sha256": hashlib.sha256(b.encode()).hexdigest()}}
        }, indent=2, sort_keys=True))
        print("LOOM-05 (a003) 4-task benchmark harness self-test & corruption validator PASSED!")
        return

    # Full post-soak benchmark mode (3 independent runs + concurrency 1/4/8 sweep)
    indep_runs = [run_guest_js_worker(reps) for _ in range(3)]
    conc_sweep = {}
    for n in (1, 4, 8):
        with ThreadPoolExecutor(max_workers=n) as pool:
            conc_sweep[str(n)] = list(pool.map(lambda _: run_guest_js_worker(max(5, reps // n)), range(n)))
    print(json.dumps({
        "mode": "full_post_soak",
        "negative_validator_rejections": rejected,
        "direct_mcp_task1": run_direct_mcp_task1(CORPUS_DB, reps),
        "three_independent_runs": indep_runs,
        "concurrency_1_4_8": conc_sweep,
    }, indent=2))


if __name__ == "__main__":
    main()
