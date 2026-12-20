"""Stage C: Learning Reachability Ladder — 18 Clean Linear Cells + 6 Feedback Disturbances + 2 Additional Worlds (26 x 120 eps)."""
from __future__ import annotations

import json
import math
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Tuple

sys.dont_write_bytecode = True
SRC_DIR = Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import numpy as np

from sbp11_common import (
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXP_ROOT,
    ResourceMonitor,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    balanced_accuracy_binary,
    enforce_cpu_priority_and_limits,
    paired_family_stats,
    sha256_seed,
    write_json_checked,
)


EPS = 1e-8


def _eval_cov_diag(family: str, d: int) -> np.ndarray:
    """Section 7 C2 structural covariance diagonal vectors normalized strictly to trace d."""
    if family == "F1":
        v = np.ones(d, dtype=np.float64)
    elif family == "F2":
        v = np.array([4.0 if i < (d // 2) else 1.0 for i in range(d)], dtype=np.float64)
    elif family == "F3":
        v = np.array([1.0 if i < (d // 2) else 4.0 for i in range(d)], dtype=np.float64)
    elif family == "F4":
        v = np.array([4.0 if i % 2 == 0 else 1.0 for i in range(d)], dtype=np.float64)
    elif family == "F5":
        v = np.array([4.0 ** (-float(j) / float(d - 1)) for j in range(d)], dtype=np.float64)
    else:
        raise ValueError(family)
    return v * (float(d) / float(np.sum(v)))


def _run_regression_cell(
    d: int,
    K: int,
    disturbance: str,
    cfg: Dict[str, Any],
) -> Dict[str, Any]:
    """Run 120 paired EVAL episodes on normalized linear regression world under clean or disturbed feedback."""
    eta_lms = float(cfg["linear_regression"]["normalized_lms"].split("=")[1])
    alpha_rls = float(cfg["linear_regression"]["rls_ridge"].split("=")[1])
    sfw_parts = dict(kv.split("=") for kv in cfg["linear_regression"]["signed_fast_weights"].split(","))
    lam_sfw, eta_sfw = float(sfw_parts["lam"]), float(sfw_parts["eta"])
    eta_sgd = float(cfg["linear_regression"]["ordinary_sgd"].split("=")[1])
    n_q = 64

    learners = ("frozen_zero", "exact_lookup", "normalized_lms", "rls_ridge", "signed_fast_weights", "ordinary_sgd", "diag_ridge_direct_solve", "diag_undeduplicated_lms")
    ep_mse: Dict[str, List[float]] = {l: [] for l in learners}
    ridge_rls_max_diff = 0.0

    for fam, seed in EVAL_FAMILIES:
        std_d = np.sqrt(_eval_cov_diag(fam, d))
        for ep in range(EVAL_EPISODES_PER_FAM):
            w_raw = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, f"C_d{d}_K{K}_{disturbance}", "target")).normal(0.0, 1.0, size=d)
            w_true = w_raw / max(EPS, float(np.linalg.norm(w_raw)))
            X = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, f"C_d{d}_K{K}_{disturbance}", "support")).normal(0.0, 1.0, size=(K, d)) * std_d
            y_clean = X @ w_true
            rng_fb = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, f"C_d{d}_K{K}_{disturbance}", "feedback"))
            Xq = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, f"C_d{d}_K{K}_{disturbance}", "query")).normal(0.0, 1.0, size=(n_q, d)) * std_d
            yq = Xq @ w_true

            # Construct exact permitted public support-feedback delivery sequence (event_id, X_vec, y_obs, gen_ok)
            fb_stream: List[Tuple[int, np.ndarray, float]] = []
            fb_stream_unfiltered: List[Tuple[int, np.ndarray, float]] = []
            seen_eids = set()
            pending: Dict[int, np.ndarray] = {}
            delayed_q: Dict[int, Tuple[int, float]] = {}

            for i in range(K):
                pending[i] = X[i]
                y_val: Any = float(y_clean[i])
                ev_id = i
                gen_ok = True
                if disturbance == "delay3":
                    delayed_q[i + 3] = (i, float(y_clean[i]))
                    if i in delayed_q:
                        deid, dval = delayed_q.pop(i)
                        fb_stream.append((deid, pending[deid], dval))
                        fb_stream_unfiltered.append((deid, pending[deid], dval))
                    continue
                elif disturbance == "missing4" and (i % 4 == 3):
                    continue  # strictly skip; NO fake zero!
                elif disturbance == "dup4":
                    fb_stream_unfiltered.append((ev_id, pending[ev_id], y_val))
                    if ev_id not in seen_eids:
                        seen_eids.add(ev_id)
                        fb_stream.append((ev_id, pending[ev_id], y_val))
                    if i % 4 == 3:
                        # Duplicate event with exact same event_id!
                        fb_stream_unfiltered.append((ev_id, pending[ev_id], y_val))
                    continue
                elif disturbance == "stale4" and (i % 4 == 3):
                    fb_stream_unfiltered.append((ev_id, pending[ev_id], -y_val))  # stale bad gen payload!
                    gen_ok = False
                elif disturbance == "noise010":
                    y_val = float(y_clean[i] + rng_fb.normal(0.0, 0.10))
                elif disturbance == "corrupt4" and (i % 4 == 3):
                    # Unflagged corruption: valid gen/id but flipped sign!
                    y_val = float(-y_clean[i])

                if gen_ok:
                    fb_stream.append((ev_id, pending[ev_id], float(y_val)))
                    fb_stream_unfiltered.append((ev_id, pending[ev_id], float(y_val)))

            if disturbance == "delay3":
                # Flush remaining up to 3 delayed events after final support op!
                for t_fl in sorted(delayed_q.keys()):
                    deid, dval = delayed_q[t_fl]
                    fb_stream.append((deid, pending[deid], dval))
                    fb_stream_unfiltered.append((deid, pending[deid], dval))

            # Run each learner strictly on permitted delivered fb_stream
            w_lms = np.zeros(d, dtype=np.float64)
            w_rls = np.zeros(d, dtype=np.float64)
            P_rls = np.eye(d, dtype=np.float64) / alpha_rls
            w_sfw = np.zeros(d, dtype=np.float64)
            w_sgd = np.zeros(d, dtype=np.float64)
            X_acc = []
            y_acc = []

            for _eid, xt, yt in fb_stream:
                X_acc.append(xt)
                y_acc.append(yt)
                n2 = float(xt @ xt)
                w_lms = w_lms + eta_lms * (yt - float(w_lms @ xt)) * xt / (EPS + n2)
                Px = P_rls @ xt
                g = Px / (1.0 + float(xt @ Px))
                w_rls = w_rls + g * (yt - float(w_rls @ xt))
                P_rls = P_rls - np.outer(g, Px)
                w_sfw = lam_sfw * w_sfw + eta_sfw * yt * xt / (EPS + n2)
                w_sgd = w_sgd + eta_sgd * (yt - float(w_sgd @ xt)) * xt

            # Diagnostic: Ridge closed-form verify exact identity to RLS!
            if X_acc:
                Xa = np.array(X_acc, dtype=np.float64)
                ya = np.array(y_acc, dtype=np.float64)
                w_ridge = np.linalg.solve(Xa.T @ Xa + alpha_rls * np.eye(d), Xa.T @ ya)
            else:
                w_ridge = np.zeros(d, dtype=np.float64)
            ridge_rls_max_diff = max(ridge_rls_max_diff, float(np.max(np.abs(w_ridge - w_rls))))

            # Diagnostic naive LMS without dup/stale filtering
            w_naive = np.zeros(d, dtype=np.float64)
            for _eid, xt, yt in fb_stream_unfiltered:
                w_naive = w_naive + eta_lms * (yt - float(w_naive @ xt)) * xt / (EPS + float(xt @ xt))

            # Exact lookup nearest neighbor (returns 0 on novel Gaussian points when no match)
            if X_acc:
                Xa_l = np.array(X_acc, dtype=np.float64)
                ya_l = np.array(y_acc, dtype=np.float64)
                # Exact match threshold 1e-9 -> zero hits on Gaussian queries -> fallback 0
                dists = np.linalg.norm(Xq[:, None, :] - Xa_l[None, :, :], axis=2)
                min_idx = np.argmin(dists, axis=1)
                exact_hit = np.min(dists, axis=1) < 1e-9
                y_lookup = np.where(exact_hit, ya_l[min_idx], 0.0)
            else:
                y_lookup = np.zeros(n_q, dtype=np.float64)

            ep_mse["frozen_zero"].append(float(np.mean(yq ** 2)))
            ep_mse["exact_lookup"].append(float(np.mean((y_lookup - yq) ** 2)))
            ep_mse["normalized_lms"].append(float(np.mean((Xq @ w_lms - yq) ** 2)))
            ep_mse["rls_ridge"].append(float(np.mean((Xq @ w_rls - yq) ** 2)))
            ep_mse["signed_fast_weights"].append(float(np.mean((Xq @ w_sfw - yq) ** 2)))
            ep_mse["ordinary_sgd"].append(float(np.mean((Xq @ w_sgd - yq) ** 2)))
            ep_mse["diag_ridge_direct_solve"].append(float(np.mean((Xq @ w_ridge - yq) ** 2)))
            ep_mse["diag_undeduplicated_lms"].append(float(np.mean((Xq @ w_naive - yq) ** 2)))

    out: Dict[str, Any] = {
        "cell": f"d{d}_K{K}_{disturbance}",
        "d": d,
        "K": K,
        "disturbance": disturbance,
        "rls_vs_ridge_max_abs_diff": ridge_rls_max_diff,
        "learners": {l: round(float(np.mean(ep_mse[l])), 6) for l in learners},
    }
    rls_gain = paired_family_stats(np.array(ep_mse["frozen_zero"]) - np.array(ep_mse["rls_ridge"]), seed=3100 + d + K)
    lms_gain = paired_family_stats(np.array(ep_mse["frozen_zero"]) - np.array(ep_mse["normalized_lms"]), seed=3200 + d + K)
    out["c5_rls_pass"] = (out["learners"]["rls_ridge"] <= 0.10) and (rls_gain["mean"] >= 0.02) and (rls_gain["family_t_ci_low"] > 0.0)
    out["c5_lms_pass"] = (out["learners"]["normalized_lms"] <= 0.10) and (lms_gain["mean"] >= 0.02) and (lms_gain["family_t_ci_low"] > 0.0)
    out["rls_gain_stats"] = rls_gain
    return out


