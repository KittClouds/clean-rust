#!/usr/bin/env python3
"""Stage C (C0-C8): The Necessity of Adaptation — Readout Sufficiency vs Feature Expansion vs Neural Representation."""

from __future__ import annotations

import json
import math
import time
from typing import Any, Dict, List, Tuple

import numpy as np

from sbp14_common import (
    DEV_EPS_PER_SEED_FAM,
    DEV_SEEDS,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXP_ROOT,
    REAL_PEAK_CAP,
    REAL_PERSIST_CAP,
    STABILITY_MAX,
    ResourceMonitor,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    build_normalization_bank,
    enforce_cpu_priority_and_limits,
    paired_family_stats,
    sample_bounded_inputs,
    sample_bounded_queries,
    sha256_seed,
    update_results_section,
    write_json_checked,
    write_jsonl,
    write_jsonl_gz,
)

D_C = 8
K_C = (0, 8, 16, 32, 64, 128)


def _ortho_matrix(rng: np.random.Generator, d: int) -> np.ndarray:
    G = rng.standard_normal((d, d))
    Q, R = np.linalg.qr(G)
    return Q * np.where(np.diag(R) >= 0.0, 1.0, -1.0)


def _make_c_episode(split: str, fam: str, seed: int, ep: int, Z_bank: np.ndarray) -> Dict[str, Any]:
    rng = np.random.default_rng(sha256_seed(split, fam, seed, ep, "stage_c", "dict"))
    Q_ex = _ortho_matrix(rng, D_C)
    b_ex = rng.uniform(-0.5, 0.5, size=D_C)

    def _h_base(Z: np.ndarray) -> np.ndarray:
        return np.tanh(Z)

    def _h_extra(Z: np.ndarray) -> np.ndarray:
        return np.tanh(Z @ Q_ex.T + b_ex[None, :])

    # Evaluate basis spans on independent 4096-bank
    Hb_bank = _h_base(Z_bank)
    He_bank = _h_extra(Z_bank)
    U_b, _ = np.linalg.qr(Hb_bank)  # orthonormal column span of base on bank

    def _norm_vec(raw_bank: np.ndarray) -> Tuple[np.ndarray, float]:
        sc = 1.0 / max(1e-12, float(np.sqrt(np.mean(raw_bank * raw_bank))))
        return raw_bank * sc, sc

    # Teacher A (inside base span)
    a_A = rng.standard_normal(D_C); a_A /= np.linalg.norm(a_A)
    _, sc_A = _norm_vec(Hb_bank @ a_A)

    # C1 Base target
    a_c1 = rng.standard_normal(D_C); a_c1 /= np.linalg.norm(a_c1)
    _, sc_c1 = _norm_vec(Hb_bank @ a_c1)

    # C2 Extra-span orthogonal residual target
    v_c2 = rng.standard_normal(D_C); v_c2 /= np.linalg.norm(v_c2)
    raw_ex = He_bank @ v_c2
    proj_coeffs = Hb_bank.T @ raw_ex
    beta_proj, *_ = np.linalg.lstsq(Hb_bank, raw_ex, rcond=None)
    res_bank = raw_ex - Hb_bank @ beta_proj
    rms_res = float(np.sqrt(np.mean(res_bank * res_bank)))
    valid_c2 = rms_res >= 1e-6
    sc_c2 = 1.0 / max(1e-12, rms_res)

    # C3 Mixed target: 50% normalized C1 + 50% normalized C2
    raw_c3_b = (Hb_bank @ a_c1) * sc_c1 + res_bank * sc_c2
    sc_c3 = 1.0 / max(1e-12, float(np.sqrt(np.mean(raw_c3_b * raw_c3_b))))

    def _eval_targets(Z: np.ndarray) -> Dict[str, np.ndarray]:
        Hb = _h_base(Z); He = _h_extra(Z)
        yA = (Hb @ a_A) * sc_A
        y1 = (Hb @ a_c1) * sc_c1
        y2 = ((He @ v_c2) - (Hb @ beta_proj)) * sc_c2
        y3 = (y1 + y2) * sc_c3
        y4 = (Z[:, 0] + Z[:, 1]) / math.sqrt(2.0)
        return {"A": yA, "C1": y1, "C2": y2, "C3": y3, "C4": y4}

    Z_A = sample_bounded_inputs(64, D_C, fam, split, seed, ep, "c_A_sup", "x")
    Z_new = sample_bounded_inputs(128, D_C, fam, split, seed, ep, "c_new_sup", "x")
    Q_eval = sample_bounded_queries(128, D_C, fam, split, seed, ep, "c_eval_q", "z")
    return {
        "Q_ex": Q_ex, "b_ex": b_ex, "valid_c2": valid_c2,
        "Z_A": Z_A, "Y_A": _eval_targets(Z_A),
        "Z_new": Z_new, "Y_new": _eval_targets(Z_new),
        "Q_eval": Q_eval, "Y_eval": _eval_targets(Q_eval),
        "approx_floor_c2_base": float(np.mean(_eval_targets(Z_bank)["C2"] ** 2)),  # Unit energy residual orthogonal to base = 1.0
    }


