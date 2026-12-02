#!/usr/bin/env python3
"""Track 2 — BANK-FORGE-JEV-C1 · Strictly OOF DEV Utility Simulation & Host-Clustered Power Analysis.

Uses ONLY the 64 DEV JEV calibration hosts (126 paired (fold, recipient_host) units across
Fold A and Fold B) from ctg-01-canonical-table-v01.json. Zero confirmatory contact.

Evaluates Arms A..H + O across:
  - Space 1: {Abstain, Dose-0.50} (consistent D3 features)
  - Space 2: {Abstain, Dose-1.00} (consistent D3 features)
  - Space 2b: {Abstain, R2-TopNorm-k8} (D2 schema diagnostic)
  - Space 3: {Abstain, Dose-0.50, Dose-1.00} (multi-action D3 policy)
  - Space 4: {Abstain, Dose-0.25, Dose-0.50, Dose-0.75, Dose-1.00} (full 5-dose D3 diagnostic)

Utility: U_i(a) = w_g * (dS_norm / 0.10) - w_c * cat_Sn_or_nll - w_r * retention_penalty
across risk-aversion band w_c / w_g in {2, 5, 10} (w_g = 1, w_r = 1).
Resource cost E_i(a) = compile_wall_ms disclosed separately (not inflated inside U).
"""
from __future__ import annotations

import json
import math
import sys
import time
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
import torch

THIS_DIR = Path(__file__).resolve().parent
if str(THIS_DIR) not in sys.path:
    sys.path.insert(0, str(THIS_DIR))

import run_bank07_p0_track2_atlas_v01 as p0  # noqa: E402
import run_bank07_p0_verification_addendum_v01 as v1  # noqa: E402

C1_POWER_OUT_PATH = p0.OUT_DIR / "bank-forge-jev-c1-dev-power-v01.json"

torch.set_num_threads(1)


def compute_unit_utility(row: dict | None, wc: float, wg: float = 1.0, wr: float = 1.0) -> dict:
    """Computes normalized behavioral gain G, catastrophe C, retention damage R, and utility U."""
    if row is None:
        return {"G": 0.0, "C": 0.0, "R": 0.0, "U": 0.0, "dSn": 0.0, "dNLL": 0.0, "dAcc": 0.0, "ms": 0.0}
    t = row["targets"]
    f = row["features"]
    d_sn = float(t["target_delta_norm_margin"])
    d_nll = float(t["target_delta_nll"])
    d_acc = float(t["target_delta_decision_acc"])
    cat = float(t["target_cat_Sn_or_nll"])

    sfg = f.get("src_fit_gain_norm")
    sfn = f.get("src_fit_nll_delta")
    ret_pen = 0.0
    if sfg is not None:
        ret_pen += max(0.0, -float(sfg)) / 0.10
    if sfn is not None:
        ret_pen += max(0.0, float(sfn)) / 0.05

    G = d_sn / 0.10
    ms = float(f["compile_wall_ms"]) if f.get("compile_wall_ms") is not None else 0.0
    U = wg * G - wc * cat - wr * ret_pen
    return {"G": G, "C": cat, "R": ret_pen, "U": U, "dSn": d_sn, "dNLL": d_nll, "dAcc": d_acc, "ms": ms}


def _normal_cdf(x: float) -> float:
    return 0.5 * (1.0 + math.erf(x / math.sqrt(2.0)))


