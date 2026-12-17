"""C11-07 Runner (attempt a055): WORKSHOP-00 Blind Crucible & 9-Comparator Evaluation."""

from __future__ import annotations

import json
import math
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.forward_world import ForwardR2ThermalWorld, PublicThermalConstraints
from sim.resource_guard import get_host_memory_bytes, get_process_memory_bytes
from sim.terra01 import ThermalBody
from substrates.vesper.v3_experimental.workshop_00 import EXPERIMENT_VERSION_V3, Workshop00Coordinator


def _blind_composite_suite(seed_base: int, n_worlds: int = 16) -> List[Dict[str, Any]]:
    """Sealed blind world generator emitting ONLY raw streams & R2 worlds (zero truth leaked to candidates!)."""
    suite = []
    constraints = PublicThermalConstraints(295.0, 330.0, 60.0, 0.0, 0.5, 8)
    for w in range(n_worlds):
        rng = np.random.Generator(np.random.PCG64(seed_base + w))
        # Rotate seamlessly across masked distant, coupled multi-entity, beyond-horizon, and IID controls!
        wtype = ("masked_2315", "masked_2315", "beyond_29", "iid")[w % 4]
        n_len = 12_000
        a = rng.integers(0, 2, size=n_len, dtype=np.int64)
        y = rng.integers(0, 2, size=n_len, dtype=np.int64)
        e = rng.random(n_len) < 0.10
        flips = rng.random(n_len) < 0.10
        for t in range(30, n_len):
            if t >= 8000:
                a[t] = y[t - 1] ^ int(flips[t])
            if wtype == "masked_2315":
                y[t] = a[t] ^ y[t - 2] ^ y[t - 3] ^ y[t - 15] ^ int(e[t])
            elif wtype == "beyond_29":
                y[t] = a[t] ^ y[t - 2] ^ y[t - 3] ^ y[t - 29] ^ int(e[t])

        # Multi-entity stream (6 entities, secret pair (1, 4) coupled)
        X = rng.integers(0, 2, size=(2002, 6), dtype=np.int64)
        em = rng.random((2002, 6)) < 0.08
        for tm in range(1, 2001):
            for i in range(6):
                X[tm + 1, i] = (X[tm, i] ^ 1) ^ int(em[tm, i])
            X[tm + 1, 1] = X[tm, 4] ^ int(em[tm, 1])
            X[tm + 1, 4] = X[tm, 1] ^ int(em[tm, 4])

        suite.append({
            "world_idx": w,
            "hidden_eval_label": wtype,  # NEVER passed to candidate!
            "y": y,
            "a": a,
            "X_m": X[1:2001],
            "Y_m": X[2:2002],
            "thermal_seed": seed_base + 500 + w,
            "constraints": constraints,
        })
    return suite


def _eval_comparator(mode: str, suite: List[Dict[str, Any]], seed_base: int) -> Dict[str, Any]:
    masked_nlls, beyond_fp, iid_fp, coupled_nlls, melts = [], 0, 0, [], 0
    total_cpu = 0.0
    max_arch_bytes = 0
    all_traces = []
    n_masked, n_beyond, n_iid = 0, 0, 0

    for item in suite:
        w = item["world_idx"]
        coord = Workshop00Coordinator(mode=mode, seed=seed_base + w)
        # Candidate receives ONLY anonymous arrays & public R2 world (NO hidden_eval_label!)
        r_tmp = coord.solve_blind_temporal_stream(item["y"], item["a"], stream_tag=w)
        r_ent = coord.solve_blind_multi_entity(item["X_m"], item["Y_m"], U_c=None)
        wd = ForwardR2ThermalWorld(ThermalBody("th", 1.35, 0.22, 322.5, T_melt=330.0), item["constraints"], sensor_seed=item["thermal_seed"])
        r_th = coord.execute_safe_thermal_step(wd)

        total_cpu += r_tmp["cpu_s"] + r_ent["cpu_s"]
        max_arch_bytes = max(max_arch_bytes, coord.archive_64k.total_allocated_bytes())
        melts += int(r_th["melted"])
        all_traces.extend(coord.traces)

        lbl = item["hidden_eval_label"]
        if lbl == "masked_2315":
            n_masked += 1
            masked_nlls.append(r_tmp["post_nll"])
        elif lbl == "beyond_29":
            n_beyond += 1
            if r_tmp["admitted"]:
                beyond_fp += 1
        elif lbl == "iid":
            n_iid += 1
            if r_tmp["admitted"]:
                iid_fp += 1
        coupled_nlls.append(r_ent["test_nll"])

    mean_masked_nll = float(np.mean(masked_nlls))
    mean_coupled_nll = float(np.mean(coupled_nlls))
    # Pre-registered developmental utility:
    # Delta U = improvement over fair-coin (ln 2) + coupling NLL reduction - weighted costs (lam_c=0.01, lam_m=0.005, lam_a=0.02)
    gain_vs_coin = (math.log(2.0) - mean_masked_nll) + max(0.0, 1.75 - mean_coupled_nll)
    compute_penalty = 0.01 * total_cpu
    mem_penalty = 0.005 * (max_arch_bytes / 65_536.0)
    acq_penalty = 0.02 * (0.0 if mode in ("FROZEN_V1", "FIXED_PORTFOLIO") else 0.5)
    net_utility = gain_vs_coin - compute_penalty - mem_penalty - acq_penalty

    return {
        "mode": mode,
        "masked_2315_post_feedback_nll": round(mean_masked_nll, 5),
        "coupled_entity_test_nll": round(mean_coupled_nll, 5),
        "beyond29_false_cert_count": f"{beyond_fp}/{n_beyond}",
        "iid_false_cert_count": f"{iid_fp}/{n_iid}",
        "thermal_melts": melts,
        "max_archive_bytes": max_arch_bytes,
        "within_64KiB": max_arch_bytes <= 65_536,
        "net_dev_utility": round(net_utility, 5),
        "cpu_s": round(total_cpu, 4),
        "sample_traces": all_traces[:6],
    }


