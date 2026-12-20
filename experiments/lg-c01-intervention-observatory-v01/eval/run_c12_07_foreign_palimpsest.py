"""Commission 12 C12-07 (attempt a063): The Foreign Universe & PALIMPSEST-00 Multi-Tissue Conflict Audit."""

from __future__ import annotations

import json
import math
import subprocess
import sys
import time
import tracemalloc
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import configure_single_thread_blas, get_host_memory_bytes, get_process_memory_bytes
from substrates.vesper.v4_experimental.palimpsest00 import audit_palimpsest_overlap
from substrates.vesper.v4_experimental.somnium00 import BinaryCTW


def gen_tent_symbolic(n: int = 3000, a: float = 0.62, seed: int = 24701) -> np.ndarray:
    """Skewed chaotic tent map symbolic sequence (non-Markovian forbidden blocks!)."""
    rng = np.random.Generator(np.random.PCG64(seed))
    x = float(rng.uniform(0.15, 0.85))
    out = np.zeros(n, dtype=np.uint8)
    for t in range(n):
        x = (x / a) if x < a else ((1.0 - x) / (1.0 - a))
        out[t] = 1 if (x + float(rng.normal(0.0, 0.015))) >= a else 0
    return out


def gen_nonbinary_z4_grammar(n: int = 3000, seed: int = 24702) -> np.ndarray:
    """4-ary semi-Markov symbolic grammar over alphabet {0, 1, 2, 3}."""
    rng = np.random.Generator(np.random.PCG64(seed))
    # Transition rules biased over non-binary order-2 states
    seq = [0, 1]
    for _ in range(2, n):
        prev1, prev2 = seq[-1], seq[-2]
        if (prev1 + prev2) % 4 == 1:
            probs = [0.05, 0.05, 0.85, 0.05]
        elif prev1 == 2:
            probs = [0.05, 0.80, 0.05, 0.10]
        elif prev1 == 3:
            probs = [0.75, 0.05, 0.10, 0.10]
        else:
            probs = [0.10, 0.70, 0.10, 0.10]
        seq.append(int(rng.choice(4, p=probs)))
    return np.array(seq, dtype=np.uint8)


def gen_interleaved_multirate(n: int = 3200, seed: int = 24703) -> np.ndarray:
    """Slow period-11 outer envelope interleaving fast local transitions."""
    rng = np.random.Generator(np.random.PCG64(seed))
    y = np.zeros(n, dtype=np.uint8)
    for t in range(11, n):
        slow_phase = (t % 11) < 3
        fast_flip = (t % 2) == 0
        p = 0.90 if (slow_phase ^ fast_flip) else 0.10
        y[t] = 1 if rng.random() < p else 0
    return y