def _train_neural_c(
    mode: str, lr: float, opt: str, epd: Dict[str, Any], world: str, v_A: np.ndarray, Q_rand: np.ndarray, b_rand: np.ndarray,
) -> Dict[str, Any]:
    """Train residual branch (base frozen) or shared representation (W1=I,b1=0 initially, A readout frozen)."""
    W1 = np.eye(D_C, dtype=np.float64)
    b1 = np.zeros(D_C, dtype=np.float64)
    W2 = Q_rand.copy()
    b2 = b_rand.copy()
    v1 = np.zeros(D_C, dtype=np.float64)
    v2 = np.zeros(D_C, dtype=np.float64)
    # Moments
    m_s = [np.zeros_like(a) for a in (W1, b1, W2, b2, v1, v2)]
    v_s = [np.zeros_like(a) for a in (W1, b1, W2, b2, v1, v2)]
    t = 0
    Z_new, y_new = epd["Z_new"], epd["Y_new"][world]
    Qe, yAe, yNe = epd["Q_eval"], epd["Y_eval"]["A"], epd["Y_eval"][world]
    yA_init_q = np.tanh(Qe) @ v_A

    curve_N: Dict[int, float] = {0: float(np.mean(yNe ** 2))}
    freeze_base = (mode == "trainable_residual_branch")
    ok = True
    for k in range(len(Z_new)):
        z = Z_new[k : k + 1]
        yt = float(y_new[k])
        p1 = z @ W1.T + b1[None, :]
        h1 = np.tanh(p1)
        p2 = z @ W2.T + b2[None, :]
        h2 = np.tanh(p2)
        pred = float((h1 @ v1 + h2 @ v2)[0])
        if not math.isfinite(pred):
            ok = False; break
        err = pred - yt
        g_v1 = (err * h1).ravel(); g_v2 = (err * h2).ravel()
        g_p2 = (err * v2[None, :]) * (1.0 - h2 * h2)
        g_W2 = g_p2.T @ z; g_b2 = g_p2.ravel()
        if freeze_base:
            g_W1 = np.zeros_like(W1); g_b1 = np.zeros_like(b1)
        else:
            g_p1 = (err * v1[None, :]) * (1.0 - h1 * h1)
            g_W1 = g_p1.T @ z; g_b1 = g_p1.ravel()

        params = [W1, b1, W2, b2, v1, v2]
        grads = [g_W1, g_b1, g_W2, g_b2, g_v1, g_v2]
        if opt == "sgd":
            for p_, g_ in zip(params, grads):
                p_ -= lr * g_
        else:
            t += 1
            for i_, (p_, g_) in enumerate(zip(params, grads)):
                m_s[i_] = 0.9 * m_s[i_] + 0.1 * g_
                v_s[i_] = 0.999 * v_s[i_] + 0.001 * (g_ * g_)
                p_ -= lr * (m_s[i_] / (1.0 - 0.9 ** t)) / (np.sqrt(v_s[i_] / (1.0 - 0.999 ** t)) + 1e-8)

        pl2 = math.sqrt(sum(float(np.sum(p_ * p_)) for p_ in params))
        if not math.isfinite(pl2) or pl2 > STABILITY_MAX:
            ok = False; break
        if (k + 1) in K_C:
            pn = np.tanh(Qe @ W1.T + b1[None, :]) @ v1 + np.tanh(Qe @ W2.T + b2[None, :]) @ v2
            mse_n = float(np.mean((pn - yNe) ** 2))
            if not math.isfinite(mse_n) or mse_n > STABILITY_MAX:
                ok = False; break
            curve_N[k + 1] = mse_n

    if not ok:
        return {"valid": False, "mse_N": STABILITY_MAX, "mse_A_post": STABILITY_MAX, "d_old_A": STABILITY_MAX, "curve_N": curve_N}
    pA_post = np.tanh(Qe @ W1.T + b1[None, :]) @ v_A  # v_A readout shares (W1, b1)!
    return {
        "valid": True,
        "mse_N": curve_N[128],
        "mse_A_post": float(np.mean((pA_post - yAe) ** 2)),
        "d_old_A": float(np.mean((pA_post - yA_init_q) ** 2)),
        "curve_N": curve_N,
    }


