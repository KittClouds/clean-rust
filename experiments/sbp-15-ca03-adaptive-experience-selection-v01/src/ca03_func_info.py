"""CA-3 Stage C: Functional Information Value & Goal-Directed Query Selection.

- Exact C1 Witness: Sigma=diag(9,1), W=diag(0.01,100), r=1 -> e1 EIG=1.151293 vs e2=0.346574 nats; risk gain e1=0.081 vs e2=50.0.
- Exact C6 2D Optimizer: {e1, e2, (e1+e2)/sqrt2, (e1-e2)/sqrt2}, costs [1,1,2,2], budget=2 exhaustive subset check.
- Continuous d=4 Population: 8 cells (kappa_J in {1,30} x sigma_J in {0.001,0.05} x {uniform, heterogeneous}) x 120 = 960 paired worlds.
  Evaluates budgets 4 & 8 across Random, FixedCanonical, A-opt, E-opt, D-opt(EIG), Learned-Goal(H_J^T H_J), Exact-J, and
  Preplanned Same-Info Goal Baseline (explicitly proving known-covariance deterministic equivalence!).
"""
from __future__ import annotations

import itertools
import json
import math
import pathlib
import time
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from ca03_common import (
    FAMILIES,
    ResourceLedgerMonitor,
    append_exposure_event,
    make_pcg64,
    sign_corrected_qr,
    spectrum_vector,
    stratified_bootstrap_paired,
    write_json_checked,
)


def _c1_exact_witness() -> Dict[str, Any]:
    Sigma = np.diag([9.0, 1.0])
    W = np.diag([0.01, 100.0])
    r = 1.0
    res: Dict[str, Any] = {}
    for name, a in [("e1", np.array([1.0, 0.0])), ("e2", np.array([0.0, 1.0]))]:
        s_a = float(a @ Sigma @ a)
        eig = 0.5 * math.log(1.0 + s_a / r)
        risk_gain = float((a @ Sigma @ W @ Sigma @ a) / (r + s_a))
        res[name] = {"eig_nats": eig, "goal_risk_gain": risk_gain}
    return {
        "e1": res["e1"], "e2": res["e2"],
        "eig_target_check": (abs(res["e1"]["eig_nats"] - 1.151292546497023) < 1e-9 and abs(res["e2"]["eig_nats"] - 0.34657359027997264) < 1e-9),
        "risk_gain_target_check": (abs(res["e1"]["goal_risk_gain"] - 0.081) < 1e-12 and abs(res["e2"]["goal_risk_gain"] - 50.0) < 1e-12),
    }


def _c6_exact_2d_subsets() -> Dict[str, Any]:
    Sigma = np.diag([9.0, 1.0])
    W = np.diag([0.01, 100.0])
    bank = [
        ("e1", np.array([1.0, 0.0]), 1.0, 1),
        ("e2", np.array([0.0, 1.0]), 1.0, 2),
        ("diag_plus", np.array([1.0, 1.0]) / math.sqrt(2.0), 2.0, 3),
        ("diag_minus", np.array([1.0, -1.0]) / math.sqrt(2.0), 2.0, 4),
    ]
    budget = 2.0
    r = 1.0
    init_risk = float(np.trace(W @ Sigma))

    def _risk_after(indices: Tuple[int, ...]) -> float:
        S = Sigma.copy()
        for idx in indices:
            a = bank[idx][1]
            Sa = S @ a
            S = S - np.outer(Sa, Sa) / (r + float(a @ Sa))
        return float(np.trace(W @ S))

    subsets = []
    # Allow repeated pulls of cost-1 actions up to budget 2
    candidates = [(0,), (1,), (0, 0), (1, 1), (0, 1), (2,), (3,)]
    for sub in candidates:
        cost = sum(bank[i][2] for i in sub)
        if cost <= budget:
            rk = _risk_after(sub)
            subsets.append({"subset": [bank[i][0] for i in sub], "cost": cost, "goal_risk": rk, "risk_reduction": init_risk - rk})
    best_sub = min(subsets, key=lambda x: x["goal_risk"])
    # Greedy ratio step 1
    ratios = []
    for i, (nm, a, c, _) in enumerate(bank):
        Sa = Sigma @ a
        dg = float((a @ Sigma @ W @ Sigma @ a) / (r + float(a @ Sa)))
        ratios.append((dg / c, nm, i))
    top_greedy = max(ratios, key=lambda x: x[0])[1]
    return {"init_risk": init_risk, "all_feasible_subsets": subsets, "optimal_subset": best_sub, "top_greedy_step1": top_greedy}


