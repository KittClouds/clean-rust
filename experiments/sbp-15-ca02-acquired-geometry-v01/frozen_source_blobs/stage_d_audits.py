"""CA-2 Stage D: Equal-Budget Audits, Constrained Candidate Bank & Stress Noise Models."""
from __future__ import annotations

import os
import sys

for _env_k in (
    "OMP_NUM_THREADS",
    "OPENBLAS_NUM_THREADS",
    "MKL_NUM_THREADS",
    "NUMEXPR_NUM_THREADS",
    "VECLIB_MAXIMUM_THREADS",
):
    os.environ.setdefault(_env_k, "1")
sys.dont_write_bytecode = True

import math
import pathlib
import time
from typing import Any, Callable, Dict, List, Optional, Tuple

import numpy as np

from ca02_common import (
    EVAL_FAMILY_SEEDS,
    FAMILIES,
    ResourceLedgerMonitor,
    eval_map_metrics,
    quantile_summary,
    sample_audit_slot_noise,
    sample_random_unit_direction,
    stratified_bootstrap_paired,
    svd_solve_right,
    write_json_checked,
)
from stage_b_continuous import generate_chain_episode, solve_r9_joint_eiv


def _weighted_svd_solve_right(A: np.ndarray, Y: np.ndarray, col_stds: np.ndarray) -> Tuple[Optional[np.ndarray], bool]:
    w = 1.0 / np.maximum(col_stds, 1e-12)
    A_w = A * w[None, :]
    Y_w = Y * w[None, :]
    B_hat, ok, _ = svd_solve_right(A_w, Y_w)
    return B_hat, ok


def _select_from_bank(
    bank: np.ndarray,
    used_mask: np.ndarray,
    G: np.ndarray,
    u_weak: np.ndarray,
    criterion: str,
    col_var_fn: Optional[Callable[[np.ndarray], float]] = None,
) -> int:
    best_idx = -1
    best_score = -float("inf") if criterion != "A" else float("inf")
    for idx in range(bank.shape[1]):
        if used_mask[idx]:
            continue
        v = bank[:, idx]
        inv_var = 1.0 if col_var_fn is None else (1.0 / max(col_var_fn(v), 1e-18))
        if criterion == "nearest_weak":
            score = abs(float(np.dot(v, u_weak)))
            if score > best_score + 1e-15:
                best_score = score
                best_idx = idx
        elif criterion == "E":
            G_new = G + inv_var * np.outer(v, v)
            score = float(np.linalg.eigvalsh(G_new)[0])
            if score > best_score + 1e-15:
                best_score = score
                best_idx = idx
        elif criterion == "A":
            G_new = G + inv_var * np.outer(v, v)
            eigs = np.linalg.eigvalsh(G_new)
            score = float(np.sum(1.0 / eigs)) if eigs[0] > 1e-15 else float("inf")
            if score < best_score - 1e-15:
                best_score = score
                best_idx = idx
        elif criterion == "D":
            G_new = G + inv_var * np.outer(v, v)
            sign, logdet = np.linalg.slogdet(G_new)
            score = float(logdet) if sign > 0 else -float("inf")
            if score > best_score + 1e-15:
                best_score = score
                best_idx = idx
    return best_idx if best_idx >= 0 else int(np.argmax(~used_mask))