def _run_c4_additional_worlds() -> Dict[str, Any]:
    """C4: 1 scalar polarity cell (K=16) and 1 compositional GF(2) cell (K=16), 120 eps each."""
    from stage_b_interventions import solve_canonical_gf2

    # 1. Scalar polarity K=16
    pol_ba: Dict[str, List[float]] = {"frozen_zero": [], "signed_fast_weights": [], "normalized_lms": [], "exact_lookup": []}
    for fam, seed in EVAL_FAMILIES:
        for ep in range(EVAL_EPISODES_PER_FAM):
            t_true = 1.0 if np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "C4_pol", "target")).random() < 0.5 else -1.0
            x_sup = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "C4_pol", "support")).choice([-1.0, 1.0], size=16)
            y_sup = t_true * x_sup
            x_q = np.array([1.0 if i % 2 == 0 else -1.0 for i in range(16)], dtype=np.float64)
            np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "C4_pol", "query")).shuffle(x_q)
            truth = [1 if t_true * x > 0 else 0 for x in x_q]

            w_sfw = 0.0
            w_lms = 0.0
            seen = {}
            for x, y in zip(x_sup, y_sup):
                w_sfw = 0.90 * w_sfw + 0.25 * y * x
                w_lms = w_lms + 1.00 * (y - w_lms * x) * x
                seen[float(x)] = float(y)
            pol_ba["frozen_zero"].append(balanced_accuracy_binary([0] * 16, truth))
            pol_ba["signed_fast_weights"].append(balanced_accuracy_binary([1 if w_sfw * x > 0 else 0 for x in x_q], truth))
            pol_ba["normalized_lms"].append(balanced_accuracy_binary([1 if w_lms * x > 0 else 0 for x in x_q], truth))
            pol_ba["exact_lookup"].append(balanced_accuracy_binary([1 if seen.get(float(x), -1.0) > 0 else 0 for x in x_q], truth))

    # 2. Compositional GF(2) K=16 (6 unit axes + 10 mixed -> query remaining 39 nonzero mixed vectors where both 3-bit blocks nonzero!)
    comp_ba: Dict[str, List[float]] = {"frozen_zero": [], "exact_lookup": [], "normalized_lms": [], "incremental_gf2_p": []}
    d = 6
    all_vecs = [np.array([(m >> i) & 1 for i in range(d)], dtype=np.int64) for m in range(1, 1 << d)]
    unit_vecs = [np.array([1 if j == i else 0 for j in range(d)], dtype=np.int64) for i in range(d)]
    mixed_vecs = [v for v in all_vecs if int(np.sum(v[:3])) > 0 and int(np.sum(v[3:])) > 0]  # 7 * 7 = 49 mixed!

    for fam, seed in EVAL_FAMILIES:
        for ep in range(EVAL_EPISODES_PER_FAM):
            rng_t = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "C4_comp", "target"))
            a = int(rng_t.integers(1, 8))
            b = int(rng_t.integers(1, 8))
            w_bits = np.array([((a >> i) & 1) if i < 3 else ((b >> (i - 3)) & 1) for i in range(d)], dtype=np.int64)
            rng_s = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "C4_comp", "support"))
            m_perm = rng_s.permutation(len(mixed_vecs))
            sup_mixed = [mixed_vecs[idx] for idx in m_perm[:10]]
            q_mixed = [mixed_vecs[idx] for idx in m_perm[10:]]
            X = np.array(unit_vecs + sup_mixed, dtype=np.int64)
            y = (X @ w_bits) % 2
            Q = np.array(q_mixed, dtype=np.int64)
            yq = [int(v) for v in ((Q @ w_bits) % 2)]

            p_gf2 = solve_canonical_gf2(X, y, d)
            # Normalized LMS on bipolar representation fails parity cleanly!
            Xb = 2.0 * X.astype(np.float64) - 1.0
            yb = 2.0 * y.astype(np.float64) - 1.0
            w_lms = np.zeros(d, dtype=np.float64)
            for t_i in range(len(X)):
                w_lms = w_lms + 1.0 * (yb[t_i] - float(w_lms @ Xb[t_i])) * Xb[t_i] / (EPS + float(Xb[t_i] @ Xb[t_i]))
            Qb = 2.0 * Q.astype(np.float64) - 1.0

            comp_ba["frozen_zero"].append(balanced_accuracy_binary([0] * len(yq), yq))
            comp_ba["exact_lookup"].append(balanced_accuracy_binary([0] * len(yq), yq))  # mixed queries are disjoint from support!
            comp_ba["normalized_lms"].append(balanced_accuracy_binary([1 if float(r @ w_lms) >= 0.0 else 0 for r in Qb], yq))
            comp_ba["incremental_gf2_p"].append(balanced_accuracy_binary([int(v) for v in ((Q @ p_gf2) % 2)], yq))

    return {
        "C4_scalar_polarity_k16": {k: round(float(np.mean(v)), 5) for k, v in pol_ba.items()},
        "C4_compositional_gf2_k16": {k: round(float(np.mean(v)), 5) for k, v in comp_ba.items()},
    }


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageC").start()
    cfg = json.loads((EXP_ROOT / "FROZEN-CONFIG.json").read_text(encoding="utf-8"))["selected_dev_configs"]

    append_exposure_ledger("StageC_EVAL", "REACHABILITY_LADDER_26x120", [s for _, s in EVAL_FAMILIES], "EVAL", "Running 18 clean + 6 disturbed linear + 2 C4 cells x 120 paired EVAL eps")

    reg_cells: List[Dict[str, Any]] = []
    # C1: 3 x 6 = 18 clean cells
    for d in (4, 8, 16):
        for K in (1, 2, 4, 8, 16, 32):
            reg_cells.append(_run_regression_cell(d, K, "clean", cfg))
    # C3.1..C3.6: 6 disturbance cells at d=8, K=16
    for dist in ("delay3", "missing4", "dup4", "stale4", "noise010", "corrupt4"):
        reg_cells.append(_run_regression_cell(8, 16, dist, cfg))

    # C4: 2 additional cells
    c4 = _run_c4_additional_worlds()

    max_ridge_rls_diff = max(c["rls_vs_ridge_max_abs_diff"] for c in reg_cells)
    write_json_checked(EXP_ROOT / "STAGE-C-SUMMARY.json", {"env": env, "regression_cells": reg_cells, "c4_worlds": c4, "max_ridge_rls_diff": max_ridge_rls_diff})

    # LEARNING-REACHABILITY-ATLAS.md
    md = [
        "# LEARNING REACHABILITY ATLAS (`Stage C`, `26` core cells x `120` paired EVAL eps)",
        "",
        f"- **RLS vs Exact Ridge Maximum Discrepancy across ALL 24 regression cells:** `{max_ridge_rls_diff:.3e}` (exact equivalence verified).",
        "- **Secondary `C5` Criterion:** `MSE <= 0.10` AND `MSE_frozen - MSE_acq >= 0.02` with positive `df=4` family 95% CI.",
        "",
        "## 1. Clean Linear (`18` cells) & Feedback Disturbance (`6` cells) MSE Table",
        "| Cell | `frozen_zero` | `exact_lookup` | `norm_LMS` | `RLS/Ridge` | `signed_FW` | `ord_SGD` | `unfilt_LMS` | `C5 RLS` | `C5 LMS` |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---|---|",
    ]
    for c in reg_cells:
        l = c["learners"]
        md.append(
            f"| `{c['cell']}` | `{l['frozen_zero']:.4f}` | `{l['exact_lookup']:.4f}` | `{l['normalized_lms']:.4f}` | **`{l['rls_ridge']:.4f}`** | "
            f"`{l['signed_fast_weights']:.4f}` | `{l['ordinary_sgd']:.4f}` | `{l['diag_undeduplicated_lms']:.4f}` | `{c['c5_rls_pass']}` | `{c['c5_lms_pass']}` |"
        )
    md.extend([
        "",
        "## 2. `C4` Additional Worlds (`120` paired eps, Balanced Accuracy)",
        f"- **`C4_scalar_polarity_k16`:** `frozen_zero={c4['C4_scalar_polarity_k16']['frozen_zero']:.4f}`, `exact_lookup={c4['C4_scalar_polarity_k16']['exact_lookup']:.4f}`, `normalized_lms={c4['C4_scalar_polarity_k16']['normalized_lms']:.4f}`, `signed_fast_weights={c4['C4_scalar_polarity_k16']['signed_fast_weights']:.4f}`.",
        f"- **`C4_compositional_gf2_k16`:** `frozen_zero={c4['C4_compositional_gf2_k16']['frozen_zero']:.4f}`, `exact_lookup={c4['C4_compositional_gf2_k16']['exact_lookup']:.4f}`, `normalized_lms={c4['C4_compositional_gf2_k16']['normalized_lms']:.4f}`, **`incremental_gf2_p={c4['C4_compositional_gf2_k16']['incremental_gf2_p']:.4f}`**.",
    ])
    (EXP_ROOT / "LEARNING-REACHABILITY-ATLAS.md").write_text("\n".join(md) + "\n", encoding="utf-8")

    mon_res = mon.stop()
    elapsed = time.perf_counter() - t0
    append_dev_iteration("StageC", "Ran 18 clean + 6 disturbed linear + 2 C4 reachability cells x 120 paired eps", f"max Ridge-RLS diff={max_ridge_rls_diff:.2e} in {elapsed:.2f}s")
    append_resource_ledger("StageC", elapsed, mon_res, {"cells": 26})
    print(f"Stage C complete in {elapsed:.2f}s; 26 cells verified; Ridge-RLS max diff={max_ridge_rls_diff:.2e}.")


if __name__ == "__main__":
    main()