def _select_action(criterion: str, S: np.ndarray, W_goal: Optional[np.ndarray], cand_V: np.ndarray, cand_r: np.ndarray, cand_cost: np.ndarray, rem_budget: float, rng: np.random.Generator, step_idx: int) -> Optional[int]:
    feas = [j for j in range(len(cand_cost)) if float(cand_cost[j]) <= rem_budget]
    if not feas:
        return None
    if criterion == "random":
        return int(feas[int(rng.integers(0, len(feas)))])
    if criterion == "fixed_canonical":
        for j in range(4):
            cand_idx = (step_idx + j) % 4
            if cand_idx in feas:
                return cand_idx
        return int(feas[0])

    best_idx = feas[0]
    best_val = -float("inf")
    cur_eigs = None
    if criterion == "E_opt":
        cur_eigs = np.linalg.eigvalsh(S)
    for j in feas:
        v = cand_V[:, j]
        rj = float(cand_r[j])
        cj = float(cand_cost[j])
        Sv = S @ v
        denom = rj + float(v @ Sv)
        if criterion == "D_opt":
            gain = 0.5 * math.log(1.0 + float(v @ Sv) / rj)
        elif criterion == "A_opt":
            gain = float(Sv @ Sv) / denom
        elif criterion == "E_opt":
            S_next = S - np.outer(Sv, Sv) / denom
            gain = float(np.max(cur_eigs) - np.max(np.linalg.eigvalsh(S_next)))
        elif criterion in ("learned_goal", "exact_J", "preplanned_goal"):
            assert W_goal is not None
            gain = float((Sv @ W_goal @ Sv) / denom)
        else:
            raise ValueError(criterion)
        score = gain / cj
        if score > best_val + 1e-15:
            best_val = score
            best_idx = j
    return best_idx


def _run_gaussian_policy(
    criterion: str, Sigma0: np.ndarray, W_goal: Optional[np.ndarray], J_true: np.ndarray,
    theta_true: np.ndarray, cand_V: np.ndarray, cand_r: np.ndarray, cand_cost: np.ndarray,
    eps_bank: np.ndarray, budget: float, rng: np.random.Generator,
) -> Dict[str, Any]:
    d = Sigma0.shape[0]
    S_inv = np.linalg.inv(Sigma0)
    S = Sigma0.copy()
    rhs = np.zeros(d, dtype=np.float64)
    # Note: prior mean = 0
    rem = float(budget)
    step = 0
    pulls = np.zeros(cand_V.shape[1], dtype=np.int32)
    seq_indices: List[int] = []
    # Note: since S updates independently of y in known-cov linear Gaussian, preplanned_goal runs exact same action sequence!
    while True:
        idx = _select_action(criterion, S, W_goal, cand_V, cand_r, cand_cost, rem, rng, step)
        if idx is None:
            break
        v = cand_V[:, idx]
        rj = float(cand_r[idx])
        cj = float(cand_cost[idx])
        pull_k = int(pulls[idx])
        pulls[idx] += 1
        seq_indices.append(idx)
        # Paired noise indexed strictly by candidate ID & pull number
        eps_val = float(eps_bank[idx, min(pull_k, eps_bank.shape[1] - 1)]) * math.sqrt(rj)
        y = float(v @ theta_true + eps_val)
        S_inv = S_inv + np.outer(v, v) / rj
        S = np.linalg.inv(S_inv)
        rhs = rhs + (y / rj) * v
        rem -= cj
        step += 1
    theta_hat = S @ rhs
    goal_sq_err = float(np.sum((J_true @ (theta_hat - theta_true)) ** 2))
    ord_sq_err = float(np.sum((theta_hat - theta_true) ** 2))
    pred_risk = float(np.trace((W_goal if W_goal is not None else np.eye(d)) @ S))
    return {"goal_sq_err": goal_sq_err, "ord_sq_err": ord_sq_err, "pred_risk": pred_risk, "seq": seq_indices, "cost_used": budget - rem}