def paired_host_cluster_comparison(
    units: list[tuple[str, str]],
    u_bank: np.ndarray,
    u_comp: np.ndarray,
    n_boot: int = 2000,
    seed: int = 2026,
) -> dict:
    """Collapses 126 (fold, host) units to 64 host-cluster means and estimates CI + power at n=64 & n=128."""
    host_diffs = defaultdict(list)
    for idx, (_fld, host) in enumerate(units):
        host_diffs[host].append(float(u_bank[idx] - u_comp[idx]))
    hosts = sorted(host_diffs.keys())
    d_host = np.array([float(np.mean(host_diffs[h])) for h in hosts], dtype=np.float64)
    n_h = len(d_host)
    mean_d = float(np.mean(d_host))
    sd_d = float(np.std(d_host, ddof=1)) if n_h > 1 else 0.0
    se_64 = sd_d / math.sqrt(max(1, n_h))
    dz = mean_d / sd_d if sd_d > 1e-12 else 0.0

    # Analytic one-sided Z-test power (alpha=0.025, z_crit=1.959964)
    z_crit = 1.959963984540054
    ana_power_64 = _normal_cdf(dz * math.sqrt(64.0) - z_crit)
    ana_power_128 = _normal_cdf(dz * math.sqrt(128.0) - z_crit)

    # Host-cluster bootstrap CI & empirical rejection power at n=64 and n=128
    rng = np.random.default_rng(seed)
    idx_64 = rng.integers(0, n_h, size=(n_boot, 64))
    samp_64 = d_host[idx_64]
    means_64 = np.mean(samp_64, axis=1)
    sds_64 = np.std(samp_64, axis=1, ddof=1)
    t_64 = np.where(sds_64 > 1e-12, means_64 / (sds_64 / math.sqrt(64.0)), 0.0)
    boot_power_64 = float(np.mean(t_64 > 1.99834))  # t_{63, 0.975}

    idx_128 = rng.integers(0, n_h, size=(n_boot, 128))
    samp_128 = d_host[idx_128]
    means_128 = np.mean(samp_128, axis=1)
    sds_128 = np.std(samp_128, axis=1, ddof=1)
    t_128 = np.where(sds_128 > 1e-12, means_128 / (sds_128 / math.sqrt(128.0)), 0.0)
    boot_power_128 = float(np.mean(t_128 > 1.97882))  # t_{127, 0.975}

    p_one_sided_obs = float(np.mean(means_64 <= 0.0))
    return {
        "n_unique_hosts": n_h,
        "mean_delta_u": round(mean_d, 4),
        "sd_host_cluster": round(sd_d, 4),
        "se_n64": round(se_64, 4),
        "effect_size_dz": round(dz, 4),
        "ci95_host_cluster": [round(float(np.percentile(means_64, 2.5)), 4), round(float(np.percentile(means_64, 97.5)), 4)],
        "one_sided_boot_p": round(p_one_sided_obs, 4),
        "analytic_power_n64": round(float(ana_power_64), 4),
        "analytic_power_n128": round(float(ana_power_128), 4),
        "cluster_boot_power_n64": round(boot_power_64, 4),
        "cluster_boot_power_n128": round(boot_power_128, 4),
    }


def summarize_arm_metrics(
    units: list[tuple[str, str]],
    chosen_actions: list[str],
    rows_by_action: dict[str, list[dict]],
    wc: float,
    stage_b_probed: list[bool] | None = None,
) -> tuple[dict, np.ndarray]:
    n = len(units)
    us = np.zeros(n, dtype=np.float64)
    gs, cs, rs, dsns, dnlls, daccs, mss = [], [], [], [], [], [], []
    act_counts = defaultdict(int)
    for i in range(n):
        act = chosen_actions[i]
        act_counts[act] += 1
        row = None if act == "Abstain" else rows_by_action[act][i]
        m = compute_unit_utility(row, wc=wc)
        us[i] = m["U"]
        gs.append(m["G"])
        cs.append(m["C"])
        rs.append(m["R"])
        dsns.append(m["dSn"])
        dnlls.append(m["dNLL"])
        daccs.append(m["dAcc"])
        mss.append(m["ms"])

    cov = 1.0 - (act_counts["Abstain"] / max(1, n))
    mean_c = float(np.mean(cs))
    acc_cat = float(np.mean([cs[i] for i in range(n) if chosen_actions[i] != "Abstain"])) if cov > 0 else 0.0
    summary = {
        "n_units": n,
        "coverage": round(cov, 4),
        "action_counts": dict(sorted(act_counts.items())),
        "mean_utility": round(float(np.mean(us)), 4),
        "mean_G": round(float(np.mean(gs)), 4),
        "cat_rate_cohort": round(mean_c, 4),
        "cat_rate_accepted": round(acc_cat, 4),
        "mean_R": round(float(np.mean(rs)), 4),
        "mean_dSn": round(float(np.mean(dsns)), 4),
        "mean_dNLL": round(float(np.mean(dnlls)), 5),
        "mean_dAcc_pp": round(float(np.mean(daccs)) * 100.0, 3),
        "mean_compile_ms": round(float(np.mean(mss)), 3),
    }
    if stage_b_probed is not None:
        summary["stage_b_probe_rate"] = round(float(np.mean(stage_b_probed)), 4)
    return summary, us


def tune_1d_threshold(
    feat_tr: np.ndarray,
    u_intervene_tr: np.ndarray,
    min_cov: float = 0.50,
) -> tuple[str, float]:
    """Selects optimal 1D threshold rule (<= thr or >= thr) strictly on train fold."""
    best_u = -1e18
    best_rule = ("ge", -1e18)
    qs = np.unique(np.percentile(feat_tr, np.linspace(5, 95, 37)))
    for direction in ("le", "ge"):
        for thr in qs:
            accept = (feat_tr <= thr) if direction == "le" else (feat_tr >= thr)
            if float(np.mean(accept)) < min_cov:
                continue
            mean_u = float(np.mean(np.where(accept, u_intervene_tr, 0.0)))
            if mean_u > best_u:
                best_u = mean_u
                best_rule = (direction, float(thr))
    return best_rule


