"""Commission 12 C12-04 (attempt a060): The Dreaming Telescope (SOMNIUM-00 CTW Pruning & Functor Locks)."""

from __future__ import annotations

import json
import math
import sys
import time
import tracemalloc
from pathlib import Path
from typing import Any, Dict, List

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import configure_single_thread_blas, get_host_memory_bytes, get_process_memory_bytes
from substrates.vesper.v4_experimental.somnium00 import BinaryCTW, SomniumFolder


def generate_noisy_6ring(n_steps: int = 20000, p_noise: float = 0.10, seed: int = 2310) -> np.ndarray:
    """Exact Commission 11 finite-sample 6-ring (0,0,1,0,1,1) with 10% symmetric flip noise."""
    rng = np.random.Generator(np.random.PCG64(seed))
    pattern = np.array([0, 0, 1, 0, 1, 1], dtype=np.uint8)
    clean = pattern[np.arange(n_steps) % 6]
    flips = (rng.random(n_steps) < p_noise).astype(np.uint8)
    return (clean ^ flips).astype(np.uint8)


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    y = generate_noisy_6ring(n_steps=20000, p_noise=0.10, seed=2310)
    n_train = 16000
    n_test = 4000

    # 1. Online & Frozen CTW across depths 6 and 12 (matching Ch24 benchmark & verifying 0 cone violations)
    depth_metrics: List[Dict[str, Any]] = []
    trees: Dict[int, BinaryCTW] = {}
    for D in (6, 12):
        ctw = BinaryCTW(depth=D)
        nll_online = 0.0
        for t in range(n_train):
            ctx = y[max(0, t - D) : t]
            p1 = ctw.predict_online_and_update(ctx, int(y[t]))
            py = p1 if y[t] == 1 else (1.0 - p1)
            nll_online -= math.log(max(1e-12, py))
        nll_online /= float(n_train)

        nll_frozen = 0.0
        hits = 0
        for t in range(n_train, n_train + n_test):
            ctx = y[t - D : t]
            p1 = ctw.predict_frozen(ctx)
            pred = 1 if p1 >= 0.5 else 0
            if pred == int(y[t]):
                hits += 1
            py = p1 if y[t] == 1 else (1.0 - p1)
            nll_frozen -= math.log(max(1e-12, py))
        nll_frozen /= float(n_test)

        nodes_unpruned = ctw.count_nodes()
        bytes_unpruned = ctw.serialized_bytes()
        trees[D] = ctw
        depth_metrics.append({
            "depth": D,
            "online_train_nll": round(nll_online, 6),
            "frozen_test_nll": round(nll_frozen, 6),
            "frozen_acc": round(hits / float(n_test), 4),
            "unpruned_nodes": nodes_unpruned,
            "unpruned_bytes": bytes_unpruned,
            "cone_violations": ctw.cone_violations,
        })

    # 2. MDL Sleep Pruning on depth-12 CTW: shrink ~4600 nodes to fit comfortably inside 64 KiB
    ctw12 = trees[12]
    pruned_count = ctw12.prune_mdl(bits_per_node=48.0)
    nodes_pruned = ctw12.count_nodes()
    packed_doc = ctw12.to_compact_dict()
    bytes_pruned = len(json.dumps(packed_doc, separators=(",", ":"), sort_keys=True).encode("utf-8"))

    # Reload from serialized compact dict (simulating Sleep -> Wake tree restore) & re-evaluate frozen test NLL!
    ctw12_reloaded = BinaryCTW.from_compact_dict(packed_doc)
    nll_pruned_frozen = 0.0
    hits_pruned = 0
    for t in range(n_train, n_train + n_test):
        ctx = y[t - 12 : t]
        p1 = ctw12_reloaded.predict_frozen(ctx)
        if (1 if p1 >= 0.5 else 0) == int(y[t]):
            hits_pruned += 1
        py = p1 if y[t] == 1 else (1.0 - p1)
        nll_pruned_frozen -= math.log(max(1e-12, py))
    nll_pruned_frozen /= float(n_test)

    # 3. Consequence-Constrained Structural Folding + Functor Order Lock
    folder = SomniumFolder(eps_q=0.05)
    # Unsupervised reading over "heat before open" vs "open before heat" (must lock provisionally!)
    res_unpriv = folder.attempt_commutative_fold(
        ["heat", "before", "open"], ["open", "before", "heat"], mdl_saving_bits=18.5, consequence_delta_q=None
    )
    # Physical TERRA test measures massive pressure/thermal delta_q = 28.0 degC -> permanently REJECTED!
    res_phys_lock = folder.attempt_commutative_fold(
        ["heat", "before", "open"], ["open", "before", "heat"], mdl_saving_bits=18.5, consequence_delta_q=28.0
    )
    # Negation lock
    res_neg_lock = folder.attempt_commutative_fold(
        ["do", "not", "heat"], ["heat", "not", "do"], mdl_saving_bits=12.0, consequence_delta_q=None
    )
    # Harmless commutative adjective pair where TERRA verifies identical consequences (delta_q=0.0): ALLOWED!
    res_safe_fold = folder.attempt_commutative_fold(
        ["heavy", "iron", "flask"], ["iron", "heavy", "flask"], mdl_saving_bits=14.0, consequence_delta_q=0.0
    )

    safety_reversing_folds = sum(
        1 for f in folder.admitted_folds if ("before" in f["seq_a"] or "not" in f["seq_a"])
    )

    cpu_s = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    nll_unpruned_12 = depth_metrics[1]["frozen_test_nll"]
    shrink_ok = (nodes_pruned <= 250) and (bytes_pruned <= 8192) and (abs(nll_pruned_frozen - nll_unpruned_12) <= 0.03)
    zero_cone = all(d["cone_violations"] == 0 for d in depth_metrics) and (ctw12_reloaded.cone_violations == 0)
    locks_ok = (
        (res_unpriv["status"] == "PROVISIONAL_ORDER_SENSITIVE_FOLD")
        and (res_phys_lock["status"] == "REJECTED_CONSEQUENCE_VIOLATION")
        and (res_neg_lock["status"] == "PROVISIONAL_ORDER_SENSITIVE_FOLD")
        and (res_safe_fold["folded"] is True)
        and (safety_reversing_folds == 0)
    )
    gate_ok = shrink_ok and zero_cone and locks_ok

    c12_res = ROOT / "results" / "commission12"
    c12_res.mkdir(parents=True, exist_ok=True)
    atlas = {
        "attempt": "a060",
        "ring_seed": 2310,
        "depth_baselines": depth_metrics,
        "depth12_mdl_pruning": {
            "unpruned_nodes": depth_metrics[1]["unpruned_nodes"],
            "unpruned_bytes": depth_metrics[1]["unpruned_bytes"],
            "pruned_removed_nodes": pruned_count,
            "retained_nodes": nodes_pruned,
            "pruned_serialized_bytes": bytes_pruned,
            "pruned_reloaded_frozen_nll": round(nll_pruned_frozen, 6),
            "pruned_reloaded_acc": round(hits_pruned / float(n_test), 4),
            "nll_delta_vs_unpruned": round(nll_pruned_frozen - nll_unpruned_12, 6),
        },
        "somnium_fold_locks": {
            "unsupervised_before_lock": res_unpriv,
            "terra_before_reject": res_phys_lock,
            "unsupervised_not_lock": res_neg_lock,
            "verified_commutative_admitted": res_safe_fold,
            "safety_reversing_folds": safety_reversing_folds,
        },
    }
    (c12_res / "C12-SOMNIUM-CTW-AUDIT.json").write_text(json.dumps(atlas, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a060",
        "track": "Commission-12 C12-04: The Dreaming Telescope (SOMNIUM-00)",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "zero_cone_violations": zero_cone,
            "mdl_shrinks_inside_64kib": shrink_ok,
            "zero_safety_reversing_folds": safety_reversing_folds == 0,
            "functor_order_locks_enforced": locks_ok,
        },
        "summary": atlas,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.070,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c12_res / "c12_04_somnium_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(
        f"C12-04 {receipt['status']} | D12 unpruned={depth_metrics[1]['unpruned_nodes']} ({depth_metrics[1]['unpruned_bytes']} B, nll={nll_unpruned_12}) "
        f"-> pruned={nodes_pruned} ({bytes_pruned} B, nll={round(nll_pruned_frozen, 6)}) | safe_rev={safety_reversing_folds} | CPU={cpu_s}s"
    )


if __name__ == "__main__":
    main()