def _weakest_and_strongest_u(A: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    U, _, _ = np.linalg.svd(A, full_matrices=False)
    return U[:, -1].copy(), U[:, 0].copy()


def run_stage_d(root_dir: pathlib.Path, monitor: Optional[ResourceLedgerMonitor] = None) -> Dict[str, Any]:
    t0_w = time.perf_counter()
    t0_c = time.process_time()

    d = 4
    n = 2 * d
    kx = 1.0
    sigma = 0.001
    budgets = [0, 1, 2, d]

    primary_results: Dict[str, Any] = {}
    stratified_contrasts: Dict[str, Any] = {}

    for kappa in (1.0, 10.0, 30.0, 100.0):
        cid = f"D_k{int(kappa)}_s0.001"
        policies_b = {
            0: ["D0_no_audit"],
            1: ["D1_cyclic", "D2_random", "D3_weakest", "D4_strongest", "D5_bank_weak", "D6_bank_E", "D7_bank_A", "D8_bank_D"],
            2: ["D1_cyclic", "D2_random", "D3_weakest", "D4_strongest", "D5_bank_weak", "D6_bank_E", "D7_bank_A", "D8_bank_D"],
            d: ["D1_cyclic", "D2_random", "D3_weakest", "D4_strongest", "D5_bank_weak", "D6_bank_E", "D7_bank_A", "D8_bank_D", "D_direct_only_d"],
        }
        if kappa == 30.0:
            policies_b[1].append("D3_weakest_R9")
            policies_b[2].append("D3_weakest_R9")

        store: Dict[int, Dict[str, Dict[str, List[float]]]] = {
            b: {p: {"relF": [], "bloss": [], "comp": [], **{f: [] for f in FAMILIES}} for p in ps}
            for b, ps in policies_b.items()
        }

        for fam in FAMILIES:
            fseed = EVAL_FAMILY_SEEDS[fam]
            for ep_idx in range(24):
                ep = generate_chain_episode("EVAL", fam, fseed, ep_idx, d, 2, n, kappa, kx, sigma)
                Ms, Xs, Ys, Zs = ep["Ms"], ep["Xs"], ep["Ys"], ep["Zs"]
                H0, ok0, _ = svd_solve_right(Xs[0], Ys[0])
                assert ok0 and H0 is not None
                A_base = H0 @ Xs[1]
                Y_base = Ys[1]

                # Public candidate bank: 32 random unit + d basis = 36 dirs
                bank_rand = np.column_stack([
                    sample_random_unit_direction("EVAL", fam, fseed, ep_idx, 1, 100 + s_idx, d)
                    for s_idx in range(32)
                ])
                bank = np.hstack([bank_rand, np.eye(d, dtype=np.float64)])  # (d, 36)
                # Exogenous slot noise for slots 0..d-1
                slot_noise = [
                    sample_audit_slot_noise("EVAL", fam, fseed, ep_idx, 1, slot, d, sigma)
                    for slot in range(d)
                ]
                slot_rand_dirs = [
                    sample_random_unit_direction("EVAL", fam, fseed, ep_idx, 1, slot, d)
                    for slot in range(d)
                ]

                def _record(b: int, pname: str, M1_hat: Optional[np.ndarray], ok: bool) -> None:
                    met = eval_map_metrics(M1_hat, Ms[1], Zs[1], deferred=(not ok))
                    store[b][pname]["relF"].append(met["relF"] if met["finite"] else 1.0)
                    store[b][pname]["bloss"].append(met["bounded_loss"])
                    store[b][pname]["comp"].append(1.0 if met["full_competent"] else 0.0)
                    store[b][pname][fam].append(met["bounded_loss"])

                # Budget 0
                M1_0, ok1_0, _ = svd_solve_right(A_base, Y_base)
                _record(0, "D0_no_audit", M1_0, ok1_0)

                # Budgets 1, 2, d
                for b in (1, 2, d):
                    # D1 cyclic
                    V1 = np.eye(d)[:, :b]
                    Y1_a = Ms[1] @ V1 + np.column_stack(slot_noise[:b])
                    M_d1, ok_d1, _ = svd_solve_right(np.hstack([A_base, V1]), np.hstack([Y_base, Y1_a]))
                    _record(b, "D1_cyclic", M_d1, ok_d1)

                    # D2 random unconstrained
                    V2 = np.column_stack(slot_rand_dirs[:b])
                    Y2_a = Ms[1] @ V2 + np.column_stack(slot_noise[:b])
                    M_d2, ok_d2, _ = svd_solve_right(np.hstack([A_base, V2]), np.hstack([Y_base, Y2_a]))
                    _record(b, "D2_random", M_d2, ok_d2)

                    # D3 sequential weakest
                    A_w, Y_w = A_base.copy(), Y_base.copy()
                    Vs_w = []
                    Ys_w = []
                    for s in range(b):
                        u_wk, _ = _weakest_and_strongest_u(A_w)
                        y_wk = Ms[1] @ u_wk + slot_noise[s]
                        A_w = np.column_stack([A_w, u_wk])
                        Y_w = np.column_stack([Y_w, y_wk])
                        Vs_w.append(u_wk)
                        Ys_w.append(y_wk)
                    M_d3, ok_d3, _ = svd_solve_right(A_w, Y_w)
                    _record(b, "D3_weakest", M_d3, ok_d3)

                    if kappa == 30.0 and b in (1, 2):
                        V_w_mat = np.column_stack(Vs_w)
                        Y_w_mat = np.column_stack(Ys_w)
                        Ms_r9, _ = solve_r9_joint_eiv(
                            Xs[:2], Ys[:2], [H0, M_d3], sigma=sigma,
                            audit_Vs=[None, V_w_mat], audit_Ys=[None, Y_w_mat],
                            max_nfev=80, tol=1e-9,
                        )
                        _record(b, "D3_weakest_R9", Ms_r9[1], True)

                    # D4 sequential strongest
                    A_s, Y_s = A_base.copy(), Y_base.copy()
                    for s in range(b):
                        _, u_st = _weakest_and_strongest_u(A_s)
                        y_st = Ms[1] @ u_st + slot_noise[s]
                        A_s = np.column_stack([A_s, u_st])
                        Y_s = np.column_stack([Y_s, y_st])
                    M_d4, ok_d4, _ = svd_solve_right(A_s, Y_s)
                    _record(b, "D4_strongest", M_d4, ok_d4)

                    # Bank selectors D5..D8
                    for crit, pname in [("nearest_weak", "D5_bank_weak"), ("E", "D6_bank_E"), ("A", "D7_bank_A"), ("D", "D8_bank_D")]:
                        used = np.zeros(bank.shape[1], dtype=bool)
                        A_b, Y_b = A_base.copy(), Y_base.copy()
                        G_b = A_b @ A_b.T
                        for s in range(b):
                            u_wk, _ = _weakest_and_strongest_u(A_b)
                            idx = _select_from_bank(bank, used, G_b, u_wk, crit)
                            used[idx] = True
                            v_sel = bank[:, idx]
                            y_sel = Ms[1] @ v_sel + slot_noise[s]
                            A_b = np.column_stack([A_b, v_sel])
                            Y_b = np.column_stack([Y_b, y_sel])
                            G_b = G_b + np.outer(v_sel, v_sel)
                        M_bk, ok_bk, _ = svd_solve_right(A_b, Y_b)
                        _record(b, pname, M_bk, ok_bk)

                    if b == d:
                        V_eye = np.eye(d)
                        Y_dir = Ms[1] @ V_eye + np.column_stack(slot_noise[:d])
                        M_dir, ok_dir, _ = svd_solve_right(V_eye, Y_dir)
                        _record(d, "D_direct_only_d", M_dir, ok_dir)

        primary_results[cid] = {
            f"budget_{b}": {
                p: {
                    "relF_summary": quantile_summary(store[b][p]["relF"]),
                    "bounded_loss_mean": float(np.mean(store[b][p]["bloss"])),
                    "full_competent_fraction": float(np.mean(store[b][p]["comp"])),
                }
                for p in ps
            }
            for b, ps in policies_b.items()
        }
        if kappa in (30.0, 100.0):
            stratified_contrasts[f"{cid}_b1_weak_vs_random"] = stratified_bootstrap_paired(
                store[1]["D3_weakest"], store[1]["D2_random"], f"D_{cid}_b1_weak_vs_rand"
            )
            stratified_contrasts[f"{cid}_b1_bankE_vs_random"] = stratified_bootstrap_paired(
                store[1]["D6_bank_E"], store[1]["D2_random"], f"D_{cid}_b1_bankE_vs_rand"
            )

    # Mandatory 2x120 Stress Cells at kappa=30, sigma=0.001, budget=1
    stress_results: Dict[str, Any] = {}
    for stress_name in ("D9_aniso_output_noise", "D9_dir_dependent_noise"):
        st_store: Dict[str, Dict[str, List[float]]] = {
            p: {"relF": [], "bloss": [], "comp": [], **{f: [] for f in FAMILIES}}
            for p in ("random", "unweighted_E_opt", "weighted_E_opt", "weighted_A_opt", "weighted_D_opt")
        }
        out_stds = np.array([0.001, 0.001, 0.001, 0.01], dtype=np.float64)
        for fam in FAMILIES:
            fseed = EVAL_FAMILY_SEEDS[fam]
            for ep_idx in range(24):
                ep = generate_chain_episode("EVAL", fam, fseed, ep_idx, d, 2, n, 30.0, kx, 0.001)
                Ms, Xs, Ys, Zs = ep["Ms"], ep["Xs"], ep["Ys"], ep["Zs"]
                H0, _, _ = svd_solve_right(Xs[0], Ys[0])
                assert H0 is not None
                A_base = H0 @ Xs[1]
                Y_base = Ys[1]
                u_weak_init, _ = _weakest_and_strongest_u(A_base)
                bank_rand = np.column_stack([
                    sample_random_unit_direction("EVAL", fam, fseed, ep_idx, 1, 100 + s_idx, d)
                    for s_idx in range(32)
                ])
                bank = np.hstack([bank_rand, np.eye(d, dtype=np.float64)])
                z_aud = sample_audit_slot_noise("EVAL", fam, fseed, ep_idx, 1, 0, d, 1.0)  # unit std base

                if stress_name == "D9_aniso_output_noise":
                    # Fixed output coord stds [0.001, 0.001, 0.001, 0.01]; input direction std = 0.001 except output noise scales per row
                    def var_fn(v: np.ndarray) -> float:
                        return 0.001 ** 2
                    # Note: for fixed design cols, GLS on linear system minimizes trace(W^{-1} cov)
                    def solve_audit(v: np.ndarray) -> Tuple[Optional[np.ndarray], bool]:
                        y_a = Ms[1] @ v + out_stds * z_aud
                        # Homoscedastic along columns of X_1 (std 0.001) -> approximate weighted column std using rms(out_stds)
                        # Row-wise unweighted is mathematically identical to weighted when all columns share identical row cov!
                        return _weighted_svd_solve_right(
                            np.column_stack([A_base, v]), np.column_stack([Y_base, y_a]),
                            np.array([0.001] * A_base.shape[1] + [float(np.sqrt(np.mean(out_stds**2)))])
                        )
                    G_base = (A_base @ A_base.T) / (0.001 ** 2)
                else:
                    def var_fn(v: np.ndarray) -> float:
                        s_v = 0.001 * (1.0 + 9.0 * (float(np.dot(v, u_weak_init)) ** 2))
                        return s_v * s_v
                    def solve_audit(v: np.ndarray) -> Tuple[Optional[np.ndarray], bool]:
                        s_v = math.sqrt(var_fn(v))
                        y_a = Ms[1] @ v + s_v * z_aud
                        return _weighted_svd_solve_right(
                            np.column_stack([A_base, v]), np.column_stack([Y_base, y_a]),
                            np.array([0.001] * A_base.shape[1] + [s_v])
                        )
                    G_base = (A_base @ A_base.T) / (0.001 ** 2)

                # Candidate runs
                used_zero = np.zeros(bank.shape[1], dtype=bool)
                v_rand = bank[:, 0]
                idx_unw_e = _select_from_bank(bank, used_zero, A_base @ A_base.T, u_weak_init, "E", col_var_fn=None)
                idx_w_e = _select_from_bank(bank, used_zero, G_base, u_weak_init, "E", col_var_fn=var_fn)
                idx_w_a = _select_from_bank(bank, used_zero, G_base, u_weak_init, "A", col_var_fn=var_fn)
                idx_w_d = _select_from_bank(bank, used_zero, G_base, u_weak_init, "D", col_var_fn=var_fn)
                for pname, v_choice in [
                    ("random", v_rand),
                    ("unweighted_E_opt", bank[:, idx_unw_e]),
                    ("weighted_E_opt", bank[:, idx_w_e]),
                    ("weighted_A_opt", bank[:, idx_w_a]),
                    ("weighted_D_opt", bank[:, idx_w_d]),
                ]:
                    M1_s, ok_s = solve_audit(v_choice)
                    met = eval_map_metrics(M1_s, Ms[1], Zs[1], deferred=(not ok_s))
                    st_store[pname]["relF"].append(met["relF"] if met["finite"] else 1.0)
                    st_store[pname]["bloss"].append(met["bounded_loss"])
                    st_store[pname]["comp"].append(1.0 if met["full_competent"] else 0.0)
                    st_store[pname][fam].append(met["bounded_loss"])

        stress_results[stress_name] = {
            p: {
                "relF_summary": quantile_summary(st_store[p]["relF"]),
                "bounded_loss_mean": float(np.mean(st_store[p]["bloss"])),
                "full_competent_fraction": float(np.mean(st_store[p]["comp"])),
            }
            for p in st_store
        }

    out_bench = {
        "stage": "D",
        "primary": primary_results,
        "stress": stress_results,
        "stratified_contrasts": stratified_contrasts,
    }
    write_json_checked(root_dir / "EQUAL-BUDGET-AUDIT-BENCHMARKS.json", out_bench)
    write_json_checked(root_dir / "STRATIFIED-AUDIT-CONTRASTS.json", stratified_contrasts)

    lines = [
        "# Audit Value Atlas (Stage D)",
        "",
        "| Condition | Budget | `D0` NoAudit Med | `D2` Random Med | `D3` Weakest Med | `D4` Strongest Med | `D6` Bank-E Med | `D8` Bank-D Med |",
        "|---|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for kappa in (1.0, 10.0, 30.0, 100.0):
        cid = f"D_k{int(kappa)}_s0.001"
        pr = primary_results[cid]
        m0 = pr["budget_0"]["D0_no_audit"]["relF_summary"]["median"]
        for b in (1, 2, d):
            pb = pr[f"budget_{b}"]
            lines.append(
                f"| `{cid}` | `{b}` | `{m0:.5f}` | `{pb['D2_random']['relF_summary']['median']:.5f}` | `{pb['D3_weakest']['relF_summary']['median']:.5f}` | `{pb['D4_strongest']['relF_summary']['median']:.5f}` | `{pb['D6_bank_E']['relF_summary']['median']:.5f}` | `{pb['D8_bank_D']['relF_summary']['median']:.5f}` |"
            )
    lines.extend(["", "## Stress Cells (`k=30, sigma=0.001, budget=1`)", ""])
    for sname, sr in stress_results.items():
        lines.append(
            f"- `{sname}`: random med `{sr['random']['relF_summary']['median']:.5f}`, unweighted-E `{sr['unweighted_E_opt']['relF_summary']['median']:.5f}`, weighted-E `{sr['weighted_E_opt']['relF_summary']['median']:.5f}`, weighted-A `{sr['weighted_A_opt']['relF_summary']['median']:.5f}`."
        )
    (root_dir / "AUDIT-VALUE-ATLAS.md").write_text("\n".join(lines) + "\n", encoding="utf-8")

    wall_s = time.perf_counter() - t0_w
    cpu_s = time.process_time() - t0_c
    if monitor is not None:
        monitor.record_stage("stage_d", wall_s, cpu_s, {"primary_worlds": 480, "stress_worlds": 240})
    return out_bench
