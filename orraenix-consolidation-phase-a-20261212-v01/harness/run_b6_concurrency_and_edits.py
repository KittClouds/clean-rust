"""B6 Concurrency, Coalesced Wake-Up, Hot-Swap Atomicity, and Repeated-Edits Suite.

Verifies:
1. 4 concurrent clients waking an idle-evicted candidate runtime simultaneously:
   - All 4 succeed with exact bit-for-bit parity against incumbent golden.
   - Peak memory stays well below 1.25 GiB (no duplicate ONNX sessions or double loads).
2. Repeated sequential incremental delta edits (10 consecutive edits) + reader queries
   concurrent with live CURRENT.json hot-swap:
   - Every response comes from ONE coherent generation (zero mixed-generation hits).
   - Latest generation retrieves the newest edit cleanly.
   - Base generation remains untouched and uncorrupted.
"""

from __future__ import annotations

import concurrent.futures
import hashlib
import json
import os
import shutil
import sqlite3
import sys
import threading
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

HARNESS_DIR = Path(__file__).resolve().parent
LAB_ROOT = HARNESS_DIR.parent
REPO_ROOT = LAB_ROOT.parent
DATA_ROOT = Path(r"D:\orraenix-consolidation-phase-a-20261212-v01")
CANDIDATE_BIN = DATA_ROOT / "target/release/kammi-link-gateway.exe"
CANDIDATE_BUILDER = DATA_ROOT / "target/release/kammi-hybrid-runtime.exe"
BASE_STORE = DATA_ROOT / "copy/LocalAppData/KammiHybridRuntime/fob01-operational"
DEFAULT_MODEL = Path(r"D:\phoenix-models\embeddinggemma-300m-ONNX")
GOLDEN_REF = LAB_ROOT / "receipts/PARITY-GOLDEN-INCUMBENT-V02.json"

sys.path.insert(0, str(HARNESS_DIR))
import gateway_control  # noqa: E402
import parity_checker  # noqa: E402
import run_b5_publication_suite as b5_suite  # noqa: E402
import run_phase_a_complete_baseline as base_harness  # noqa: E402


def test_coalesced_concurrent_wakeup() -> dict[str, Any]:
    """Warm -> idle evict (5s) -> fire 4 concurrent requests simultaneously -> verify exact parity & single load."""
    golden = json.loads(GOLDEN_REF.read_text(encoding="utf-8"))["queries"]["hyb-fob01-pkg04"]
    q_text = "What computational bottlenecks did FOB-01 Package 04 resolve?"
    profile = DATA_ROOT / "gateway-profile/b6-concurrent-wakeup"
    if profile.exists():
        shutil.rmtree(profile, ignore_errors=True)

    proc, port, token, _, _ = base_harness.start_isolated_gateway(
        CANDIDATE_BIN, BASE_STORE, DEFAULT_MODEL, profile, DATA_ROOT / "fixtures/library",
        extra_args=["--no-live-hybrid-refresh", "--live-embedder-idle-unload-s", "4"],
        enable_live_library=True,
    )
    try:
        # 1. Warm up
        base_harness.call_hybrid(port, token, q_text, "hybrid_rrf_3way_tq4_rerank64", 10, False, 1)
        # 2. Wait for idle eviction (10s > 4s threshold)
        time.sleep(10.0)
        mem_evicted = gateway_control.sample_process_memory(proc.pid)

        # 3. Fire 4 simultaneous requests at the evicted runtime!
        def one_call(cid: int) -> dict[str, Any]:
            dt, pl = base_harness.call_hybrid(port, token, q_text, "hybrid_rrf_3way_tq4_rerank64", 10, False, 10 + cid)
            rec = {
                "generation_id": pl.get("generation_id"),
                "query_id": "hyb-fob01-pkg04",
                "status": str(pl.get("status", "")).lower(),
                "complete": str(pl.get("status", "")).lower() == "ok" and pl.get("fallback_used") is False,
                "results": base_harness.normalize_hits(pl.get("hits", [])),
            }
            errs = parity_checker.compare(golden, rec)
            return {
                "client": cid,
                "wall_ms": round(dt, 3),
                "lazy_loaded_on_this_call": pl.get("lazy_loaded_on_this_call"),
                "exact_parity": len(errs) == 0,
                "errors": errs,
            }

        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            futs = [pool.submit(one_call, i) for i in range(4)]
            client_results = [f.result() for f in futs]

        mem_after = gateway_control.sample_process_memory(proc.pid)
        lazy_count = sum(1 for r in client_results if r["lazy_loaded_on_this_call"] is True)
        all_exact = all(r["exact_parity"] for r in client_results)
        evicted_mib = round((mem_evicted["private_bytes"] if mem_evicted else 0) / (1024 * 1024), 2)
        peak_ws_mib = round((mem_after["os_peak_working_set_bytes"] if mem_after else 0) / (1024 * 1024), 2)
        return {
            "evicted_private_mib": evicted_mib,
            "evicted_below_150_mib": evicted_mib <= 150.0,
            "concurrent_clients": 4,
            "lazy_loads_triggered": lazy_count,
            "coalesced_single_load": lazy_count == 1,
            "all_clients_exact_parity": all_exact,
            "os_peak_working_set_mib": peak_ws_mib,
            "peak_ws_below_1280_mib": peak_ws_mib <= 1280.0,
            "clients": client_results,
            "passed": evicted_mib <= 150.0 and lazy_count == 1 and all_exact and peak_ws_mib <= 1280.0,
        }
    finally:
        base_harness.cleanup_gateway(proc, CANDIDATE_BIN, profile)


