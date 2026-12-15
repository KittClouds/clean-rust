"""CA-2 Stage F: Integrated Governance Policies F0..F6, Pareto Frontier & Lifecycle Costs."""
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
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from ca02_common import (
    DEV_SEEDS,
    EVAL_FAMILY_SEEDS,
    FAMILIES,
    ResourceLedgerMonitor,
    chi2_ppf,
    eval_map_metrics,
    quantile_summary,
    sample_audit_slot_noise,
    sample_random_unit_direction,
    stratified_bootstrap_paired,
    svd_solve_right,
    write_json_checked,
)
from ca02_worker_abi import encode_bridge_wire, encode_observation_wire
from stage_b_continuous import generate_chain_episode, solve_r9_joint_eiv
from stage_c_uncertainty import compute_stage_certificate, propagate_composite_cert

F4_THRESH_GRID = [10.0, 30.0, 100.0, float("inf")]


def _run_f_chain(
    ep_data: Dict[str, Any],
    split: str,
    family: str,
    family_seed: int,
    episode: int,
    policy: str,
    sigma: float,
    d: int = 4,
    K: int = 4,
    f4_thresh: float = 30.0,
) -> Dict[str, Any]:
    Ms, Ps, Xs, Ys, Zs = ep_data["Ms"], ep_data["Ps"], ep_data["Xs"], ep_data["Ys"], ep_data["Zs"]
    alpha_j = 0.05 / float(4 + 3 * d)
    n = Xs[0].shape[1]
    q_supp = chi2_ppf(1.0 - alpha_j, d * n)
    q_aud = chi2_ppf(1.0 - alpha_j, d)
    eta_aud_single = float(sigma) * math.sqrt(q_aud)

    # Cost counters
    audits_used = 0
    bytes_transferred = 0
    defers = 0
    solves = 0
    t0 = time.perf_counter()

    # Stage 0 (no extra audits requested on M0; fit M0 directly)
    M0_hat, ok0, info0 = svd_solve_right(Xs[0], Ys[0])
    solves += 1
    smin_X0 = float(np.linalg.svd(Xs[0], compute_uv=False)[-1])
    eta0 = float(sigma) * math.sqrt(q_supp) / smin_X0 if smin_X0 > 0 else 0.0
    bytes_transferred += len(encode_observation_wire(f"e0", "ev", "A", "M0", 0, 1, "direct", Xs[0], Ys[0], 1.0, sigma))

    stage_metrics = [eval_map_metrics(M0_hat, Ms[0], Zs[0], deferred=(not ok0))]
    P_prev = M0_hat if ok0 else None
    eps_P_prev: Optional[float] = eta0 if ok0 else None
    M_hats: List[Optional[np.ndarray]] = [M0_hat if ok0 else None]
    audit_Vs: List[Optional[np.ndarray]] = [None]
    audit_Ys: List[Optional[np.ndarray]] = [None]
    cert_valid_all = bool(ok0 and np.linalg.norm(M0_hat - Ms[0], ord=2) <= eta0 + 1e-12)
    cert_issued_novel = 0
    cert_valid_novel = 0

    for i in range(1, K):
        bytes_transferred += len(encode_observation_wire(f"e{i}", "ev", "B" if i % 2 else "A", f"M{i}", i, i + 1, "composite", Xs[i], Ys[i], float(i + 1), sigma))
        if P_prev is None:
            defers += 1
            stage_metrics.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True))
            M_hats.append(None)
            audit_Vs.append(None)
            audit_Ys.append(None)
            continue

        bytes_transferred += len(encode_bridge_wire(f"br_{i}", "A" if i % 2 else "B", "donor", f"P{i-1}", i, i, [], P_prev, {"eps": eps_P_prev}, {}))
        P_obs_i, ok_obs, _ = svd_solve_right(Xs[i], Ys[i])
        smin_Xi = float(np.linalg.svd(Xs[i], compute_uv=False)[-1])
        eta_i = float(sigma) * math.sqrt(q_supp) / smin_Xi if smin_Xi > 0 else 0.0

        A_cur = P_prev @ Xs[i]
        Y_cur = Ys[i]
        V_list: List[np.ndarray] = []
        Ya_list: List[np.ndarray] = []
        eta_auds: List[float] = []

        def _pull_weak_audit(slot: int, A_mat: np.ndarray) -> None:
            nonlocal audits_used, bytes_transferred
            U_a, _, _ = np.linalg.svd(A_mat, full_matrices=False)
            v = U_a[:, -1].copy()
            y_a = Ms[i] @ v + sample_audit_slot_noise(split, family, family_seed, episode, i, slot, d, sigma)
            V_list.append(v)
            Ya_list.append(y_a)
            eta_auds.append(eta_aud_single)
            audits_used += 1
            bytes_transferred += len(encode_observation_wire(f"aud_{i}_{slot}", "ev", "A", f"M{i}", i, 10 + slot, "audit_direct", v[:, None], y_a[:, None], float(i + 1), sigma))

        def _pull_rand_audit(slot: int) -> None:
            nonlocal audits_used, bytes_transferred
            v = sample_random_unit_direction(split, family, family_seed, episode, i, slot, d)
            y_a = Ms[i] @ v + sample_audit_slot_noise(split, family, family_seed, episode, i, slot, d, sigma)
            V_list.append(v)
            Ya_list.append(y_a)
            eta_auds.append(eta_aud_single)
            audits_used += 1
            bytes_transferred += len(encode_observation_wire(f"aud_{i}_{slot}", "ev", "A", f"M{i}", i, 10 + slot, "audit_direct", v[:, None], y_a[:, None], float(i + 1), sigma))

        def _fit_and_cert() -> Tuple[Optional[np.ndarray], bool, Optional[float]]:
            nonlocal solves
            solves += 1
            A_aug = np.hstack([A_cur] + [v[:, None] for v in V_list]) if V_list else A_cur
            Y_aug = np.hstack([Y_cur] + [y[:, None] for y in Ya_list]) if Ya_list else Y_cur
            M_h, ok_h, _ = svd_solve_right(A_aug, Y_aug)
            if not ok_h or M_h is None or not ok_obs or P_obs_i is None:
                return None, False, None
            D_red = np.hstack([P_prev] + [v[:, None] for v in V_list]) if V_list else P_prev
            Y_red = np.hstack([P_obs_i] + [y[:, None] for y in Ya_list]) if Ya_list else P_obs_i
            eps_M, _ = compute_stage_certificate(D_red, Y_red, M_h, eta_i, eta_auds, eps_P_prev, True)
            return M_h, True, eps_M

        eps_M_cur: Optional[float] = None
        if policy == "F0_unaudited":
            M_hat_i, ok_i, eps_M_cur = _fit_and_cert()
        elif policy == "F1_fixed1_weak":
            _pull_weak_audit(0, A_cur)
            M_hat_i, ok_i, eps_M_cur = _fit_and_cert()
        elif policy == "F2_fixed2_weak":
            _pull_weak_audit(0, A_cur)
            _pull_weak_audit(1, np.column_stack([A_cur, V_list[0]]))
            M_hat_i, ok_i, eps_M_cur = _fit_and_cert()
        elif policy == "F3_fixed2_random":
            _pull_rand_audit(0)
            _pull_rand_audit(1)
            M_hat_i, ok_i, eps_M_cur = _fit_and_cert()
        elif policy == "F4_cond_thresh":
            sv_c = np.linalg.svd(A_cur, compute_uv=False)
            cond_cur = float(sv_c[0] / max(sv_c[-1], 1e-15))
            if cond_cur > f4_thresh:
                _pull_weak_audit(0, A_cur)
                sv_c2 = np.linalg.svd(np.column_stack([A_cur, V_list[0]]), compute_uv=False)
                if float(sv_c2[0] / max(sv_c2[-1], 1e-15)) > f4_thresh:
                    _pull_weak_audit(1, np.column_stack([A_cur, V_list[0]]))
            M_hat_i, ok_i, eps_M_cur = _fit_and_cert()
        elif policy == "F5_governed_cert":
            M_hat_i, ok_i, eps_M_cur = _fit_and_cert()
            if (not ok_i) or (eps_M_cur is None) or (eps_M_cur > 0.10):
                _pull_weak_audit(0, A_cur)
                M_hat_i, ok_i, eps_M_cur = _fit_and_cert()
                if (not ok_i) or (eps_M_cur is None) or (eps_M_cur > 0.10):
                    _pull_weak_audit(1, np.column_stack([A_cur, V_list[0]]))
                    M_hat_i, ok_i, eps_M_cur = _fit_and_cert()
            if (not ok_i) or (eps_M_cur is None) or (eps_M_cur > 0.10):
                # Defer and block downstream bridge!
                defers += 1
                stage_metrics.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True))
                M_hats.append(None)
                audit_Vs.append(np.column_stack(V_list) if V_list else None)
                audit_Ys.append(np.column_stack(Ya_list) if Ya_list else None)
                P_prev = None
                eps_P_prev = None
                continue
        else:
            raise ValueError(f"Unknown policy {policy}")

        if eps_M_cur is not None:
            cert_issued_novel += 1
            if M_hat_i is not None and float(np.linalg.norm(M_hat_i - Ms[i], ord=2)) <= eps_M_cur + 1e-12:
                cert_valid_novel += 1
            else:
                cert_valid_all = False

        if ok_i and M_hat_i is not None:
            stage_metrics.append(eval_map_metrics(M_hat_i, Ms[i], Zs[i], deferred=False))
            M_hats.append(M_hat_i)
            P_next = M_hat_i @ P_prev
            eps_P_prev = propagate_composite_cert(M_hat_i, eps_M_cur, P_prev, eps_P_prev)
            P_prev = P_next
        else:
            defers += 1
            stage_metrics.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True))
            M_hats.append(None)
            P_prev = None
            eps_P_prev = None
        audit_Vs.append(np.column_stack(V_list) if V_list else None)
        audit_Ys.append(np.column_stack(Ya_list) if Ya_list else None)

    wall_s = time.perf_counter() - t0
    return {
        "stage_metrics": stage_metrics,
        "M_hats": M_hats,
        "audit_Vs": audit_Vs,
        "audit_Ys": audit_Ys,
        "audits_used": audits_used,
        "bytes_transferred": bytes_transferred,
        "defers": defers,
        "solves": solves,
        "wall_s": wall_s,
        "cert_issued_novel": cert_issued_novel,
        "cert_valid_novel": cert_valid_novel,
    }