def apply_1d_threshold(feat: np.ndarray, rule: tuple[str, float]) -> np.ndarray:
    direction, thr = rule
    return (feat <= thr) if direction == "le" else (feat >= thr)


def tune_3way_threshold(
    feat_tr: np.ndarray,
    u_a1_tr: np.ndarray,
    u_a2_tr: np.ndarray,
    a1_name: str,
    a2_name: str,
    min_cov: float = 0.50,
) -> tuple[tuple[str, str, str], float, float]:
    """Tunes two ordered quantile cutoffs (t1 <= t2) on a 1D feature and 3-region mapping on train fold."""
    qs = np.unique(np.percentile(feat_tr, np.linspace(10, 90, 17)))
    triples = [
        ("Abstain", a1_name, a2_name),
        ("Abstain", a2_name, a1_name),
        (a2_name, a1_name, "Abstain"),
        (a1_name, a2_name, "Abstain"),
        (a1_name, "Abstain", a2_name),
        (a2_name, "Abstain", a1_name),
    ]
    u_map = {"Abstain": np.zeros_like(u_a1_tr), a1_name: u_a1_tr, a2_name: u_a2_tr}
    best_u = -1e18
    best_cfg = (("Abstain", a1_name, a2_name), float(qs[0]), float(qs[-1]))
    for i_q in range(len(qs)):
        t1 = float(qs[i_q])
        m1 = feat_tr <= t1
        for j_q in range(i_q, len(qs)):
            t2 = float(qs[j_q])
            m3 = feat_tr > t2
            m2 = (~m1) & (~m3)
            for tri in triples:
                cov = (0.0 if tri[0] == "Abstain" else float(np.mean(m1))) + (
                    0.0 if tri[1] == "Abstain" else float(np.mean(m2))
                ) + (0.0 if tri[2] == "Abstain" else float(np.mean(m3)))
                if cov < min_cov:
                    continue
                u_tot = float(np.mean(np.where(m1, u_map[tri[0]], np.where(m2, u_map[tri[1]], u_map[tri[2]]))))
                if u_tot > best_u:
                    best_u = u_tot
                    best_cfg = (tri, t1, t2)
    return best_cfg


def apply_3way_threshold(feat: np.ndarray, cfg: tuple[tuple[str, str, str], float, float]) -> list[str]:
    tri, t1, t2 = cfg
    out = []
    for v in feat:
        if v <= t1:
            out.append(tri[0])
        elif v > t2:
            out.append(tri[2])
        else:
            out.append(tri[1])
    return out