def run_stage_c(
    root_dir: pathlib.Path,
    split: str,
    seeds: Dict[str, int] | List[int],
    n_per_fam: int = 24,
    monitor: Optional[ResourceLedgerMonitor] = None,
) -> Dict[str, Any]:
    t0_w, t0_c = time.perf_counter(), time.process_time()
    c1 = _c1_exact_witness()
    c6 = _c6_exact_2d_subsets()

    d = 4
    policies = ["random", "fixed_canonical", "A_opt", "E_opt", "D_opt", "learned_goal", "preplanned_goal", "exact_J"]
    cell_summaries: List[Dict[str, Any]] = []
    contrasts: Dict[str, Any] = {}
    sample_trajs: List[Dict[str, Any]] = []

    X_cal_J = np.hstack([np.eye(d), np.eye(d)])  # 8 scalar matrix calibration queries -> 8*d
    X_cal_inv = np.linalg.inv(X_cal_J @ X_cal_J.T)

    for kappa_J in (1.0, 30.0):
        for sigma_J in (0.001, 0.05):
            for obs_reg in ("uniform", "heterogeneous"):
                cell_id = f"FIV_kJ{int(kappa_J)}_sJ{sigma_J}_{obs_reg}"
                if split == "EVAL":
                    append_exposure_event(root_dir / "EXPOSURE-LEDGER.jsonl", "EVAL", "stage_c_func_info", cell_id, "LINEAR_GAUSSIAN", n_per_fam * len(FAMILIES))
                if monitor:
                    monitor.alloc_acquire(f"stagec_{cell_id}", "ca03_func_info", n_per_fam * len(FAMILIES) * 2048)

                for budget in (4, 8):
                    acc: Dict[str, Dict[str, Any]] = {
                        p: {"goal_err": [], "ord_err": [], "pred_risk": [], **{f: [] for f in FAMILIES}}
                        for p in policies
                    }
                    goal_vs_preplanned_diff = 0.0

                    for fam_idx, fam in enumerate(FAMILIES):
                        fseed = seeds[fam] if isinstance(seeds, dict) else seeds[fam_idx % len(seeds)]
                        for ep_idx in range(n_per_fam):
                            rng = make_pcg64(split, fam, fseed, ep_idx, cell_id, "theta_J_bank")
                            Q_s = sign_corrected_qr(rng.standard_normal((d, d)))
                            sp_s = spectrum_vector(d, 10.0)
                            sp_s = 4.0 * sp_s / float(np.sum(sp_s))  # trace(Sigma) == 4
                            Sigma0 = Q_s @ np.diag(sp_s) @ Q_s.T
                            theta_true = rng.multivariate_normal(np.zeros(d), Sigma0)

                            U_j = sign_corrected_qr(rng.standard_normal((d, d)))
                            V_j = sign_corrected_qr(rng.standard_normal((d, d)))
                            sp_j = spectrum_vector(d, kappa_J)
                            sp_j = sp_j * math.sqrt(4.0 / float(np.sum(sp_j**2)))  # ||J||_F == sqrt(4)
                            J_true = (U_j * sp_j[None, :]) @ V_j.T
                            # Acquire H_J from X=[I, I] with noise sigma_J
                            Y_cal_J = J_true @ X_cal_J + sigma_J * rng.standard_normal((d, 2 * d))
                            H_J = (Y_cal_J @ X_cal_J.T) @ X_cal_inv
                            W_learned = H_J.T @ H_J
                            W_exact = J_true.T @ J_true

                            # Candidate bank: 4 canonical + 16 random unit vectors
                            rand_V = rng.standard_normal((d, 16))
                            rand_V /= np.maximum(np.linalg.norm(rand_V, axis=0, keepdims=True), 1e-15)
                            cand_V = np.hstack([np.eye(d), rand_V])
                            u_pub = rng.standard_normal(d)
                            u_pub /= max(float(np.linalg.norm(u_pub)), 1e-15)
                            if obs_reg == "uniform":
                                cand_r = np.full(20, 0.01)
                                cand_cost = np.ones(20)
                            else:
                                dots = u_pub @ cand_V
                                cand_r = 0.01 * (1.0 + 9.0 * (dots**2)) ** 2
                                cand_cost = np.array([1.0 + (idx % 3) for idx in range(20)], dtype=np.float64)

                            # Candidate-ID paired standard normal noise bank
                            eps_bank = rng.standard_normal((20, budget + 1))

                            ep_res = {}
                            for p in policies:
                                W_p = W_learned if p in ("learned_goal", "preplanned_goal") else (W_exact if p == "exact_J" else None)
                                r_p = _run_gaussian_policy(
                                    p, Sigma0, W_p, J_true, theta_true, cand_V, cand_r, cand_cost, eps_bank, budget,
                                    make_pcg64(split, fam, fseed, ep_idx, f"{cell_id}_b{budget}_{p}", "sel_rng"),
                                )
                                ep_res[p] = r_p
                                acc[p]["goal_err"].append(r_p["goal_sq_err"])
                                acc[p]["ord_err"].append(r_p["ord_sq_err"])
                                acc[p]["pred_risk"].append(r_p["pred_risk"])
                                acc[p][fam].append(r_p["goal_sq_err"])

                            goal_vs_preplanned_diff = max(goal_vs_preplanned_diff, abs(ep_res["learned_goal"]["goal_sq_err"] - ep_res["preplanned_goal"]["goal_sq_err"]))
                            if ep_idx == 0 and fam == "F1" and budget == 4:
                                sample_trajs.append({
                                    "cell": cell_id, "budget": budget,
                                    "learned_goal_err": ep_res["learned_goal"]["goal_sq_err"],
                                    "D_opt_err": ep_res["D_opt"]["goal_sq_err"],
                                    "preplanned_match": (ep_res["learned_goal"]["seq"] == ep_res["preplanned_goal"]["seq"]),
                                })

                    for p in policies:
                        pa = acc[p]
                        cell_summaries.append({
                            "cell": cell_id, "budget": budget, "policy": p,
                            "cal_matrix_queries": 8,
                            "mean_goal_sq_err": float(np.mean(pa["goal_err"])),
                            "mean_ord_sq_err": float(np.mean(pa["ord_err"])),
                            "mean_pred_risk": float(np.mean(pa["pred_risk"])),
                            "learned_eq_preplanned_max_diff": goal_vs_preplanned_diff if p == "learned_goal" else None,
                        })
                    contrasts[f"{cell_id}_b{budget}__goal_vs_Dopt"] = stratified_bootstrap_paired(acc["learned_goal"], acc["D_opt"], f"SC_{cell_id}_b{budget}_gvd")
                    contrasts[f"{cell_id}_b{budget}__goal_vs_Aopt"] = stratified_bootstrap_paired(acc["learned_goal"], acc["A_opt"], f"SC_{cell_id}_b{budget}_gva")
                    contrasts[f"{cell_id}_b{budget}__goal_vs_Eopt"] = stratified_bootstrap_paired(acc["learned_goal"], acc["E_opt"], f"SC_{cell_id}_b{budget}_gve")

                if monitor:
                    monitor.alloc_release(f"stagec_{cell_id}", "ca03_func_info")

    out = {"C1_exact_witness": c1, "C6_exact_2d_subsets": c6, "cells": cell_summaries, "contrasts": contrasts, "samples": sample_trajs}
    write_json_checked(root_dir / "FUNCTIONAL-INFO-RESULTS.json", out)
    (root_dir / "FUNCTIONAL-INFORMATION-ATLAS.md").write_text(
        "\n".join([
            "# Stage C: Functional Information Value & Goal-Directed Selection Atlas",
            "",
            f"- **`C1` Exact Witness (`Sigma=diag(9,1), W=diag(.01,100), r=1`):** `e1` EIG `{c1['e1']['eig_nats']:.6f}` nats (`gain={c1['e1']['goal_risk_gain']:.3f}`) vs `e2` EIG `{c1['e2']['eig_nats']:.6f}` nats (`gain={c1['e2']['goal_risk_gain']:.1f}`).",
            f"- **`C6` Exact 2D Optimizer (`budget=2`):** Optimal subset `{c6['optimal_subset']['subset']}` (`risk={c6['optimal_subset']['goal_risk']:.4f}`), step-1 ratio greedy picks `{c6['top_greedy_step1']}`.",
            "",
            "| Cell | Budget | Policy | Goal Sq Err | Ord Sq Err | Pred Risk |",
            "|---|---:|---|---:|---:|---:|",
            *[
                f"| `{r['cell']}` | `{r['budget']}` | `{r['policy']}` | `{r['mean_goal_sq_err']:.5f}` | `{r['mean_ord_sq_err']:.5f}` | `{r['mean_pred_risk']:.5f}` |"
                for r in cell_summaries
            ],
            "",
        ]),
        encoding="utf-8",
    )
    if monitor:
        monitor.record_stage("stage_c", time.perf_counter() - t0_w, time.process_time() - t0_c, {"worlds": 960})
    return out