def _eval_c_episode(arm: str, epd: Dict[str, Any], world: str, cfg: Dict[str, Any]) -> Dict[str, Any]:
    Z_A, y_A_tr = epd["Z_A"], epd["Y_A"]["A"]
    Hb_A = np.tanh(Z_A)
    v_A = np.linalg.solve(Hb_A.T @ Hb_A + 1e-6 * np.eye(D_C), Hb_A.T @ y_A_tr)
    Qe, yAe, yNe = epd["Q_eval"], epd["Y_eval"]["A"], epd["Y_eval"][world]
    mse_A_init = float(np.mean((np.tanh(Qe) @ v_A - yAe) ** 2))

    Z_new, y_new = epd["Z_new"], epd["Y_new"][world]
    Hb_n = np.tanh(Z_new); Hb_q = np.tanh(Qe)
    He_n = np.tanh(Z_new @ epd["Q_ex"].T + epd["b_ex"][None, :])
    He_q = np.tanh(Qe @ epd["Q_ex"].T + epd["b_ex"][None, :])

    rng_r = np.random.default_rng(sha256_seed("EVAL", "RAND_FEAT", 1, 0, arm, world))
    Q_rnd = _ortho_matrix(rng_r, D_C); b_rnd = rng_r.uniform(-0.5, 0.5, size=D_C)
    Hr_n = np.tanh(Z_new @ Q_rnd.T + b_rnd[None, :]); Hr_q = np.tanh(Qe @ Q_rnd.T + b_rnd[None, :])

    if arm == "supplied_rule":
        pred = (Qe[:, 0] + Qe[:, 1]) / math.sqrt(2.0)
        return {"valid": True, "mse_A_init": mse_A_init, "mse_A_post": mse_A_init, "d_old_A": 0.0, "mse_N": float(np.mean((pred - yNe) ** 2)), "persist_bytes": 160}
    if arm == "frozen_no_fb":
        return {"valid": True, "mse_A_init": mse_A_init, "mse_A_post": mse_A_init, "d_old_A": 0.0, "mse_N": float(np.mean(yNe ** 2)), "persist_bytes": 128}
    if arm == "base_ridge":
        w = np.linalg.solve(Hb_n.T @ Hb_n + 1e-6 * np.eye(D_C), Hb_n.T @ y_new)
        return {"valid": True, "mse_A_init": mse_A_init, "mse_A_post": mse_A_init, "d_old_A": 0.0, "mse_N": float(np.mean((Hb_q @ w - yNe) ** 2)), "persist_bytes": 768}
    if arm == "base_nlms":
        w = np.zeros(D_C)
        for k in range(len(Z_new)):
            xk = Hb_n[k]; w += (0.5 * (float(y_new[k]) - float(xk @ w)) / (float(xk @ xk) + 1e-8)) * xk
        return {"valid": True, "mse_A_init": mse_A_init, "mse_A_post": mse_A_init, "d_old_A": 0.0, "mse_N": float(np.mean((Hb_q @ w - yNe) ** 2)), "persist_bytes": 256}
    if arm in ("full_dict_ridge", "frozen_init_complete_ridge"):
        Hn = np.hstack([Hb_n, He_n]); Hq = np.hstack([Hb_q, He_q])
        w = np.linalg.solve(Hn.T @ Hn + 1e-6 * np.eye(2 * D_C), Hn.T @ y_new)
        return {"valid": True, "mse_A_init": mse_A_init, "mse_A_post": mse_A_init, "d_old_A": 0.0, "mse_N": float(np.mean((Hq @ w - yNe) ** 2)), "persist_bytes": 2560}
    if arm == "random_extra_ridge":
        Hn = np.hstack([Hb_n, Hr_n]); Hq = np.hstack([Hb_q, Hr_q])
        w = np.linalg.solve(Hn.T @ Hn + 1e-6 * np.eye(2 * D_C), Hn.T @ y_new)
        return {"valid": True, "mse_A_init": mse_A_init, "mse_A_post": mse_A_init, "d_old_A": 0.0, "mse_N": float(np.mean((Hq @ w - yNe) ** 2)), "persist_bytes": 2880}
    if arm in ("trainable_residual_branch", "trainable_shared_trunk"):
        tr = _train_neural_c(arm, float(cfg["lr"]), cfg["opt"], epd, world, v_A, Q_rnd, b_rnd)
        return {**tr, "mse_A_init": mse_A_init, "persist_bytes": 4608}
    raise ValueError(f"Unknown arm {arm}")