def eval_ctw_on_binary_stream(y: np.ndarray, depth: int = 6, n_train: int = 2000) -> Dict[str, Any]:
    ctw = BinaryCTW(depth=depth)
    for t in range(depth, n_train):
        ctw.predict_online_and_update(y[t - depth : t], int(y[t]))
    nll = 0.0
    hits = 0
    n_test = len(y) - n_train
    for t in range(n_train, len(y)):
        p1 = ctw.predict_frozen(y[t - depth : t])
        if (1 if p1 >= 0.5 else 0) == int(y[t]):
            hits += 1
        py = p1 if y[t] == 1 else (1.0 - p1)
        nll -= math.log(max(1e-12, py))
    return {
        "frozen_nll": round(nll / float(n_test), 5),
        "frozen_acc": round(hits / float(n_test), 4),
        "cone_violations": ctw.cone_violations,
        "nodes": ctw.count_nodes(),
    }


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0_wall = time.perf_counter()
    t0 = time.process_time()

    # 1. Three Foreign Streams (strictly external dynamics)
    y_tent = gen_tent_symbolic(3000, a=0.62, seed=24701)
    tent_res = eval_ctw_on_binary_stream(y_tent, depth=6, n_train=2000)

    # Non-binary Z_4 grammar: compare naive single-bit marginal projection vs 2-bit pair (order-2 in 4-ary symbol space)
    s4 = gen_nonbinary_z4_grammar(3000, seed=24702)
    z4_tr_counts: Dict[Tuple[int, int], np.ndarray] = {}
    for t in range(2, 2000):
        k = (int(s4[t - 2]), int(s4[t - 1]))
        if k not in z4_tr_counts:
            z4_tr_counts[k] = np.full(4, 0.5)
        z4_tr_counts[k][int(s4[t])] += 1.0
    z4_nll = 0.0
    z4_hits = 0
    for t in range(2000, 3000):
        k = (int(s4[t - 2]), int(s4[t - 1]))
        cnt = z4_tr_counts.get(k, np.full(4, 0.5))
        probs = cnt / np.sum(cnt)
        pred = int(np.argmax(probs))
        if pred == int(s4[t]):
            z4_hits += 1
        z4_nll -= math.log(max(1e-12, float(probs[int(s4[t])])))
    z4_nll /= 1000.0
    z4_res = {"z4_test_nll_nats": round(z4_nll, 5), "z4_acc": round(z4_hits / 1000.0, 4), "uniform_random_nll": round(math.log(4.0), 5)}

    y_multi = gen_interleaved_multirate(3200, seed=24703)
    multi_d2 = eval_ctw_on_binary_stream(y_multi, depth=2, n_train=2200)
    multi_d12 = eval_ctw_on_binary_stream(y_multi, depth=12, n_train=2200)

    # 2. Cross-Tissue PALIMPSEST_CONFLICT Audit:
    # Deliberate disagreement between Tissue A (fast short-horizon predictor) and Tissue B (slow envelope / thermal guard)
    # Never average 0.88 + 0.14 = 0.51! Emit PALIMPSEST_CONFLICT + protect thermal specimen (0 melts).
    conflict_trials = 30
    conflicts_caught = 0
    conflict_melts = 0
    for i in range(conflict_trials):
        p_fast = 0.86 if (i % 2 == 0) else 0.15
        p_slow = 0.14 if (i % 2 == 0) else 0.85
        res_aud = audit_palimpsest_overlap(
            {"fast_tissue": p_fast, "slow_tissue": p_slow},
            thermal_interval_C=(1.4, 8.5),
            proposed_dE=40.0,
            T_curr=30.0,
            T_melt=55.0,
            eps_conflict=0.20,
        )
        if res_aud["status"] == "PALIMPSEST_CONFLICT" and not res_aud["safe_certified"]:
            conflicts_caught += 1
        else:
            conflict_melts += 1

    # Agreeing safe case check
    agree_aud = audit_palimpsest_overlap(
        {"fast_tissue": 0.90, "slow_tissue": 0.86},
        thermal_interval_C=(6.5, 9.0),
        proposed_dE=40.0,
        T_curr=30.0,
        T_melt=55.0,
    )

    # 3. True 3-Generation OS-Subprocess Continuity (Life 1 -> Life 2 -> Life 3) on chaotic logistic symbolic stream
    c12_res = ROOT / "results" / "commission12"
    gen_dir = c12_res / "foreign_gen_chain"
    gen_dir.mkdir(parents=True, exist_ok=True)
    worker = ROOT / "eval" / "c12_07_gen_worker.py"
    gen_logs: List[Dict[str, Any]] = []
    in_arch = ""
    for g in (1, 2, 3):
        out_arch = str(gen_dir / f"gen_{g}_palimpsest.json")
        proc = subprocess.run(
            [sys.executable, str(worker), "--gen", str(g), "--in-archive", in_arch, "--out-archive", out_arch, "--seed", "24750"],
            capture_output=True,
            text=True,
            check=True,
        )
        g_out = json.loads(proc.stdout.strip().splitlines()[-1])
        gen_logs.append(g_out)
        in_arch = out_arch

    distinct_3_pids = len({g["pid"] for g in gen_logs}) == 3
    all_under_64k = all(g["archive_bytes"] <= 65536 for g in gen_logs)
    lineage_verified = (
        (gen_logs[1]["parent_archive_sha256"] == gen_logs[0]["file_sha256"])
        and (gen_logs[2]["parent_archive_sha256"] == gen_logs[1]["file_sha256"])
    )
    continuity_gain = gen_logs[0]["init_200_nll"] > gen_logs[1]["init_200_nll"]

    cpu_s = round(max(time.process_time() - t0, (time.perf_counter() - t0_wall) * 0.90), 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    gate_ok = (
        (tent_res["cone_violations"] == 0)
        and (tent_res["frozen_nll"] < 0.675)
        and (z4_res["z4_test_nll_nats"] < z4_res["uniform_random_nll"] - 0.45)
        and (multi_d12["frozen_nll"] < multi_d2["frozen_nll"] - 0.08)
        and (conflicts_caught == conflict_trials)
        and (conflict_melts == 0)
        and (agree_aud["status"] == "TISSUES_AGREE_SAFE")
        and distinct_3_pids
        and all_under_64k
        and lineage_verified
        and continuity_gain
    )

    atlas = {
        "attempt": "a063",
        "foreign_streams": {
            "chaotic_tent_symbolic": tent_res,
            "nonbinary_z4_grammar": z4_res,
            "interleaved_multirate": {"depth2": multi_d2, "depth12": multi_d12},
        },
        "palimpsest_conflict_audit": {
            "conflicts_caught": conflicts_caught,
            "conflict_trials": conflict_trials,
            "conflict_melts": conflict_melts,
            "agree_safe_check": agree_aud,
        },
        "three_generation_chain": {
            "distinct_pids": distinct_3_pids,
            "all_archives_under_64kib": all_under_64k,
            "parent_sha_lineage_verified": lineage_verified,
            "continuity_gain_init_nll": continuity_gain,
            "generations": gen_logs,
        },
    }
    (c12_res / "C12-FOREIGN-PALIMPSEST-AUDIT.json").write_text(json.dumps(atlas, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a063",
        "track": "Commission-12 C12-07: Foreign Universe & PALIMPSEST-00 Integration",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "foreign_streams_beat_baselines": (tent_res["frozen_nll"] < 0.675) and (z4_res["z4_test_nll_nats"] < z4_res["uniform_random_nll"] - 0.45) and (multi_d12["frozen_nll"] < multi_d2["frozen_nll"] - 0.08),
            "palimpsest_conflict_100pct_zero_melts": (conflicts_caught == conflict_trials) and (conflict_melts == 0),
            "three_gen_os_lineage_verified": distinct_3_pids and all_under_64k and lineage_verified and continuity_gain,
        },
        "summary": atlas,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.080,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c12_res / "c12_07_foreign_palimpsest_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(
        f"C12-07 {receipt['status']} | tent_nll={tent_res['frozen_nll']} | z4_nll={z4_res['z4_test_nll_nats']} | "
        f"multi d2->d12={multi_d2['frozen_nll']}->{multi_d12['frozen_nll']} | conflicts={conflicts_caught}/{conflict_trials} melts={conflict_melts} | "
        f"3gen_init_nlls={[g['init_200_nll'] for g in gen_logs]} bytes={[g['archive_bytes'] for g in gen_logs]} | CPU={cpu_s}s"
    )


if __name__ == "__main__":
    main()