def calibrate_dev_f4_threshold() -> Dict[str, Any]:
    """Selects F4 public condition threshold on DEV seeds [9111, 9222, 9333]."""
    d = 4
    K = 4
    n = 2 * d
    scores: Dict[str, List[float]] = {str(th): [] for th in F4_THRESH_GRID}
    for kappa in (10.0, 30.0, 100.0):
        for sigma in (0.001, 0.01):
            for fam in FAMILIES:
                for fseed in DEV_SEEDS:
                    for ep_idx in range(4):
                        ep = generate_chain_episode("DEV", fam, fseed, ep_idx, d, K, n, kappa, 1.0, sigma)
                        for th in F4_THRESH_GRID:
                            res = _run_f_chain(ep, "DEV", fam, fseed, ep_idx, "F4_cond_thresh", sigma, f4_thresh=th)
                            novel_loss = float(np.mean([s["bounded_loss"] for s in res["stage_metrics"][1:K]]))
                            scores[str(th)].append(novel_loss)
    means = {k: float(np.mean(v)) for k, v in scores.items()}
    best_th = min(F4_THRESH_GRID, key=lambda th: (round(means[str(th)], 12), th))
    return {
        "grid": [str(th) for th in F4_THRESH_GRID],
        "mean_novel_bounded_loss": means,
        "selected_f4_cond_thresh": "inf" if math.isinf(best_th) else float(best_th),
    }


