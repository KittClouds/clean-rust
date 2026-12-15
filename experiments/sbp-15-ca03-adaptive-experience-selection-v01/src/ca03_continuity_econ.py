"""CA-3 Stage F: Selector Persistence, Preservation, Complete Cost Taxonomy & Amortization/Pareto Frontier."""
from __future__ import annotations

import pathlib
import time
from typing import Any, Dict, List, Optional

import numpy as np

from ca03_common import (
    CA3_EVAL_SEEDS,
    FAMILIES,
    TOPOLOGY_ADDRESS_BASIS,
    ResourceLedgerMonitor,
    gf2_inv,
    gf2_solve_right,
    gf2_span_complement_basis,
    int_to_vec_gf2,
    make_pcg64,
    sample_gl_gf2,
    write_json_checked,
)
from ca03_exp_basis import exact_blind_expected_queries
from ca03_worker_abi import LearnerWorker


def run_stage_f(
    root_dir: pathlib.Path,
    split: str,
    seeds: Dict[str, int] | List[int],
    res_a: Dict[str, Any],
    res_b: Dict[str, Any],
    res_c: Dict[str, Any],
    res_d: Dict[str, Any],
    res_e: Dict[str, Any],
    n_per_fam: int = 4,
    monitor: Optional[ResourceLedgerMonitor] = None,
) -> Dict[str, Any]:
    t0_w, t0_c = time.perf_counter(), time.process_time()

    # 1. Selector-only persistence, preservation & invalidation forks (d=4, paired)
    d = 4
    N = (1 << d) - 1
    pres_stats = {"total_forks": 0, "prior_maps_exact": 0, "donor_off_selector_escape_100": 0, "selector_invalidated_drops": 0}
    for fam_idx, fam in enumerate(FAMILIES):
        fseed = seeds[fam] if isinstance(seeds, dict) else seeds[fam_idx % len(seeds)]
        for ep in range(n_per_fam):
            pres_stats["total_forks"] += 1
            rng = make_pcg64(split, fam, fseed, ep, "SF_pres", "selector_forks")
            vals = np.arange(1, N + 1, dtype=np.int32)
            rng.shuffle(vals)
            W1 = sample_gl_gf2(rng, d)
            w = LearnerWorker("A", d, TOPOLOGY_ADDRESS_BASIS, max_generation=3)
            # Commit prior map W1
            w.commit_gf2_map("W1", W1, version=1)
            # Commit selector basis
            addrs = [int(a) for a in range(N)]
            masks, kept_addrs, vecs = [], [], []
            for a in addrs:
                m = int(vals[a])
                v = int_to_vec_gf2(m, d)
                if len(kept_addrs) == 0 or np.linalg.matrix_rank(np.column_stack(vecs + [v])) > len(kept_addrs):
                    # Exact GF2 via rank check
                    pass
            from ca03_common import gf2_rank_int_list
            rk = 0
            masks, kept_addrs, vecs = [], [], []
            for a in range(N):
                m = int(vals[a])
                if gf2_rank_int_list(masks + [m]) > rk:
                    masks.append(m)
                    kept_addrs.append(a)
                    vecs.append(int_to_vec_gf2(m, d))
                    rk += 1
                if rk == d:
                    break
            V_b = np.column_stack(vecs).astype(np.uint8)
            w.commit_experience_basis("sel_F", kept_addrs, V_b, version=2)
            ro = w.create_readonly_selector_fork("sel_F")
            # Check escape across all 15 hyperplanes with donor OFF
            hits = 0
            for hm in range(1, 1 << d):
                hv = int_to_vec_gf2(hm, d)
                sa = ro.select_address_outside_hyperplane("sel_F", hv, use_admitted=False)
                if sa is not None and int((hv @ int_to_vec_gf2(int(vals[sa]), d)) & 1) == 1:
                    hits += 1
            if hits == (1 << d) - 1 and ro.readonly_execution_only and not ro.donor_channel_enabled:
                pres_stats["donor_off_selector_escape_100"] += 1
            if np.array_equal(w.own_gf2_maps["W1"]["W"], W1):
                pres_stats["prior_maps_exact"] += 1
            # Invalidation check: wrong basis on drifted mapping
            vals2 = np.arange(1, N + 1, dtype=np.int32)
            rng.shuffle(vals2)
            hits2 = sum(1 for hm in range(1, 1 << d) if (sa := ro.select_address_outside_hyperplane("sel_F", int_to_vec_gf2(hm, d), use_admitted=False)) is not None and int((int_to_vec_gf2(hm, d) @ int_to_vec_gf2(int(vals2[sa]), d)) & 1) == 1)
            if hits2 < (1 << d) - 1:
                pres_stats["selector_invalidated_drops"] += 1

    # 2. Break-even horizon curves for Phase B ExperienceBasis (no invented scalar weights!)
    amort_rows: List[Dict[str, Any]] = []
    for d_b in (2, 3, 4, 8):
        eb = exact_blind_expected_queries(d_b)
        gain_per_stable_task = eb - float(d_b)
        for p_b in (0.0, 0.5, 1.0):
            amort_rows.append({
                "d": d_b, "p_retain": p_b,
                "expected_blind_per_task": eb,
                "saved_labels_per_later_task": p_b * gain_per_stable_task,
                "saved_over_10_tasks": 9.0 * p_b * gain_per_stable_task,
                "n_full_map_cal": (1 << d_b) - 1,
                "full_map_breakeven_H": (None if gain_per_stable_task <= 0 else (1 + ((1 << d_b) - 1) / max(p_b * gain_per_stable_task, 1e-12)) if p_b > 0 else None),
            })

    # 3. Clean Pareto summary across Stages B, C, D, E (separate non-collapsed axes!)
    out = {
        "preservation_forks": pres_stats,
        "phase_b_amortization": amort_rows,
        "stage_c_summary": [r for r in res_c["cells"] if r["budget"] == 4][:12],
        "stage_d_summary": [r for r in res_d["cells"] if r["world"] in ("SD_k30_s0.001", "SD_k100_s0.001")],
        "stage_e_summary": res_e["cells"],
    }
    write_json_checked(root_dir / "EXPERIENCE-ECONOMICS-AND-PARETO-FRONTIER.json", out)
    (root_dir / "EXPERIENCE-ECONOMICS-ATLAS.md").write_text(
        "\n".join([
            "# Stage F: Experience Economics, Preservation & Break-Even Atlas",
            "",
            "All resource dimensions (target queries, calibration queries, wire bytes, compute time, memory) are kept separate with **zero invented scalar utility weights**.",
            "",
            f"- **Selector-Only Persistence Forks (`d=4`):** `prior_maps_exact={pres_stats['prior_maps_exact']}/{pres_stats['total_forks']}`, `donor_off_100pct_escape={pres_stats['donor_off_selector_escape_100']}/{pres_stats['total_forks']}`, `drifted_invalidation_detected={pres_stats['selector_invalidated_drops']}/{pres_stats['total_forks']}`.",
            "",
            "## Phase B ExperienceBasis Amortization Break-Even",
            "| Dim | p | Blind Q/Task | Saved/Later Task | Saved Over H=10 | Full-Map Cal Q (`2^d-1`) |",
            "|---:|---:|---:|---:|---:|---:|",
            *[
                f"| `{r['d']}` | `{r['p_retain']}` | `{r['expected_blind_per_task']:.4f}` | `{r['saved_labels_per_later_task']:.4f}` | `{r['saved_over_10_tasks']:.2f}` | `{r['n_full_map_cal']}` |"
                for r in amort_rows
            ],
            "",
        ]),
        encoding="utf-8",
    )
    if monitor:
        monitor.record_stage("stage_f", time.perf_counter() - t0_w, time.process_time() - t0_c, {"pres_forks": pres_stats["total_forks"]})
    return out
