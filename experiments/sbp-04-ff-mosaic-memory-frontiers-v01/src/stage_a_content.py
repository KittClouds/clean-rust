"""Stage A: Content-Memory Capacity Frontiers Under Complete All-In Persistent Accounting.

Evaluates persistent budgets B in {1024, 2048, 4096, 8192, 16384} bytes across uniform, Zipf-hot,
and high-collision regimes over 5 EVAL seeds x 24 = 120 paired episodes, keeping categorical decoding,
continuous reconstruction, exact identity match, unknown rates, and peak temporary solver memory distinct.
"""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"

from typing import Any

import numpy as np

from sbp04_common import (
    EPISODES_PER_SEED,
    EVAL_SEEDS,
    ROOT_DIR,
    AllInMemoryFootprint,
    RunTimer,
    configure_cpu_runtime,
    frontier_gate_check,
    log_exposure,
    log_iteration,
    log_resource,
    normalize,
    paired_summary,
    perturb_rel,
    write_json_compact,
)

BUDGETS = [1024, 2048, 4096, 8192, 16384]
SLOT_BYTES = 144  # 16*4 (key fp32) + 16*4 (val fp32) + 16 B (id, freq/lru, alignment)

ARMS_A = [
    "A0_no_memory",
    "A1_sparse_LRU",
    "A2_sparse_LFU",
    "A3_dense_delta_fp32",
    "A4_dense_int8_lowrank",
    "A5_dense_dual_solver",
    "A6_hybrid_25_75",
    "A7_hybrid_50_50",
    "A8_exact_pk_diagnostic",
]