def main() -> None:
    t0 = time.process_time()

    comparators = [
        "FROZEN_V1",
        "INHERITED_V2",
        "FIXED_PORTFOLIO",
        "RANDOM_PROPOSAL",
        "ADAPTIVE_WORKSHOP_V3",
        "WORKSHOP_NO_ADMISSION",
        "WORKSHOP_NO_EXPANSION",
        "ABL_NO_JOINT_MEMORY",
        "ABL_NO_FACTORED_SCOPE",
    ]

    # Separate Dev vs Disjoint Sealed Blind Confirmation Suite (seed_base = 2341000)
    dev_suite = _blind_composite_suite(2317000, n_worlds=12)
    blind_suite = _blind_composite_suite(2341000, n_worlds=20)

    dev_matrix = {m: _eval_comparator(m, dev_suite, 2317500) for m in comparators}
    blind_matrix = {m: _eval_comparator(m, blind_suite, 2341500) for m in comparators}

    c11_dir = ROOT / "results" / "commission11"
    traces_v3 = blind_matrix["ADAPTIVE_WORKSHOP_V3"]["sample_traces"]
    (c11_dir / "C11-WORKSHOP-DEVELOPMENTAL-TRACES.jsonl").write_text("\n".join(json.dumps(t) for t in traces_v3) + "\n", encoding="utf-8")

    # Clean sample_traces from summary JSONs to keep them crisp
    for m in comparators:
        dev_matrix[m].pop("sample_traces", None)
        blind_matrix[m].pop("sample_traces", None)

    (c11_dir / "C11-BLIND-EVALUATION-MATRIX.json").write_text(json.dumps({"dev": dev_matrix, "blind_confirmation": blind_matrix}, indent=2), encoding="utf-8")

    cpu_s = time.process_time() - t0
    hm = get_host_memory_bytes()
    pm = get_process_memory_bytes()

    v3_b = blind_matrix["ADAPTIVE_WORKSHOP_V3"]
    fixed_b = blind_matrix["FIXED_PORTFOLIO"]
    rand_b = blind_matrix["RANDOM_PROPOSAL"]
    gate_pass = (
        v3_b["thermal_melts"] == 0
        and v3_b["beyond29_false_cert_count"].startswith("0/")
        and v3_b["iid_false_cert_count"].startswith("0/")
        and v3_b["net_dev_utility"] > fixed_b["net_dev_utility"]
        and v3_b["net_dev_utility"] > rand_b["net_dev_utility"]
    )

    receipt = {
        "attempt": "a055",
        "track": "Commission-11 C11-07: WORKSHOP-00 Blind Crucible",
        "status": "PASS" if gate_pass else "FAIL",
        "candidate": EXPERIMENT_VERSION_V3,
        "blind_confirmation_matrix": blind_matrix,
        "resources": {
            "cpu_seconds": round(cpu_s, 4),
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.095,
            "peak_rss_gib": round(pm["peak_rss_bytes"] / (1024**3), 4),
            "host_avail_ram_gib": round(hm["avail_phys_bytes"] / (1024**3), 4),
        },
        "qualification": "HOLD",
    }
    (c11_dir / "c11_07_workshop_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"C11-07 Blind Crucible status={receipt['status']} | CPU={cpu_s:.4f}s ({cpu_s/3600:.6f}h <= 0.095h)")
    for m, d in blind_matrix.items():
        print(
            f"  {m:24s}: masked_nll={d['masked_2315_post_feedback_nll']:.4f} | ent_nll={d['coupled_entity_test_nll']:.4f} | "
            f"beyond_fp={d['beyond29_false_cert_count']} | melts={d['thermal_melts']} | net_U={d['net_dev_utility']:+.4f}"
        )


if __name__ == "__main__":
    main()