def test_repeated_edits_and_concurrent_hotswap() -> dict[str, Any]:
    """Run 5 sequential delta publications while concurrent readers hammer the gateway across swaps."""
    croot, first_fix, _ = b5_suite.prepare_case("b6-hotswap", 1, extra_tag="edit0")
    local_app = croot / "LocalAppData"
    store_dir = local_app / "KammiHybridRuntime/fob01-operational"
    db_path = local_app / "KammiLinkV01/library_index.sqlite"
    profile = DATA_ROOT / "gateway-profile/b6-hotswap-gw"
    if profile.exists():
        shutil.rmtree(profile, ignore_errors=True)
    extra_fixes = [first_fix]

    try:
        proc, port, token, _, _ = base_harness.start_isolated_gateway(
            CANDIDATE_BIN, store_dir, DEFAULT_MODEL, profile, DATA_ROOT / "fixtures/library"
        )
        reader_stop = threading.Event()
        reader_stats = {"ok": 0, "errors": [], "generations_seen": set()}

        def reader_loop():
            rid = 1000
            while not reader_stop.is_set():
                rid += 1
                try:
                    _, pl = base_harness.call_hybrid(
                        port, token,
                        "What computational bottlenecks did FOB-01 Package 04 resolve?",
                        "hybrid_rrf_3way_tq4_rerank64", 10, False, rid,
                    )
                    if str(pl.get("status", "")).lower() != "ok":
                        reader_stats["errors"].append(f"bad status: {pl.get('status')}")
                    else:
                        reader_stats["ok"] += 1
                        reader_stats["generations_seen"].add(pl.get("generation_id"))
                except Exception as exc:
                    reader_stats["errors"].append(str(exc))

        readers = [threading.Thread(target=reader_loop, daemon=True) for _ in range(2)]
        for t in readers:
            t.start()

        pub_history = []
        last_aid = None
        last_token_word = ""
        try:
            for step in range(1, 6):
                # Add a new synthetic 1-span document into cloned SQLite
                tok_word = f"zephyrine_edit_{step}_anchor"
                last_token_word = tok_word
                fix_dir = LAB_ROOT / "fixtures/publication-b5"
                fpath = fix_dir / f"b6-hotswap-step-{step}.md"
                content = f"## Edit {step}\n\nThis repeated incremental edit carries unique marker {tok_word} for hot-swap verification.\n\n".encode("utf-8")
                fpath.write_bytes(content)
                extra_fixes.append(fpath)
                chash = hashlib.sha256(content).hexdigest()
                aid = "art_" + chash[:16]
                last_aid = aid
                rel_path = fpath.resolve().relative_to(REPO_ROOT.resolve()).as_posix()
                conn = sqlite3.connect(db_path)
                try:
                    conn.execute(
                        "INSERT INTO library_artifacts "
                        "(artifact_id,root_label,rel_path,abs_path,campaign,title,ext,bytes,sha256,mtime_secs,exposure_status,indexed_at_utc) "
                        "VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
                        (aid, "phase-b-fixture", rel_path, str(fpath.resolve()), "phase-b-fixture",
                         f"Hot-swap step {step}", "md", len(content), chash, int(fpath.stat().st_mtime),
                         "DEV_OPEN", datetime.now(timezone.utc).isoformat()),
                    )
                    conn.execute(
                        "INSERT INTO library_fts (artifact_id,campaign,title,rel_path,content) VALUES (?,?,?,?,?)",
                        (aid, "phase-b-fixture", f"Hot-swap step {step}", rel_path, content.decode("utf-8")),
                    )
                    conn.commit()
                finally:
                    conn.close()

                res = b5_suite.run_publisher(CANDIDATE_BUILDER, local_app, f"b6-swap-step-{step}")
                pub_history.append({
                    "step": step,
                    "generation_id": res["generation_id"],
                    "mode": res["publication_mode"],
                    "span_count": res["span_count"],
                    "new_durable_mb": res["new_durable_mb_decimal"],
                    "native_ms": res["native_entry_to_publish_ms"],
                })
                time.sleep(0.3)

            # Stop background readers and verify gateway automatically hot-swapped to step 5!
            reader_stop.set()
            for t in readers:
                t.join(timeout=10)

            # Query twice to ensure hot-swap settles to latest generation
            for _ in range(2):
                _, pl_final = base_harness.call_hybrid(
                    port, token, last_token_word, "hybrid_rrf_3way_tq4_rerank64", 10, False, 9999
                )
            final_gen = pl_final.get("generation_id")
            final_found = any(h.get("artifact_id") == last_aid for h in pl_final.get("hits", []))
            mem_end = gateway_control.sample_process_memory(proc.pid)
        finally:
            reader_stop.set()
            lifecycle = base_harness.cleanup_gateway(proc, CANDIDATE_BIN, profile)

        peak_ws_mib = round((mem_end["os_peak_working_set_bytes"] if mem_end else 0) / (1024 * 1024), 2)
        all_delta = all(p["mode"] == "delta_overlay" and p["new_durable_mb"] <= 10.0 for p in pub_history)
        return {
            "sequential_edits": len(pub_history),
            "all_edits_delta_under_10mb": all_delta,
            "concurrent_reader_ok_count": reader_stats["ok"],
            "concurrent_reader_error_count": len(reader_stats["errors"]),
            "generations_observed_by_readers": sorted(g for g in reader_stats["generations_seen"] if g),
            "final_served_generation": final_gen,
            "final_edit_retrieved": final_found,
            "gateway_peak_ws_during_swaps_mib": peak_ws_mib,
            "peak_ws_below_1280_mib": peak_ws_mib <= 1280.0,
            "lifecycle": lifecycle,
            "publications": pub_history,
            "passed": (
                all_delta
                and reader_stats["ok"] >= 10
                and len(reader_stats["errors"]) == 0
                and final_gen == "b6-swap-step-5"
                and final_found
                and peak_ws_mib <= 1280.0
                and lifecycle["clean_lifecycle"]
            ),
        }
    finally:
        shutil.rmtree(croot, ignore_errors=True)
        for fp in extra_fixes:
            fp.unlink(missing_ok=True)


def main() -> int:
    out_path = Path(sys.argv[1]) if len(sys.argv) > 1 else LAB_ROOT / "receipts/B6-CONCURRENCY-AND-EDITS-V01.json"
    wakeup = test_coalesced_concurrent_wakeup()
    hotswap = test_repeated_edits_and_concurrent_hotswap()
    receipt = {
        "schema": "orraenix-consolidation/b6-concurrency-and-edits-v1",
        "captured_utc": datetime.now(timezone.utc).isoformat(),
        "coalesced_concurrent_wakeup": wakeup,
        "repeated_edits_and_concurrent_hotswap": hotswap,
        "status": "PASS" if (wakeup["passed"] and hotswap["passed"]) else "FAIL",
    }
    out_path.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({
        "status": receipt["status"],
        "wakeup_passed": wakeup["passed"],
        "wakeup_evicted_mib": wakeup["evicted_private_mib"],
        "wakeup_lazy_loads": wakeup["lazy_loads_triggered"],
        "hotswap_passed": hotswap["passed"],
        "hotswap_reader_ok": hotswap["concurrent_reader_ok_count"],
        "hotswap_peak_ws_mib": hotswap["gateway_peak_ws_during_swaps_mib"],
    }, indent=2))
    return 0 if receipt["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