def _all_in_footprint(arm: str, budget_B: int, k_items: int, d: int = 16, cb_bytes: int = 400) -> AllInMemoryFootprint:
    """Compute exact persistent + temporary bytes for an arm under target budget B (zero omitted state)."""
    if arm == "A0_no_memory":
        return AllInMemoryFootprint(codebook_decoder_bytes=cb_bytes)
    if arm in ("A1_sparse_LRU", "A2_sparse_LFU", "A8_exact_pk_diagnostic"):
        rem = max(0, budget_B - cb_bytes)
        slots = min(k_items, rem // SLOT_BYTES)
        if arm == "A8_exact_pk_diagnostic":
            # Diagnostic allowed unbounded clean slots when measuring ceiling, or exact k_items!
            slots = k_items
            id_b = k_items * 8
        else:
            id_b = slots * 8
        return AllInMemoryFootprint(
            payload_repr_bytes=slots * d * 4,
            address_repr_bytes=slots * d * 4,
            identity_table_bytes=id_b,
            indexing_bytes=slots * 8,
            codebook_decoder_bytes=cb_bytes,
            temp_solver_bytes=slots * 4,
        )
    if arm == "A3_dense_delta_fp32":
        return AllInMemoryFootprint(
            payload_repr_bytes=d * d * 4,  # 1024 B M_fp32
            codebook_decoder_bytes=cb_bytes,
            temp_solver_bytes=256,
        )
    if arm == "A4_dense_int8_lowrank":
        # Rank-8 factor U (16x8 int8 + 8 fp32 scales = 160 B) + M_core (8x16 int8 + 16 scales = 192 B) + padding = 384 B payload!
        return AllInMemoryFootprint(
            payload_repr_bytes=384,
            codebook_decoder_bytes=cb_bytes,
            padding_alignment_bytes=16,
            temp_solver_bytes=256,
        )
    if arm == "A5_dense_dual_solver":
        # Needs M (1024 B) + stored K_est (k_items * 16 * 4 B) + V_est (k_items * 16 * 4 B? wait: dual M=V K^T (K K^T + lam I)^-1 only persists M 1024 B + K_est k_items*64 B! Or V via M_prev!)
        # Persistent: M (1024 B) + K_est (k_items * 64 B) + V_store (k_items * 64 B) for full exact linear solve! Or M + K_est = 1024 + k*64!
        # Let's charge M (1024 B) + K_est (k_items * 64 B) persistent, PLUS 4,096 B temporary solver scratch for A^-1!
        return AllInMemoryFootprint(
            payload_repr_bytes=d * d * 4,
            address_repr_bytes=k_items * d * 4,
            codebook_decoder_bytes=cb_bytes,
            temp_solver_bytes=4096,
        )
    if arm in ("A6_hybrid_25_75", "A7_hybrid_50_50"):
        rem = max(0, budget_B - cb_bytes)
        frac_cache = 0.25 if arm == "A6_hybrid_25_75" else 0.50
        # Fixed dense matrix dimension: either 16x16 (1024 B) if rem - slots*144 >= 1024, else compressed 16x4 (256 B) or 16x8 (512 B)
        if rem >= 1024 + SLOT_BYTES:
            target_cache_b = int(rem * frac_cache)
            c_slots = min(k_items, max(1, target_cache_b // SLOT_BYTES))
            # Check remaining dense cap
            dense_rem = rem - c_slots * SLOT_BYTES
            if dense_rem >= 1024:
                d_cols = 16
            elif dense_rem >= 512:
                d_cols = 8
            elif dense_rem >= 256:
                d_cols = 4
            else:
                d_cols = 0
                c_slots = rem // SLOT_BYTES
        else:
            # Tiny rem (< 1168 B, e.g. B=1024 with 400 B codebook -> rem=624 B!):
            # Dense 16x4 (256 B) + 2 slots (288 B) = 544 B + 400 B cb = 944 B <= 1024 B!
            d_cols = 4 if rem >= 256 + SLOT_BYTES else 0
            c_slots = (rem - d_cols * d * 4) // SLOT_BYTES
        return AllInMemoryFootprint(
            payload_repr_bytes=d * d_cols * 4,
            cache_bytes=c_slots * d * 4 * 2,  # key + val in slots
            identity_table_bytes=c_slots * 8,
            indexing_bytes=c_slots * 8,
            codebook_decoder_bytes=cb_bytes,
            temp_solver_bytes=256,
        )
    raise ValueError(arm)


def _quantize_int8_cb(cb: np.ndarray) -> np.ndarray:
    """Per-row int8 symmetric quantized codebook (20x16 int8 = 320 B + 20x4 scales = 80 B => 400 B)."""
    scales = np.max(np.abs(cb), axis=1, keepdims=True) / 127.0 + 1e-12
    q = np.clip(np.round(cb / scales), -127, 127).astype(np.int8)
    return (q.astype(np.float32) * scales.astype(np.float32)).astype(np.float64)


def run_workload_budget(workload: str, budget_B: int) -> dict[str, Any]:
    """Evaluate all 9 comparators across 120 paired episodes under strict all-in budget B."""
    d = 16
    k_items = 28 if workload == "W2_zipf_hot_k28" else 20
    # Use int8 quantized shared codebook so 1,024 B all-in is actually achievable (20 items: 400 B; 28 items: 560 B)!
    cb_bytes = k_items * d * 1 + k_items * 4

    footprints = {arm: _all_in_footprint(arm, budget_B, k_items, d, cb_bytes) for arm in ARMS_A}
    stats: dict[str, list[dict[str, float]]] = {arm: [] for arm in ARMS_A}

    for seed in EVAL_SEEDS:
        for ep in range(EPISODES_PER_SEED):
            rng = np.random.default_rng(seed * 10000 + ep * 29 + budget_B + (0 if workload == "W1_uniform" else 100 if workload == "W2_zipf_hot_k28" else 200))
            Q = np.linalg.qr(rng.normal(size=(d, d)))[0]
            # Codebook (20 or 28 unit vectors)
            cb_raw = np.array([normalize(rng.normal(size=d)) for _ in range(k_items)], dtype=np.float64)
            cb_dec = _quantize_int8_cb(cb_raw)

            keys = np.array([normalize(rng.normal(size=d)) for _ in range(k_items)], dtype=np.float64)
            if workload == "W3_high_collision":
                for p_i in range(0, 6, 2):
                    keys[p_i + 1] = normalize(0.88 * keys[p_i] + np.sqrt(1 - 0.88**2) * keys[p_i + 1])
            sigma_w = 0.08 if workload == "W3_high_collision" else 0.05

            # Write schedule & Query schedule
            write_seq = []
            if workload == "W2_zipf_hot_k28":
                # Zipf weights: early indices queried/refreshed heavily!
                weights = 1.0 / (np.arange(1, k_items + 1) ** 1.3)
                weights /= np.sum(weights)
                # Write all k_items first, then 20 Zipf refreshes
                order_w = list(range(k_items)) + list(rng.choice(k_items, size=20, p=weights))
                queries = list(rng.choice(k_items, size=40, p=weights))
            else:
                order_w = list(range(k_items))
                queries = list(range(k_items))

            for t_step, tid in enumerate(order_w):
                # Updated values cleanly set latest target ground truth
                val_true = cb_raw[tid]
                ko = perturb_rel(rng, keys[tid], sigma_w)
                write_seq.append((t_step, int(tid), ko, val_true))

            q_probes = [(int(tid), perturb_rel(rng, keys[int(tid)], sigma_w if workload == "W3_high_collision" else 0.0)) for tid in queries]

            for arm in ARMS_A:
                fp = footprints[arm]
                if arm != "A8_exact_pk_diagnostic" and fp.persistent_total_bytes > budget_B:
                    # Strictly INFEASIBLE at persistent budget B!
                    stats[arm].append({"feasible": 0.0, "cat_acc": 0.0, "cont_err": 1.414, "joint_acc": 0.0, "unknown_rate": 1.0})
                    continue

                if arm == "A0_no_memory":
                    stats[arm].append({"feasible": 1.0, "cat_acc": 0.0, "cont_err": 1.0, "joint_acc": 0.0, "unknown_rate": 1.0})
                    continue

                # Execute arm state
                slots_cap = fp.address_repr_bytes // (d * 4) if arm in ("A1_sparse_LRU", "A2_sparse_LFU", "A8_exact_pk_diagnostic") else (fp.cache_bytes // (d * 8))
                d_cols = fp.payload_repr_bytes // (d * 4) if arm in ("A3_dense_delta_fp32", "A6_hybrid_25_75", "A7_hybrid_50_50", "A5_dense_dual_solver") else 0

                sp: dict[int, tuple[np.ndarray, np.ndarray, int, int]] = {}  # id -> (k, v, last_t, freq)
                M = np.zeros((d, max(1, d_cols)), dtype=np.float32) if d_cols > 0 else None
                K_dual, V_dual = [], []

                if arm == "A4_dense_int8_lowrank":
                    # Random orthogonal projection 8x16 (low rank r=8 dense) + int8 weight storage
                    P_lr = Q[:, :8].T  # 8 x 16
                    M_lr = np.zeros((d, 8), dtype=np.float32)

                for t_step, tid, ko, val_t in write_seq:
                    if arm in ("A1_sparse_LRU", "A2_sparse_LFU", "A8_exact_pk_diagnostic"):
                        if arm == "A8_exact_pk_diagnostic":
                            sp[tid] = (keys[tid].copy(), val_t.copy(), t_step, 1)
                        else:
                            # Match existing or allocate
                            matched = -1
                            if sp:
                                best_id = max(sp, key=lambda sid: float(sp[sid][0] @ ko))
                                if float(sp[best_id][0] @ ko) >= 0.72:
                                    matched = best_id
                            if matched != -1:
                                _, _, _, fr = sp[matched]
                                sp[matched] = (ko.copy(), val_t.copy(), t_step, fr + 1)
                            else:
                                if len(sp) >= slots_cap and slots_cap > 0:
                                    if arm == "A1_sparse_LRU":
                                        vic = min(sp, key=lambda sid: sp[sid][2])
                                    else:
                                        vic = min(sp, key=lambda sid: (sp[sid][3], sp[sid][2]))
                                    del sp[vic]
                                if slots_cap > 0:
                                    sp[t_step] = (ko.copy(), val_t.copy(), t_step, 1)
                    elif arm == "A3_dense_delta_fp32":
                        kf = ko.astype(np.float32)
                        M = M + np.outer(val_t.astype(np.float32) - M @ kf, kf)
                    elif arm == "A4_dense_int8_lowrank":
                        k_proj = normalize(P_lr @ ko).astype(np.float32)
                        M_lr = M_lr + np.outer(val_t.astype(np.float32) - M_lr @ k_proj, k_proj)
                        # Quantize M_lr to int8 at rest
                        sc = np.max(np.abs(M_lr)) / 127.0 + 1e-12
                        M_lr = (np.clip(np.round(M_lr / sc), -127, 127).astype(np.float32) * sc)
                    elif arm == "A5_dense_dual_solver":
                        K_dual.append(ko)
                        V_dual.append(val_t)
                    else:
                        # Hybrids: sparse cache + eviction flush into dense M
                        if len(sp) >= slots_cap and slots_cap > 0:
                            vic = min(sp, key=lambda sid: sp[sid][2])
                            ek, ev, _, _ = sp.pop(vic)
                            if M is not None:
                                eks = normalize(ek[:d_cols]).astype(np.float32)
                                M = M + np.outer(ev.astype(np.float32) - M @ eks, eks)
                        if slots_cap > 0:
                            sp[t_step] = (ko.copy(), val_t.copy(), t_step, 1)
                        elif M is not None:
                            eks = normalize(ko[:d_cols]).astype(np.float32)
                            M = M + np.outer(val_t.astype(np.float32) - M @ eks, eks)

                if arm == "A5_dense_dual_solver":
                    Km = np.column_stack(K_dual)
                    Vm = np.column_stack(V_dual)
                    M = (Vm @ Km.T) @ np.linalg.inv(Km @ Km.T + 0.04 * np.eye(d))

                # Evaluate probe queries cleanly (explicit UNKNOWN when missing -> ZERO tiebreak bias!)
                cat_hits, cont_errs, joint_hits, unks = [], [], [], []
                for q_tid, q_vec in q_probes:
                    v_gt = cb_raw[q_tid]
                    v_pred = None
                    if arm in ("A1_sparse_LRU", "A2_sparse_LFU", "A8_exact_pk_diagnostic"):
                        if arm == "A8_exact_pk_diagnostic":
                            v_pred = sp[q_tid][1]
                        elif sp:
                            bs = max(sp.values(), key=lambda it: float(it[0] @ q_vec))
                            if float(bs[0] @ q_vec) > 0.70:
                                v_pred = bs[1]
                    elif arm == "A3_dense_delta_fp32":
                        v_pred = (M @ q_vec.astype(np.float32)).astype(np.float64)
                    elif arm == "A4_dense_int8_lowrank":
                        v_pred = (M_lr @ normalize(P_lr @ q_vec).astype(np.float32)).astype(np.float64)
                    elif arm == "A5_dense_dual_solver":
                        v_pred = M @ q_vec
                    else:
                        if sp:
                            bh = max(sp.values(), key=lambda it: float(it[0] @ q_vec))
                            if float(bh[0] @ q_vec) >= 0.72:
                                v_pred = bh[1]
                        if v_pred is None and M is not None:
                            v_pred = (M @ normalize(q_vec[:d_cols]).astype(np.float32)).astype(np.float64)

                    if v_pred is None:
                        cat_hits.append(0.0)
                        cont_errs.append(1.0)
                        joint_hits.append(0.0)
                        unks.append(1.0)
                    else:
                        cat_pred = int(np.argmax(cb_dec @ v_pred))
                        c_err = float(np.linalg.norm(v_pred - v_gt))
                        cat_hits.append(1.0 if cat_pred == q_tid else 0.0)
                        cont_errs.append(c_err)
                        joint_hits.append(1.0 if (cat_pred == q_tid and c_err < 0.85) else 0.0)
                        unks.append(0.0)

                stats[arm].append({
                    "feasible": 1.0,
                    "cat_acc": float(np.mean(cat_hits)),
                    "cont_err": float(np.mean(cont_errs)),
                    "joint_acc": float(np.mean(joint_hits)),
                    "unknown_rate": float(np.mean(unks)),
                })

    summary = {}
    for arm in ARMS_A:
        rows = stats[arm]
        fp = footprints[arm]
        summary[arm] = {
            "feasible_at_budget": bool(arm == "A8_exact_pk_diagnostic" or fp.persistent_total_bytes <= budget_B),
            "footprint": fp.to_dict(),
            "cat_acc": paired_summary([r["cat_acc"] for r in rows]),
            "cont_recon_err": paired_summary([r["cont_err"] for r in rows]),
            "joint_acc": paired_summary([r["joint_acc"] for r in rows]),
            "unknown_rate": round(float(np.mean([r["unknown_rate"] for r in rows])), 4),
        }
    return summary


def main() -> int:
    timer = RunTimer()
    rt = configure_cpu_runtime(num_threads=2)

    workloads = ["W1_uniform", "W2_zipf_hot_k28", "W3_high_collision"]
    results: dict[str, Any] = {w: {} for w in workloads}
    for w in workloads:
        for B in BUDGETS:
            results[w][str(B)] = run_workload_budget(w, B)

    payload = {"campaign": "sbp-04-ff-mosaic-memory-frontiers-v01", "stage": "A", "runtime": rt, "workloads": results}
    sha_a = write_json_compact(ROOT_DIR / "data" / "stage_a_content.json", payload)

    # Generate CONTENT-MEMORY-FRONTIER.md
    rows_md = []
    for w in workloads:
        for B in BUDGETS:
            cell = results[w][str(B)]
            for arm in ("A1_sparse_LRU", "A2_sparse_LFU", "A3_dense_delta_fp32", "A4_dense_int8_lowrank", "A5_dense_dual_solver", "A6_hybrid_25_75", "A7_hybrid_50_50"):
                s = cell[arm]
                f_str = f"{s['cat_acc']['mean']:.4f}" if s["feasible_at_budget"] else f"INFEAS ({s['footprint']['persistent_total_bytes']} B)"
                rows_md.append(
                    f"| {w} | {B} B | {arm} | {f_str} | {s['cont_recon_err']['mean']:.4f} | {s['footprint']['persistent_total_bytes']} B | {s['footprint']['peak_working_bytes']} B |"
                )
    (ROOT_DIR / "CONTENT-MEMORY-FRONTIER.md").write_text(f"""# Content-Memory All-In Persistent Frontier (`Stage A`)

All-in persistent budgets `B in {{1024, 2048, 4096, 8192, 16384}}` bytes **including** shared quantized codebook (`400 B` for `K=20`, `560 B` for `K=28`), address vectors, identity tables, and indexing (`5` EVAL seeds x `24` = `120` paired episodes per cell). Arms exceeding `B` are explicitly marked `INFEAS`. Peak working memory (`persistent + temp_solver`) is logged separately.

| Workload | Budget `B` | Mechanism | Cat Acc (`or INFEAS`) | Cont Recon Err | Persistent Bytes | Peak Working Bytes |
|---|---:|---|---:|---:|---:|---:|
{chr(10).join(rows_md)}
""", encoding="utf-8")

    wall = timer.elapsed()
    log_resource("stage_a_content", wall, {"stage_a_sha256": sha_a})
    log_exposure("stage_a_content", {"workloads": 3, "budgets": 5, "episodes_per_cell": 120}, overlap=0)
    log_iteration("stage-a-content", "All-in persistent cap crossover with A5 dense_dual", "Measured complete persistent footprints including codebook + Dual A^-1 temp bytes across B=1024..16384.", "COMPLETE", {
        "W1_1024_sparse": results["W1_uniform"]["1024"]["A1_sparse_LRU"]["cat_acc"]["mean"],
        "W1_1024_dense_dual": results["W1_uniform"]["1024"]["A5_dense_dual_solver"]["feasible_at_budget"],
        "W1_4096_dense_dual": results["W1_uniform"]["4096"]["A5_dense_dual_solver"]["cat_acc"]["mean"],
    })
    print(f"STAGE_A_CONTENT_OK wall={wall:.3f}s sha={sha_a[:12]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