def oof_inner_predict_action_models(
    rows_arm: list[dict],
    tr_idx: np.ndarray,
    te_idx: np.ndarray,
    allowed_cols: list[str],
) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Strictly inside outer training indices tr_idx:
    Runs 4-fold host-grouped inner CV to select best predictor family for P(cat) and E[dSn],
    returning (inner_oof_p_cat, inner_oof_pred_G_minus_R, te_p_cat, te_pred_G_minus_R)."""
    y_cat = np.array([r["targets"]["target_cat_Sn_or_nll"] for r in rows_arm], dtype=np.float64)
    y_gr = np.array([compute_unit_utility(r, wc=0.0)["U"] for r in rows_arm], dtype=np.float64)  # G - R

    inner_folds = p0.make_group_kfolds(rows_arm, tr_idx, lambda r: r["recipient_host"], k=4)
    tr_pos_map = {int(orig_i): pos for pos, orig_i in enumerate(tr_idx)}
    n_tr = len(tr_idx)

    cands_cat = ["LogReg", "GBDT", "MLP"]
    cands_gr = ["Ridge", "GBDT", "MLP"]
    oof_cat = {c: np.zeros(n_tr, dtype=np.float64) for c in cands_cat}
    oof_gr = {c: np.zeros(n_tr, dtype=np.float64) for c in cands_gr}

    for _fn, itr, ite in inner_folds:
        Xi_tr, Xi_te, _ = v1.build_filtered_design_matrices(rows_arm, itr, ite, allowed_cols, mode="full")
        # Catastrophe probability models
        oof_cat["LogReg"][[tr_pos_map[int(i)] for i in ite]] = v1.fit_predict_logreg_fast(Xi_tr, y_cat[itr], Xi_te)
        oof_cat["GBDT"][[tr_pos_map[int(i)] for i in ite]] = p0.fit_predict_gbdt(Xi_tr, y_cat[itr], Xi_te, task="binary", n_trees=30, lr=0.1)
        m_c, _, _ = v1.fit_predict_mlp_ensemble_full(Xi_tr, y_cat[itr], Xi_te, task="binary", seeds=(11, 22, 33))
        oof_cat["MLP"][[tr_pos_map[int(i)] for i in ite]] = m_c

        # G - R regression models
        oof_gr["Ridge"][[tr_pos_map[int(i)] for i in ite]] = p0.fit_predict_ridge(Xi_tr, y_gr[itr], Xi_te)
        oof_gr["GBDT"][[tr_pos_map[int(i)] for i in ite]] = p0.fit_predict_gbdt(Xi_tr, y_gr[itr], Xi_te, task="reg", n_trees=30, lr=0.1)
        m_g, _, _ = v1.fit_predict_mlp_ensemble_full(Xi_tr, y_gr[itr], Xi_te, task="reg", seeds=(11, 22, 33))
        oof_gr["MLP"][[tr_pos_map[int(i)] for i in ite]] = m_g

    best_cat_name = max(cands_cat, key=lambda c: p0.auroc_score(y_cat[tr_idx], oof_cat[c]) or 0.5)
    best_gr_name = min(cands_gr, key=lambda c: float(np.mean((y_gr[tr_idx] - oof_gr[c]) ** 2)))

    Xo_tr, Xo_te, _ = v1.build_filtered_design_matrices(rows_arm, tr_idx, te_idx, allowed_cols, mode="full")
    if best_cat_name == "LogReg":
        te_cat = v1.fit_predict_logreg_fast(Xo_tr, y_cat[tr_idx], Xo_te)
    elif best_cat_name == "GBDT":
        te_cat = p0.fit_predict_gbdt(Xo_tr, y_cat[tr_idx], Xo_te, task="binary", n_trees=30, lr=0.1)
    else:
        te_cat, _, _ = v1.fit_predict_mlp_ensemble_full(Xo_tr, y_cat[tr_idx], Xo_te, task="binary", seeds=(11, 22, 33, 44, 55))

    if best_gr_name == "Ridge":
        te_gr = p0.fit_predict_ridge(Xo_tr, y_gr[tr_idx], Xo_te)
    elif best_gr_name == "GBDT":
        te_gr = p0.fit_predict_gbdt(Xo_tr, y_gr[tr_idx], Xo_te, task="reg", n_trees=30, lr=0.1)
    else:
        te_gr, _, _ = v1.fit_predict_mlp_ensemble_full(Xo_tr, y_gr[tr_idx], Xo_te, task="reg", seeds=(11, 22, 33, 44, 55))

    return oof_cat[best_cat_name], oof_gr[best_gr_name], te_cat, te_gr


def choose_policy_with_lambda(
    action_names: list[str],
    pred_gr: dict[str, np.ndarray],
    pred_cat: dict[str, np.ndarray],
    lam: float,
    bias_shift: float = 0.0,
) -> list[str]:
    n = len(next(iter(pred_gr.values())))
    out = []
    for i in range(n):
        best_a = "Abstain"
        best_val = 0.0
        for a in action_names:
            val = float(pred_gr[a][i]) - lam * float(pred_cat[a][i]) + bias_shift
            if val > best_val:
                best_val = val
                best_a = a
        out.append(best_a)
    return out


def tune_policy_multiplier(
    action_names: list[str],
    oof_gr: dict[str, np.ndarray],
    oof_cat: dict[str, np.ndarray],
    true_u: dict[str, np.ndarray],
    wc: float,
    min_cov: float = 0.50,
) -> tuple[float, float]:
    """Tunes (lam, bias_shift) on inner OOF predictions to maximize true outer-train utility with coverage >= 0.50."""
    n = len(next(iter(true_u.values())))
    best_u = -1e18
    best_cfg = (wc, 0.0)
    lam_grid = sorted({0.5 * wc, 0.75 * wc, 1.0 * wc, 1.25 * wc, 1.5 * wc, 2.0 * wc, 5.0})
    bias_grid = (-0.5, 0.0, 0.5, 1.0, 2.0, 4.0)
    for lam in lam_grid:
        for b in bias_grid:
            acts = choose_policy_with_lambda(action_names, oof_gr, oof_cat, lam, b)
            cov = 1.0 - sum(1 for a in acts if a == "Abstain") / max(1, n)
            if cov < min_cov:
                continue
            u = float(np.mean([0.0 if acts[i] == "Abstain" else true_u[acts[i]][i] for i in range(n)]))
            if u > best_u:
                best_u = u
                best_cfg = (float(lam), float(b))
    return best_cfg


def evaluate_action_space(
    space_name: str,
    action_names: list[str],
    units: list[tuple[str, str]],
    rows_by_action: dict[str, list[dict]],
    cols_a: list[str],
    cols_b: list[str],
    outer_folds: list[tuple[str, np.ndarray, np.ndarray]],
    wc_list: tuple[float, ...] = (2.0, 5.0, 10.0),
) -> dict:
    """Runs full 8-fold host-grouped OOF evaluation of Arms A..H + O and power analysis."""
    n = len(units)
    # Precompute Stage A and Stage B OOF predictors once per outer fold & action (independent of wc!)
    fold_preds = []
    for fname, tr_idx, te_idx in outer_folds:
        a_oof_cat, a_oof_gr, a_te_cat, a_te_gr = {}, {}, {}, {}
        b_oof_cat, b_oof_gr, b_te_cat, b_te_gr = {}, {}, {}, {}
        for act in action_names:
            rows_a = rows_by_action[act]
            ac_o, ag_o, ac_t, ag_t = oof_inner_predict_action_models(rows_a, tr_idx, te_idx, cols_a)
            bc_o, bg_o, bc_t, bg_t = oof_inner_predict_action_models(rows_a, tr_idx, te_idx, cols_b)
            a_oof_cat[act], a_oof_gr[act], a_te_cat[act], a_te_gr[act] = ac_o, ag_o, ac_t, ag_t
            b_oof_cat[act], b_oof_gr[act], b_te_cat[act], b_te_gr[act] = bc_o, bg_o, bc_t, bg_t
        fold_preds.append((fname, tr_idx, te_idx, a_oof_cat, a_oof_gr, a_te_cat, a_te_gr, b_oof_cat, b_oof_gr, b_te_cat, b_te_gr))

    # Extract baseline 1D vectors for Arm D (rec_S_norm_src) and Arm E (rec_stratum_weak / src_fit_nll_delta)
    ref_rows = rows_by_action[action_names[0]]
    feat_margin = np.array([float(r["features"]["rec_S_norm_src"]) for r in ref_rows], dtype=np.float64)
    feat_weak = np.array([float(r["features"]["rec_stratum_weak"]) for r in ref_rows], dtype=np.float64)

    res_by_wc = {}
    for wc in wc_list:
        wc_key = f"wc_over_wg_{int(wc)}"
        true_u = {
            act: np.array([compute_unit_utility(r, wc=wc)["U"] for r in rows_by_action[act]], dtype=np.float64)
            for act in action_names
        }

        chosen = {
            "Arm_A_NoOp": ["Abstain"] * n,
            f"Arm_B_Always_{action_names[0]}": [action_names[0]] * n,
            "Arm_D_RecMargin": ["Abstain"] * n,
            "Arm_E1_StageA_WeakStratum": ["Abstain"] * n,
            "Arm_E2_StageB_SrcFitNLL": ["Abstain"] * n,
            "Arm_F_BANK_StageA": ["Abstain"] * n,
            "Arm_G_BANK_StageB": ["Abstain"] * n,
            "Arm_H_BANK_SeqStageAB": ["Abstain"] * n,
            "Arm_O_Oracle": ["Abstain"] * n,
        }
        if len(action_names) > 1:
            chosen[f"Arm_B2_Always_{action_names[-1]}"] = [action_names[-1]] * n

        stage_b_probed_h = [False] * n

        # Oracle O
        for i in range(n):
            best_a = "Abstain"
            best_u = 0.0
            for act in action_names:
                if true_u[act][i] > best_u:
                    best_u = float(true_u[act][i])
                    best_a = act
            chosen["Arm_O_Oracle"][i] = best_a

        for fname, tr_idx, te_idx, a_oof_cat, a_oof_gr, a_te_cat, a_te_gr, b_oof_cat, b_oof_gr, b_te_cat, b_te_gr in fold_preds:
            # Arm D (rec_S_norm_src threshold)
            if len(action_names) == 1:
                act = action_names[0]
                rule_d = tune_1d_threshold(feat_margin[tr_idx], true_u[act][tr_idx], min_cov=0.50)
                mask_d = apply_1d_threshold(feat_margin[te_idx], rule_d)
                for pos, orig_i in enumerate(te_idx):
                    chosen["Arm_D_RecMargin"][int(orig_i)] = act if mask_d[pos] else "Abstain"
            else:
                a1, a2 = action_names[0], action_names[-1]
                cfg_d = tune_3way_threshold(feat_margin[tr_idx], true_u[a1][tr_idx], true_u[a2][tr_idx], a1, a2, min_cov=0.50)
                acts_d = apply_3way_threshold(feat_margin[te_idx], cfg_d)
                for pos, orig_i in enumerate(te_idx):
                    chosen["Arm_D_RecMargin"][int(orig_i)] = acts_d[pos]

            # Arm E1 (rec_stratum_weak: test keeping weak=1 vs strong=0 vs all inside train fold, subject to cov>=0.50)
            best_e1_u = -1e18
            best_e1_act = {0: action_names[0], 1: action_names[0]}
            cand_acts = ["Abstain"] + action_names
            for a0 in cand_acts:
                for a1_w in cand_acts:
                    acts_tr = [a1_w if feat_weak[int(i)] > 0.5 else a0 for i in tr_idx]
                    cov = 1.0 - sum(1 for a in acts_tr if a == "Abstain") / len(tr_idx)
                    if cov < 0.50:
                        continue
                    u_m = float(np.mean([0.0 if acts_tr[k] == "Abstain" else true_u[acts_tr[k]][int(tr_idx[k])] for k in range(len(tr_idx))]))
                    if u_m > best_e1_u:
                        best_e1_u = u_m
                        best_e1_act = {0: a0, 1: a1_w}
            for orig_i in te_idx:
                wflag = 1 if feat_weak[int(orig_i)] > 0.5 else 0
                chosen["Arm_E1_StageA_WeakStratum"][int(orig_i)] = best_e1_act[wflag]

            # Arm E2 (Stage B single structural probe threshold: src_fit_nll_delta)
            ref_a = action_names[-1]
            feat_sfit = np.array([float(r["features"]["src_fit_nll_delta"]) for r in rows_by_action[ref_a]], dtype=np.float64)
            if len(action_names) == 1:
                rule_e2 = tune_1d_threshold(feat_sfit[tr_idx], true_u[ref_a][tr_idx], min_cov=0.50)
                mask_e2 = apply_1d_threshold(feat_sfit[te_idx], rule_e2)
                for pos, orig_i in enumerate(te_idx):
                    chosen["Arm_E2_StageB_SrcFitNLL"][int(orig_i)] = ref_a if mask_e2[pos] else "Abstain"
            else:
                a1, a2 = action_names[0], action_names[-1]
                cfg_e2 = tune_3way_threshold(feat_sfit[tr_idx], true_u[a1][tr_idx], true_u[a2][tr_idx], a1, a2, min_cov=0.50)
                acts_e2 = apply_3way_threshold(feat_sfit[te_idx], cfg_e2)
                for pos, orig_i in enumerate(te_idx):
                    chosen["Arm_E2_StageB_SrcFitNLL"][int(orig_i)] = acts_e2[pos]

            # Arm F (BANK Stage A) & Arm G (BANK Stage B)
            tr_u_slice = {act: true_u[act][tr_idx] for act in action_names}
            lam_f, b_f = tune_policy_multiplier(action_names, a_oof_gr, a_oof_cat, tr_u_slice, wc=wc, min_cov=0.50)
            acts_f = choose_policy_with_lambda(action_names, a_te_gr, a_te_cat, lam_f, b_f)
            lam_g, b_g = tune_policy_multiplier(action_names, b_oof_gr, b_oof_cat, tr_u_slice, wc=wc, min_cov=0.50)
            acts_g = choose_policy_with_lambda(action_names, b_te_gr, b_te_cat, lam_g, b_g)
            for pos, orig_i in enumerate(te_idx):
                chosen["Arm_F_BANK_StageA"][int(orig_i)] = acts_f[pos]
                chosen["Arm_G_BANK_StageB"][int(orig_i)] = acts_g[pos]

            # Arm H (Sequential Stage A -> conditional Stage B on uncertain middle band)
            acts_f_tr = choose_policy_with_lambda(action_names, a_oof_gr, a_oof_cat, lam_f, b_f)
            acts_g_tr = choose_policy_with_lambda(action_names, b_oof_gr, b_oof_cat, lam_g, b_g)
            # Defer to Stage B when Stage-A max catastrophe prob lies inside uncertainty band [tau_lo, tau_hi]
            max_pcat_a_tr = np.max(np.stack([a_oof_cat[a] for a in action_names], axis=0), axis=0)
            max_pcat_a_te = np.max(np.stack([a_te_cat[a] for a in action_names], axis=0), axis=0)
            best_h_u = -1e18
            best_band = (0.10, 0.45)
            q_band = np.unique(np.percentile(max_pcat_a_tr, [15, 30, 50, 70, 85]))
            for il in range(len(q_band)):
                for ih in range(il, len(q_band)):
                    lo, hi = float(q_band[il]), float(q_band[ih])
                    u_h_tr = [
                        (0.0 if (acts_g_tr[k] if lo <= max_pcat_a_tr[k] <= hi else acts_f_tr[k]) == "Abstain"
                         else float(tr_u_slice[acts_g_tr[k] if lo <= max_pcat_a_tr[k] <= hi else acts_f_tr[k]][k]))
                        for k in range(len(tr_idx))
                    ]
                    if float(np.mean(u_h_tr)) > best_h_u:
                        best_h_u = float(np.mean(u_h_tr))
                        best_band = (lo, hi)
            lo, hi = best_band
            for pos, orig_i in enumerate(te_idx):
                probed = bool(lo <= max_pcat_a_te[pos] <= hi)
                stage_b_probed_h[int(orig_i)] = probed
                chosen["Arm_H_BANK_SeqStageAB"][int(orig_i)] = acts_g[pos] if probed else acts_f[pos]

        # Summarize all arms
        arm_summaries = {}
        arm_u_vecs = {}
        for aname, acts in chosen.items():
            sb = stage_b_probed_h if aname == "Arm_H_BANK_SeqStageAB" else None
            summ, u_vec = summarize_arm_metrics(units, acts, rows_by_action, wc=wc, stage_b_probed=sb)
            arm_summaries[aname] = summ
            arm_u_vecs[aname] = u_vec

        # Analytic Matched-Coverage Random Abstention comparator (Arm C) paired to each BANK arm
        b_primary_name = f"Arm_B_Always_{action_names[0]}"
        u_b = arm_u_vecs[b_primary_name]
        b_summ = arm_summaries[b_primary_name]

        power_comparisons = {}
        for bank_arm in ("Arm_F_BANK_StageA", "Arm_G_BANK_StageB", "Arm_H_BANK_SeqStageAB"):
            cov_bank = arm_summaries[bank_arm]["coverage"]
            u_c_matched = cov_bank * u_b
            arm_summaries[f"Arm_C_MatchedRandom_to_{bank_arm}"] = {
                "coverage": cov_bank,
                "mean_utility": round(cov_bank * b_summ["mean_utility"], 4),
                "cat_rate_cohort": round(cov_bank * b_summ["cat_rate_cohort"], 4),
                "mean_dSn": round(cov_bank * b_summ["mean_dSn"], 4),
                "mean_dNLL": round(cov_bank * b_summ["mean_dNLL"], 5),
            }
            comp_map = {
                "Rung1_vs_ArmB_Always": u_b,
                "Rung1_vs_ArmC_MatchedRandom": u_c_matched,
                "Rung2_vs_ArmD_RecMargin": arm_u_vecs["Arm_D_RecMargin"],
                "Rung2_vs_ArmE1_StageA_Weak": arm_u_vecs["Arm_E1_StageA_WeakStratum"],
                "Rung2_vs_ArmE2_StageB_SrcFit": arm_u_vecs["Arm_E2_StageB_SrcFitNLL"],
            }
            power_comparisons[bank_arm] = {
                cname: paired_host_cluster_comparison(units, arm_u_vecs[bank_arm], u_c, n_boot=2000, seed=2026)
                for cname, u_c in comp_map.items()
            }

        res_by_wc[wc_key] = {
            "weights": {"w_g": 1.0, "w_c": wc, "w_r": 1.0, "w_e": 0.0},
            "arms": arm_summaries,
            "paired_host_cluster_power": power_comparisons,
        }
    return {"action_space": action_names, "by_risk_aversion": res_by_wc}


def main() -> int:
    t0 = time.perf_counter()
    mem_start = p0.get_process_memory_mib()
    tbl = json.loads(p0.CANONICAL_TABLE_PATH.read_text(encoding="utf-8"))
    rows = tbl["rows"]
    feature_stages = tbl["feature_stages"]
    cols_a = [c for c, st in feature_stages.items() if st == "PRE_COMPILE" and c != "pre_headroom_z"]
    cols_b = [c for c, st in feature_stages.items() if st in ("PRE_COMPILE", "POST_COMPILE_PRE_EVAL") and c != "pre_headroom_z"]

    jev_rows = [r for r in rows if r["substrate"] == "JEV"]
    by_arm = defaultdict(dict)
    for r in jev_rows:
        by_arm[r["arm"]][(r["fold"], r["recipient_host"])] = r

    units = sorted(by_arm["Dose-0.50"].keys())
    assert len(units) == 126, len(units)
    for act in ("Dose-0.25", "Dose-0.50", "Dose-0.75", "Dose-1.00", "R2-TopNorm-k8"):
        assert set(by_arm[act].keys()) == set(units), f"Key mismatch on {act}"

    rows_by_action = {
        act: [by_arm[act][u] for u in units]
        for act in ("Dose-0.25", "Dose-0.50", "Dose-0.75", "Dose-1.00", "R2-TopNorm-k8")
    }

    # Build 8-fold host-grouped CV across the 64 unique recipient hosts (8 hosts per outer test fold)
    # Using Dose-0.50 row indexing since units are aligned across all arms
    ref_rows = rows_by_action["Dose-0.50"]
    all_idx = np.arange(len(units), dtype=np.int64)
    outer_folds = p0.make_group_kfolds(ref_rows, all_idx, lambda r: r["recipient_host"], k=8)
    for _fn, tr_i, te_i in outer_folds:
        assert ({ref_rows[i]["recipient_host"] for i in tr_i} & {ref_rows[i]["recipient_host"] for i in te_i}) == set()

    spaces = {
        "Space1_Dose050_Binary": ["Dose-0.50"],
        "Space2_Dose100_Binary": ["Dose-1.00"],
        "Space2b_R2TopNormK8_D2Schema": ["R2-TopNorm-k8"],
        "Space3_ThreeAction_Policy": ["Dose-0.50", "Dose-1.00"],
        "Space4_FiveDose_Policy": ["Dose-0.25", "Dose-0.50", "Dose-0.75", "Dose-1.00"],
    }

    space_results = {}
    for sname, actions in spaces.items():
        space_results[sname] = evaluate_action_space(
            sname, actions, units, rows_by_action, cols_a, cols_b, outer_folds, wc_list=(2.0, 5.0, 10.0)
        )
        print(f"[C1-DEV] Completed {sname}.", flush=True)

    # Evaluate Hard DEV Pre-Gate summary across Space 1, Space 2, Space 3
    gate_matrix = {}
    for sname in ("Space1_Dose050_Binary", "Space2_Dose100_Binary", "Space2b_R2TopNormK8_D2Schema", "Space3_ThreeAction_Policy"):
        gate_matrix[sname] = {}
        for wc_key in ("wc_over_wg_2", "wc_over_wg_5", "wc_over_wg_10"):
            gate_matrix[sname][wc_key] = {}
            for bank_arm in ("Arm_F_BANK_StageA", "Arm_G_BANK_StageB", "Arm_H_BANK_SeqStageAB"):
                pw = space_results[sname]["by_risk_aversion"][wc_key]["paired_host_cluster_power"][bank_arm]
                r1_b = pw["Rung1_vs_ArmB_Always"]
                r1_c = pw["Rung1_vs_ArmC_MatchedRandom"]
                r2_d = pw["Rung2_vs_ArmD_RecMargin"]
                gate_matrix[sname][wc_key][bank_arm] = {
                    "R1_vs_B_boot_pwr_64": r1_b["cluster_boot_power_n64"],
                    "R1_vs_B_boot_pwr_128": r1_b["cluster_boot_power_n128"],
                    "R1_vs_C_boot_pwr_64": r1_c["cluster_boot_power_n64"],
                    "R1_vs_C_boot_pwr_128": r1_c["cluster_boot_power_n128"],
                    "R2_vs_D_boot_pwr_64": r2_d["cluster_boot_power_n64"],
                    "R2_vs_D_boot_pwr_128": r2_d["cluster_boot_power_n128"],
                    "R2_vs_D_delta_u": r2_d["mean_delta_u"],
                    "R2_vs_D_p": r2_d["one_sided_boot_p"],
                    "passes_80pct_gate_n64": bool(
                        r1_b["cluster_boot_power_n64"] >= 0.80
                        and r1_c["cluster_boot_power_n64"] >= 0.80
                        and r2_d["cluster_boot_power_n64"] >= 0.80
                    ),
                }

    mem_end = p0.get_process_memory_mib()
    out_doc = {
        "schema": "forge.bank_forge_jev_c1.dev_utility_power.v1",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "runtime_seconds": round(time.perf_counter() - t0, 3),
        "memory_telemetry": {"start": mem_start, "end": mem_end},
        "custody_boundary": {
            "held_out_128_opened": False,
            "r3_eval_panel_opened": False,
            "n_dev_unique_hosts": len({h for _, h in units}),
            "n_paired_fold_host_units": len(units),
        },
        "utility_definition": {
            "formula": "U_i(a) = w_g * (delta_S_norm / 0.10) - w_c * cat_Sn_or_nll - w_r * (max(0, -src_fit_gain_norm)/0.10 + max(0, src_fit_nll_delta)/0.05)",
            "risk_aversion_band": ["wc/wg=2 (gain-seeking)", "wc/wg=5 (balanced)", "wc/wg=10 (safety-first)"],
            "cost_accounting": "compile_wall_ms disclosed separately (w_e = 0 inside U_i so 2.8-267 ms compilation does not distort Stage A vs B).",
        },
        "spaces": space_results,
        "dev_pre_gate_power_matrix": gate_matrix,
    }
    C1_POWER_OUT_PATH.write_text(json.dumps(out_doc, indent=2) + "\n", encoding="utf-8")
    print(f"[C1-DEV] Complete in {out_doc['runtime_seconds']}s -> {C1_POWER_OUT_PATH}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