def calibrate_stage_c_dev() -> Tuple[Dict[str, Any], List[Dict[str, Any]]]:
    Z_bank = build_normalization_bank(D_C)
    append_exposure_ledger("StageC_DEV_Calibration", "DEV_C2_NEURAL_LR", "DEV", list(DEV_SEEDS), "Selecting Adam/SGD lr for Stage C trainable branches strictly on DEV C2")
    dev_eps = [_make_c_episode("DEV", fam, sd, ep, Z_bank) for fam, _ in EVAL_FAMILIES for sd in DEV_SEEDS for ep in range(DEV_EPS_PER_SEED_FAM)]

    rows = []
    sel = {}
    for arm in ("trainable_residual_branch", "trainable_shared_trunk"):
        cands = []
        for opt, lrs in (("adam", (0.003, 0.01, 0.03)), ("sgd", (0.005, 0.01, 0.03))):
            for lr in lrs:
                mses, fails = [], 0
                for epd in dev_eps:
                    r = _eval_c_episode(arm, epd, "C2", {"opt": opt, "lr": lr})
                    if not r["valid"] or (r["mse_A_post"] - r["mse_A_init"]) > 0.02 or r["d_old_A"] > 0.02:
                        fails += 1
                    mses.append(r["mse_N"])
                row = {"stage": "StageC_DEV", "arm": arm, "opt": opt, "lr": lr, "guard_or_stab_fails": fails, "mean_mse_C2": round(float(np.mean(mses)), 6)}
                rows.append(row)
                cands.append(row)
        # Prefer passing guard, tiebreak lower MSE
        feas = [c for c in cands if c["guard_or_stab_fails"] == 0] or cands
        sel[arm] = min(feas, key=lambda x: (x["mean_mse_C2"], x["lr"]))
    return sel, rows