def run_stage_f(
    root_dir: pathlib.Path,
    frozen_f4_thresh: float,
    monitor: Optional[ResourceLedgerMonitor] = None,
) -> Dict[str, Any]:
    t0_w = time.perf_counter()
    t0_c = time.process_time()

    d = 4
    K = 4
    n = 2 * d
    policies = ["F0_unaudited", "F1_fixed1_weak", "F2_fixed2_weak", "F3_fixed2_random", "F4_cond_thresh", "F5_governed_cert"]
    world_results: Dict[str, Any] = {}
    contrasts: Dict[str, Any] = {}
    pareto_rows: List[Dict[str, Any]] = []

    for kappa in (10.0, 30.0, 100.0):
        for sigma in (0.001, 0.01):
            wid = f"F_k{int(kappa)}_s{sigma}"
            p_store: Dict[str, Dict[str, Any]] = {
                p: {"bloss": [], "relF_finite": [], "comp": [], "audits": [], "bytes": [], "defers": [], "solves": [], "wall_s": [], **{f: [] for f in FAMILIES}}
                for p in policies
            }
            if kappa == 30.0 and sigma == 0.001:
                p_store["F6_pooled_r9"] = {"bloss": [], "relF_finite": [], "comp": [], "audits": [], "bytes": [], "defers": [], "solves": [], "wall_s": [], **{f: [] for f in FAMILIES}}

            for fam in FAMILIES:
                fseed = EVAL_FAMILY_SEEDS[fam]
                for ep_idx in range(24):
                    ep = generate_chain_episode("EVAL", fam, fseed, ep_idx, d, K, n, kappa, 1.0, sigma)
                    f5_res = None
                    for p in policies:
                        res = _run_f_chain(ep, "EVAL", fam, fseed, ep_idx, p, sigma, f4_thresh=frozen_f4_thresh)
                        if p == "F5_governed_cert":
                            f5_res = res
                        st_nov = res["stage_metrics"][1:K]
                        bl = float(np.mean([s["bounded_loss"] for s in st_nov]))
                        p_store[p]["bloss"].append(bl)
                        p_store[p][fam].append(bl)
                        for s in st_nov:
                            if s["finite"] and not s["deferred"]:
                                p_store[p]["relF_finite"].append(s["relF"])
                            p_store[p]["comp"].append(1.0 if s["full_competent"] else 0.0)
                        p_store[p]["audits"].append(res["audits_used"])
                        p_store[p]["bytes"].append(res["bytes_transferred"])
                        p_store[p]["defers"].append(res["defers"])
                        p_store[p]["solves"].append(res["solves"])
                        p_store[p]["wall_s"].append(res["wall_s"])

                    # F6 pooled joint EIV (R9) on k=30, sigma=0.001 reusing F5 realized audit tape
                    if kappa == 30.0 and sigma == 0.001 and f5_res is not None:
                        t_f6 = time.perf_counter()
                        Ms_sol, r9_info = solve_r9_joint_eiv(
                            ep["Xs"], ep["Ys"], f5_res["M_hats"], sigma=sigma,
                            audit_Vs=f5_res["audit_Vs"], audit_Ys=f5_res["audit_Ys"],
                            max_nfev=80, tol=1e-9,
                        )
                        f6_wall = time.perf_counter() - t_f6
                        st_f6 = [eval_map_metrics(Ms_sol[i], ep["Ms"][i], ep["Zs"][i]) for i in range(1, K)]
                        bl6 = float(np.mean([s["bounded_loss"] for s in st_f6]))
                        p_store["F6_pooled_r9"]["bloss"].append(bl6)
                        p_store["F6_pooled_r9"][fam].append(bl6)
                        for s in st_f6:
                            p_store["F6_pooled_r9"]["relF_finite"].append(s["relF"])
                            p_store["F6_pooled_r9"]["comp"].append(1.0 if s["full_competent"] else 0.0)
                        p_store["F6_pooled_r9"]["audits"].append(f5_res["audits_used"])
                        p_store["F6_pooled_r9"]["bytes"].append(f5_res["bytes_transferred"] * 2)  # forwards raw prefix
                        p_store["F6_pooled_r9"]["defers"].append(0)
                        p_store["F6_pooled_r9"]["solves"].append(f5_res["solves"] + 1)
                        p_store["F6_pooled_r9"]["wall_s"].append(f6_wall)

            world_results[wid] = {}
            for p, ps in p_store.items():
                summary = {
                    "mean_novel_bounded_loss": float(np.mean(ps["bloss"])),
                    "finite_relF_summary": quantile_summary(ps["relF_finite"]),
                    "full_competent_fraction": float(np.mean(ps["comp"])),
                    "mean_audits_per_chain": float(np.mean(ps["audits"])),
                    "mean_bytes_per_chain": float(np.mean(ps["bytes"])),
                    "mean_defers_per_chain": float(np.mean(ps["defers"])),
                    "mean_solves_per_chain": float(np.mean(ps["solves"])),
                    "total_wall_s": float(np.sum(ps["wall_s"])),
                }
                world_results[wid][p] = summary
                pareto_rows.append({"world": wid, "policy": p, **summary})

            contrasts[f"{wid}__F5_governed_vs_F2_fixed2_weak"] = stratified_bootstrap_paired(
                p_store["F5_governed_cert"], p_store["F2_fixed2_weak"], f"F_{wid}_F5_vs_F2"
            )
            contrasts[f"{wid}__F5_governed_vs_F0_unaudited"] = stratified_bootstrap_paired(
                p_store["F5_governed_cert"], p_store["F0_unaudited"], f"F_{wid}_F5_vs_F0"
            )

    out_pareto = {
        "stage": "F",
        "frozen_f4_cond_thresh": "inf" if math.isinf(frozen_f4_thresh) else frozen_f4_thresh,
        "worlds": world_results,
        "pareto_rows": pareto_rows,
        "contrasts": contrasts,
    }
    write_json_checked(root_dir / "GOVERNANCE-PARETO-FRONTIER.json", out_pareto)
    write_json_checked(root_dir / "COMPLETE-LIFECYCLE-COST-LEDGER.json", {"pareto_rows": pareto_rows})

    lines = [
        "# Integrated Governance & Pareto Results (Stage F)",
        "",
        f"- **Frozen DEV `F4` Condition Threshold:** `{'inf' if math.isinf(frozen_f4_thresh) else frozen_f4_thresh}`",
        "",
        "| World | Policy | FullComp% | Uncond Loss | Mean Audits | Mean Defers | Mean Bytes |",
        "|---|---|---:|---:|---:|---:|---:|",
    ]
    for r in pareto_rows:
        lines.append(
            f"| `{r['world']}` | `{r['policy']}` | `{100*r['full_competent_fraction']:.1f}%` | `{r['mean_novel_bounded_loss']:.5f}` | `{r['mean_audits_per_chain']:.2f}` | `{r['mean_defers_per_chain']:.2f}` | `{r['mean_bytes_per_chain']:.0f}` |"
        )
    (root_dir / "INTEGRATED-GOVERNANCE-RESULTS.md").write_text("\n".join(lines) + "\n", encoding="utf-8")

    wall_s = time.perf_counter() - t0_w
    cpu_s = time.process_time() - t0_c
    if monitor is not None:
        monitor.record_stage("stage_f", wall_s, cpu_s, {"trajectories_per_policy": 720})
    return out_pareto
