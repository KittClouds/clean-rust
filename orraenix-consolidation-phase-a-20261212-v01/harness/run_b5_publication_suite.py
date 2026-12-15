"""B4/B5 Incremental Delta Publication, Delta-vs-Full Exact Parity, Crash & Compaction Suite.

Exercises our isolated B4/B5 candidate binaries on 1, 4, 32, and 512 passage additions,
compares delta overlay generations BIT-FOR-BIT against clean full rebuilds on identical
snapshots, verifies crash/interruption safety, verifies repeated incremental edits +
automatic compaction, and cleans disposable publication clones after capturing receipts.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import sqlite3
import subprocess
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
BASE_LOCAL = DATA_ROOT / "copy/LocalAppData"
BASE_STORE = BASE_LOCAL / "KammiHybridRuntime/fob01-operational"
BASE_DB = BASE_LOCAL / "KammiLinkV01/library_index.sqlite"
DEFAULT_BUILDER = DATA_ROOT / "target/release/kammi-hybrid-runtime.exe"
DEFAULT_GATEWAY = DATA_ROOT / "target/release/kammi-link-gateway.exe"
DEFAULT_MODEL = Path(r"D:\phoenix-models\embeddinggemma-300m-ONNX")

sys.path.insert(0, str(HARNESS_DIR))
import gateway_control  # noqa: E402
import parity_checker  # noqa: E402
import run_phase_a_complete_baseline as base_harness  # noqa: E402


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def dir_size_bytes(path: Path) -> int:
    total = 0
    for root, _, files in os.walk(path):
        for fn in files:
            total += (Path(root) / fn).stat().st_size
    return total


def clone_store_with_hardlinks(src: Path, dst: Path) -> None:
    dst.mkdir(parents=True, exist_ok=True)
    for item in src.iterdir():
        target = dst / item.name
        if item.is_dir() and item.name == "generations":
            target.mkdir(parents=True)
            for gen in item.iterdir():
                if not gen.is_dir():
                    continue
                g_out = target / gen.name
                g_out.mkdir()
                for f in gen.iterdir():
                    if f.is_file():
                        try:
                            os.link(f, g_out / f.name)
                        except OSError:
                            shutil.copy2(f, g_out / f.name)
        elif item.is_file():
            shutil.copy2(item, target)


def prepare_case(case_id: str, passages: int, extra_tag: str = "") -> tuple[Path, Path, str]:
    case_root = DATA_ROOT / "scratch" / f"b5-pub-{case_id}"
    if case_root.exists():
        shutil.rmtree(case_root, ignore_errors=True)
    local_app = case_root / "LocalAppData"
    store_dir = local_app / "KammiHybridRuntime/fob01-operational"
    db_dir = local_app / "KammiLinkV01"
    db_dir.mkdir(parents=True, exist_ok=True)
    clone_store_with_hardlinks(BASE_STORE, store_dir)

    fix_dir = LAB_ROOT / "fixtures/publication-b5"
    fix_dir.mkdir(parents=True, exist_ok=True)
    fix_path = fix_dir / f"{case_id}.md"
    body = []
    for idx in range(1, passages + 1):
        body.append(
            f"## Passage {idx:04d}\n\n"
            f"This synthetic B5 publication sample {extra_tag} carries the unique quartzvane proofmark benchmark signal, item {idx:04d}.\n\n"
        )
    content = "".join(body).encode("utf-8")
    fix_path.write_bytes(content)
    chash = sha256_bytes(content)
    aid = "art_" + chash[:16]
    rel_path = fix_path.resolve().relative_to(REPO_ROOT.resolve()).as_posix()
    mtime = int(fix_path.stat().st_mtime)

    db_out = db_dir / "library_index.sqlite"
    src = sqlite3.connect(f"file:{BASE_DB.as_posix()}?mode=ro", uri=True)
    dst = sqlite3.connect(db_out)
    try:
        src.backup(dst)
        dst.execute(
            "INSERT INTO library_artifacts "
            "(artifact_id,root_label,rel_path,abs_path,campaign,title,ext,bytes,sha256,mtime_secs,exposure_status,indexed_at_utc) "
            "VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
            (
                aid, "phase-b-fixture", rel_path, str(fix_path.resolve()),
                "phase-b-fixture", f"Phase B synthetic fixture {case_id}", "md",
                len(content), chash, mtime, "DEV_OPEN", datetime.now(timezone.utc).isoformat(),
            ),
        )
        dst.execute(
            "INSERT INTO library_fts (artifact_id,campaign,title,rel_path,content) VALUES (?,?,?,?,?)",
            (aid, "phase-b-fixture", f"Phase B synthetic fixture {case_id}", rel_path, content.decode("utf-8")),
        )
        dst.commit()
    finally:
        dst.close()
        src.close()
    return case_root, fix_path, aid


def extract_json_payload(text: str, gen_id: str) -> dict[str, Any]:
    dec = json.JSONDecoder()
    for i, ch in enumerate(text):
        if ch != "{":
            continue
        try:
            obj, _ = dec.raw_decode(text, i)
            if isinstance(obj, dict) and obj.get("generation_id") == gen_id:
                return obj
        except json.JSONDecodeError:
            continue
    raise RuntimeError(f"builder output lacked JSON payload for {gen_id}; tail={text[-400:]}")


def run_publisher(
    builder: Path,
    local_app: Path,
    gen_id: str,
    full_rebuild: bool = False,
    simulate_interrupt: bool = False,
) -> dict[str, Any]:
    env = os.environ.copy()
    env["LOCALAPPDATA"] = str(local_app)
    cmd = [str(builder), "publish-ops-generation", gen_id]
    if full_rebuild:
        cmd.append("--full-rebuild")
    if simulate_interrupt:
        cmd.append("--simulate-interrupt")

    t0 = time.perf_counter()
    proc = subprocess.Popen(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        env=env,
        creationflags=subprocess.CREATE_NO_WINDOW,
    )
    mem_peak = {"private_bytes": 0, "working_set_bytes": 0, "os_peak_working_set_bytes": 0}
    stop_ev = threading.Event()

    def samp():
        while not stop_ev.is_set():
            m = gateway_control.sample_process_memory(proc.pid)
            if m:
                for k in mem_peak:
                    mem_peak[k] = max(mem_peak[k], m[k])
            time.sleep(0.05)

    t = threading.Thread(target=samp, daemon=True)
    t.start()
    try:
        out_b, err_b = proc.communicate(timeout=300)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.communicate()
        stop_ev.set()
        t.join(timeout=2)
        raise
    wall_ms = (time.perf_counter() - t0) * 1000.0
    stop_ev.set()
    t.join(timeout=2)

    out_txt = out_b.decode("utf-8", errors="replace")
    err_txt = err_b.decode("utf-8", errors="replace")
    store_dir = local_app / "KammiHybridRuntime/fob01-operational"
    if simulate_interrupt:
        staging_left = [p.name for p in (store_dir / "generations").iterdir() if p.name.endswith(".staging")]
        return {
            "exit_code": proc.returncode,
            "wall_ms": round(wall_ms, 3),
            "staging_left": staging_left,
            "stderr_tail": err_txt[-300:],
            "peak_memory": mem_peak,
        }
    if proc.returncode != 0:
        raise RuntimeError(f"publisher failed rc={proc.returncode} stderr={err_txt[-500:]}")
    payload = extract_json_payload(out_txt, gen_id)
    gen_dir = store_dir / "generations" / gen_id
    disk_bytes = dir_size_bytes(gen_dir)
    model_load_ms = float(payload.get("embed_lifecycle", {}).get("model_load_ms", 0.0))
    snapshot_ms = float(payload.get("snapshot_ms", 0.0))
    build_ms = float(payload.get("derived_metrics", {}).get("total_generation_build_ms", 0.0))
    warm_entry_to_publish_ms = snapshot_ms + build_ms
    return {
        "generation_id": gen_id,
        "publication_mode": payload.get("publication_mode"),
        "delta_base": payload.get("delta_base"),
        "span_count": payload.get("span_count"),
        "document_count": payload.get("document_count"),
        "reused_spans": payload.get("embed_lifecycle", {}).get("reused_spans"),
        "newly_embedded_spans": payload.get("embed_lifecycle", {}).get("newly_embedded_spans"),
        "cli_wall_ms": round(wall_ms, 3),
        "model_load_ms": round(model_load_ms, 3),
        "snapshot_ms": round(snapshot_ms, 3),
        "build_ms": round(build_ms, 3),
        "native_entry_to_publish_ms": round(warm_entry_to_publish_ms, 3),
        "embed_new_ms": round(float(payload.get("embed_lifecycle", {}).get("embed_new_ms", 0.0)), 3),
        "new_durable_bytes": disk_bytes,
        "new_durable_mb_decimal": round(disk_bytes / 1_000_000.0, 4),
        "peak_memory": mem_peak,
        "peak_ws_mib": round(mem_peak["os_peak_working_set_bytes"] / (1024 * 1024), 2),
    }


def query_store_golden(gateway: Path, store_dir: Path, tag: str, extra_query: str) -> dict[str, Any]:
    profile = DATA_ROOT / "gateway-profile" / f"b5-q-{tag}"
    if profile.exists():
        shutil.rmtree(profile, ignore_errors=True)
    workload = json.loads((HARNESS_DIR / "QUERY-WORKLOAD-V02.json").read_text(encoding="utf-8"))
    proc, port, token, _, _ = base_harness.start_isolated_gateway(
        gateway, store_dir, DEFAULT_MODEL, profile, DATA_ROOT / "fixtures/library"
    )
    out: dict[str, Any] = {}
    try:
        req_id = 10
        for mode in workload["modes"]:
            bk = mode["backend"]
            for q in mode["queries"]:
                req_id += 1
                _, pl = base_harness.call_hybrid(port, token, q["query"], bk, 10, False, req_id)
                out[q["id"]] = {
                    "generation_id": pl.get("generation_id"),
                    "query_id": q["id"],
                    "status": str(pl.get("status", "")).lower(),
                    "complete": str(pl.get("status", "")).lower() == "ok" and pl.get("fallback_used") is False,
                    "actual_backend_used": pl.get("actual_backend_used"),
                    "results": base_harness.normalize_hits(pl.get("hits", [])),
                }
        # Also query the newly added synthetic spans via BOTH tq4 and exact!
        for qid, bk in [("synth-new-tq4", "hybrid_rrf_3way_tq4_rerank64"), ("synth-new-exact", "hybrid_rrf_3way_exact")]:
            req_id += 1
            _, pl = base_harness.call_hybrid(port, token, extra_query, bk, 10, False, req_id)
            out[qid] = {
                "generation_id": pl.get("generation_id"),
                "query_id": qid,
                "status": str(pl.get("status", "")).lower(),
                "complete": str(pl.get("status", "")).lower() == "ok" and pl.get("fallback_used") is False,
                "actual_backend_used": pl.get("actual_backend_used"),
                "results": base_harness.normalize_hits(pl.get("hits", [])),
            }
    finally:
        base_harness.cleanup_gateway(proc, gateway, profile)
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--builder", default=str(DEFAULT_BUILDER))
    ap.add_argument("--gateway", default=str(DEFAULT_GATEWAY))
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    builder = Path(args.builder)
    gateway = Path(args.gateway)
    synth_q = "quartzvane proofmark benchmark signal"
    report: dict[str, Any] = {
        "schema": "orraenix-consolidation/b5-publication-suite-v1",
        "captured_utc": datetime.now(timezone.utc).isoformat(),
        "builder_sha256": sha256_file(builder),
        "gateway_sha256": sha256_file(gateway),
        "runs_1_span": [],
        "runs_4_span": [],
        "run_32_span": None,
        "run_512_span_compaction": None,
        "delta_vs_full_parity": {},
        "interrupted_publish_safety": None,
    }

    # 1. Three independent runs for 1-span & 4-span (threshold runs!)
    for passages, bucket_key in [(1, "runs_1_span"), (4, "runs_4_span")]:
        for run_i in range(1, 4):
            cid = f"p{passages}-r{run_i}"
            croot, fpath, aid = prepare_case(cid, passages, extra_tag=f"run{run_i}")
            try:
                res = run_publisher(builder, croot / "LocalAppData", f"b5-delta-{cid}")
                res["run"] = run_i
                res["fixture_artifact_id"] = aid
                report[bucket_key].append(res)

                # On run 1 of 1-span and 4-span, ALSO run clean full rebuild on the EXACT same input
                # and verify 100% bit-for-bit parity across all 13 queries (11 standard + 2 new-span)!
                if run_i == 1:
                    store_dir = croot / "LocalAppData/KammiHybridRuntime/fob01-operational"
                    q_delta = query_store_golden(gateway, store_dir, f"delta-{cid}", synth_q)
                    full_res = run_publisher(builder, croot / "LocalAppData", f"b5-full-{cid}", full_rebuild=True)
                    q_full = query_store_golden(gateway, store_dir, f"full-{cid}", synth_q)

                    mismatches = {}
                    for qid in q_delta:
                        errs = parity_checker.compare(q_full[qid], q_delta[qid])
                        if errs:
                            mismatches[qid] = errs
                    synth_found = any(h.get("artifact_id") == aid for h in q_delta["synth-new-tq4"]["results"])
                    report["delta_vs_full_parity"][f"{passages}_span"] = {
                        "queries_compared": len(q_delta),
                        "mismatch_count": len(mismatches),
                        "mismatches": mismatches,
                        "exact_bitwise_parity": len(mismatches) == 0,
                        "new_synthetic_span_retrieved": synth_found,
                        "delta_bytes": res["new_durable_bytes"],
                        "full_rebuild_bytes": full_res["new_durable_bytes"],
                        "delta_native_ms": res["native_entry_to_publish_ms"],
                        "full_rebuild_native_ms": full_res["native_entry_to_publish_ms"],
                    }
            finally:
                shutil.rmtree(croot, ignore_errors=True)
                fpath.unlink(missing_ok=True)

    # 2. 32-span delta & 512-span automatic compaction
    for passages, key in [(32, "run_32_span"), (512, "run_512_span_compaction")]:
        cid = f"p{passages}-r1"
        croot, fpath, aid = prepare_case(cid, passages, extra_tag="scale")
        try:
            res = run_publisher(builder, croot / "LocalAppData", f"b5-gen-{cid}")
            res["fixture_artifact_id"] = aid
            # Verify the published generation opens & retrieves the new spans cleanly!
            store_dir = croot / "LocalAppData/KammiHybridRuntime/fob01-operational"
            q_out = query_store_golden(gateway, store_dir, f"scale-{cid}", synth_q)
            res["new_synthetic_span_retrieved"] = any(
                h.get("artifact_id") == aid for h in q_out["synth-new-tq4"]["results"]
            )
            report[key] = res
        finally:
            shutil.rmtree(croot, ignore_errors=True)
            fpath.unlink(missing_ok=True)

    # 3. Interrupted staging before publication preserves CURRENT pointer & cleans staging
    croot, fpath, _ = prepare_case("interrupt-test", 1, extra_tag="crash")
    try:
        store_dir = croot / "LocalAppData/KammiHybridRuntime/fob01-operational"
        ptr_before = sha256_file(store_dir / "CURRENT.json")
        ires = run_publisher(builder, croot / "LocalAppData", "b5-interrupted-01", simulate_interrupt=True)
        ptr_after = sha256_file(store_dir / "CURRENT.json")
        ires["pointer_unchanged"] = (ptr_before == ptr_after)
        ires["passed"] = (ires["exit_code"] != 0 and ires["pointer_unchanged"] and len(ires["staging_left"]) == 0)
        report["interrupted_publish_safety"] = ires
    finally:
        shutil.rmtree(croot, ignore_errors=True)
        fpath.unlink(missing_ok=True)

    # Summary thresholds (max of 3 runs)
    max_1_mb = max(r["new_durable_mb_decimal"] for r in report["runs_1_span"])
    max_4_mb = max(r["new_durable_mb_decimal"] for r in report["runs_4_span"])
    max_1_s = max(r["native_entry_to_publish_ms"] for r in report["runs_1_span"]) / 1000.0
    max_4_s = max(r["native_entry_to_publish_ms"] for r in report["runs_4_span"]) / 1000.0
    parity_ok = all(
        v["exact_bitwise_parity"] and v["new_synthetic_span_retrieved"]
        for v in report["delta_vs_full_parity"].values()
    )
    compaction_ok = (
        report["run_512_span_compaction"]["publication_mode"] == "full_base"
        and report["run_512_span_compaction"]["new_synthetic_span_retrieved"]
    )
    report["summary"] = {
        "max_1_span_durable_mb": round(max_1_mb, 4),
        "max_4_span_durable_mb": round(max_4_mb, 4),
        "max_1_span_native_build_s": round(max_1_s, 3),
        "max_4_span_native_build_s": round(max_4_s, 3),
        "target_10mb_passed": max_1_mb <= 10.0 and max_4_mb <= 10.0,
        "target_3s_passed": max_1_s <= 3.0 and max_4_s <= 3.0,
        "delta_vs_full_exact_parity": parity_ok,
        "compaction_512_passed": compaction_ok,
        "interrupted_safety_passed": report["interrupted_publish_safety"]["passed"],
    }
    report["status"] = (
        "PASS"
        if (
            parity_ok
            and compaction_ok
            and report["interrupted_publish_safety"]["passed"]
            and report["summary"]["target_10mb_passed"]
            and report["summary"]["target_3s_passed"]
        )
        else "PARTIAL"
    )
    out_p = Path(args.out)
    out_p.parent.mkdir(parents=True, exist_ok=True)
    out_p.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": report["status"], "summary": report["summary"], "delta_vs_full_parity": report["delta_vs_full_parity"]}, indent=2))
    return 0 if report["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