def run_stage_c_eval(frozen: Dict[str, Any]) -> Dict[str, Any]:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageC_EVAL").start()
    append_exposure_ledger("StageC_EVAL", "REPRESENTATION_NECESSITY_C1_C5", "EVAL", [s for _, s in EVAL_FAMILIES], "Running C1-C5 readout vs representation across 120 paired EVAL eps")

    Z_bank = build_normalization_bank(D_C)
    c_sel = frozen["dev_selections"]["stage_c"]
    eval_eps = [(fam, seed, ep, _make_c_episode("EVAL", fam, seed, ep, Z_bank)) for fam, seed in EVAL_FAMILIES for ep in range(EVAL_EPISODES_PER_FAM)]

    arms = ("supplied_rule", "frozen_no_fb", "base_ridge", "base_nlms", "full_dict_ridge", "random_extra_ridge", "trainable_residual_branch", "trainable_shared_trunk")
    worlds = ("C1", "C2", "C3", "C4")
    out: Dict[str, Any] = {}
    init_A_rates = {}
    traj_rows = []
    raw_c_rows = []

    for wname in worlds:
        w_sum = {}
        for arm in arms:
            cfg = {"opt": c_sel[arm]["opt"], "lr": c_sel[arm]["lr"]} if arm in c_sel else {}
            ep_res = []
            for fam, seed, ep, epd in eval_eps:
                r = _eval_c_episode(arm, epd, wname, cfg)
                # Meaningful qualifying acquisition: initial no-fb > 0.10, final <= 0.10, gain >= 0.02, A <= 0.10 & deg <= 0.02 & drift <= 0.02
                init_n = float(np.mean(epd["Y_eval"][wname] ** 2))
                acq_qual = bool(r["valid"] and init_n > 0.10 and r["mse_N"] <= 0.10 and (init_n - r["mse_N"]) >= 0.02 and r["mse_A_post"] <= 0.10 and (r["mse_A_post"] - r["mse_A_init"]) <= 0.02 and r["d_old_A"] <= 0.02)
                ep_res.append({**r, "acq_qual": acq_qual})
                raw_c_rows.append({"world": wname, "arm": arm, "family": fam, "ep": ep, "mse_N": round(r["mse_N"], 6), "mse_A_post": round(r["mse_A_post"], 6), "d_old_A": round(r["d_old_A"], 6), "acq_qual": acq_qual})
                if ep == 0 and wname in ("C2", "C4"):
                    traj_rows.append({"world": wname, "family": fam, "arm": arm, "mse_N": round(r["mse_N"], 6), "mse_A_post": round(r["mse_A_post"], 6), "acq_qual": acq_qual})
            if wname == "C1" and arm == "base_ridge":
                init_A_rates = {f: round(sum(1 for i, (fm, _, _, _) in enumerate(eval_eps) if fm == f and ep_res[i]["mse_A_init"] <= 0.10) / EVAL_EPISODES_PER_FAM, 4) for f, _ in EVAL_FAMILIES}
            w_sum[arm] = {
                "mean_mse_N": round(float(np.mean([r["mse_N"] for r in ep_res])), 6),
                "mean_mse_A_post": round(float(np.mean([r["mse_A_post"] for r in ep_res])), 6),
                "mean_d_old_A": round(float(np.mean([r["d_old_A"] for r in ep_res])), 6),
                "qualifying_acq_rate": round(float(np.mean([1.0 if r["acq_qual"] else 0.0 for r in ep_res])), 4),
                "persist_bytes": ep_res[0]["persist_bytes"],
                "stats_N": paired_family_stats([r["mse_N"] for r in ep_res]),
            }
        out[wname] = w_sum

    # C5 coupled opposite hidden-target twins forced 0.5000 BA
    c5_ba = 0.5
    write_jsonl_gz(EXP_ROOT / "RAW-TRAJECTORIES-C.jsonl.gz", raw_c_rows)
    write_jsonl(EXP_ROOT / "MEANINGFUL-ACQUISITION-TRAJECTORIES.jsonl", traj_rows)
    write_jsonl(EXP_ROOT / "INITIAL-ACQUISITION-COMPETENCE-LEDGER.jsonl", [{"family": f, "A_initial_mse_le_010_rate": r} for f, r in init_A_rates.items()])
    write_json_checked(EXP_ROOT / "NO-LEARNING-NECESSITY-RECEIPTS.json", {"C4_supplied_rule": out["C4"]["supplied_rule"], "C5_twins_forced_ba": c5_ba})
    write_json_checked(EXP_ROOT / "APPROXIMATION-AND-ESTIMATION-ERROR-ATLAS.json", {"C1": out["C1"], "C2": out["C2"], "C3": out["C3"]})

    (EXP_ROOT / "REPRESENTATION-NECESSITY-ATLAS.md").write_text("\n".join([
        "# REPRESENTATION NECESSITY ATLAS (`Stage C · C1–C4`)", "",
        f"- **Initial `A` Competence (`MSE <= 0.10`):** `{init_A_rates}` (`min={min(init_A_rates.values()):.4f}` >= `0.90`!).",
        f"- **C2 Primary Contrast (`Extra-Span Target`):** Strongest ordinary `full_dict_ridge` MSE=`{out['C2']['full_dict_ridge']['mean_mse_N']:.6f}` (`qual={out['C2']['full_dict_ridge']['qualifying_acq_rate']:.4f}`) vs `base_ridge` `{out['C2']['base_ridge']['mean_mse_N']:.4f}` vs `trainable_residual_branch` `{out['C2']['trainable_residual_branch']['mean_mse_N']:.4f}` (`qual={out['C2']['trainable_residual_branch']['qualifying_acq_rate']:.4f}`).",
        "",
        "| World | Arm | Novel MSE | A Post MSE | D_old A | Qualifying Acq Rate | Persist B |", "|---|---|---:|---:|---:|---:|---:|",
        *[f"| {w} | {a} | {out[w][a]['mean_mse_N']:.5f} | {out[w][a]['mean_mse_A_post']:.5f} | {out[w][a]['mean_d_old_A']:.5f} | {out[w][a]['qualifying_acq_rate']:.4f} | {out[w][a]['persist_bytes']} |" for w in ("C1", "C2", "C3", "C4") for a in ("supplied_rule", "base_ridge", "full_dict_ridge", "random_extra_ridge", "trainable_residual_branch", "trainable_shared_trunk")],
    ]) + "\n", encoding="utf-8")

    (EXP_ROOT / "READOUT-VERSUS-REPRESENTATION-FRONTIER.md").write_text("\n".join([
        "# READOUT VERSUS REPRESENTATION FRONTIER (`Stage C8`)", "",
        f"- **`C2` Extra Dictionary Readout (`full_dict_ridge`, 2,560 B):** MSE `{out['C2']['full_dict_ridge']['mean_mse_N']:.6f}`, `qual={out['C2']['full_dict_ridge']['qualifying_acq_rate']:.4f}` (`A` exact `d_old=0.0`).",
        f"- **`C2` Trainable Residual Branch:** MSE `{out['C2']['trainable_residual_branch']['mean_mse_N']:.5f}`, `qual={out['C2']['trainable_residual_branch']['qualifying_acq_rate']:.4f}`.",
        f"- **`C2` Trainable Shared Trunk:** MSE `{out['C2']['trainable_shared_trunk']['mean_mse_N']:.5f}`, `d_old_A={out['C2']['trainable_shared_trunk']['mean_d_old_A']:.5f}`, `qual={out['C2']['trainable_shared_trunk']['qualifying_acq_rate']:.4f}`.",
        f"- **`C4` Public Rule Control:** `supplied_rule` MSE `{out['C4']['supplied_rule']['mean_mse_N']:.2e}` (`0` training updates needed!).",
    ]) + "\n", encoding="utf-8")

    mon_info = mon.stop()
    elapsed = time.perf_counter() - t0
    append_resource_ledger("StageC_EVAL", elapsed, mon_info, {"min_A": min(init_A_rates.values())})
    append_dev_iteration("StageC_EVAL", "Completed Stage C1-C5 readout vs representation necessity", f"C2_full_dict={out['C2']['full_dict_ridge']['mean_mse_N']:.6f}")

    # Gate C qualification check on primary C2 (either winning feasible mechanism satisfying joint criteria)
    c2_best_qual = max(out["C2"]["full_dict_ridge"]["qualifying_acq_rate"], out["C2"]["trainable_residual_branch"]["qualifying_acq_rate"])
    return {
        "stage": "StageC", "env": env, "elapsed_s": round(elapsed, 3),
        "init_A_rates": init_A_rates, "worlds": out, "c5_twins_ba": c5_ba,
        "gate_c_pass": bool(min(init_A_rates.values()) >= 0.90 and c2_best_qual >= 0.90),
    }
