"""Unified evaluation & terminal qualification orchestrator (`DEFECT-03` part 2) — guarded against unauthorized terminal runs."""
from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import random
import sys
import time
from typing import Any

import numpy as np
import torch

from .analytical_bayes import (
    compute_belief_from_history,
    exact_counterfactual_targets,
    exact_pubbayes_best_action,
    priv_oracle_best_action,
)
from .features import FirewallViolationError, encode_public_features
from .generate_terminal_splits import load_pairs_jsonl, load_worlds_jsonl
from .metrics import (
    balanced_tie_auc,
    binary_ece,
    cluster_bootstrap_ci,
    counterfactual_identifiable_concordance,
    exact_mcnemar_one_sided_p,
    holm_bonferroni_adjust,
    interval_coverage_and_width,
    multiclass_brier,
    multiclass_nll,
    paired_cluster_onesided_p,
    pinball_loss_expected,
    pinball_loss_realized,
    spearman_corr,
    spearman_corr_v1_2_legacy,
    wilson_ci_95,
)
from .models import (
    ConvexLinearActionCond,
    FactorizedPred,
    FlatActionMLP,
    predict_batch,
    set_deterministic_cpu,
)
from .policies import (
    FROZEN_CONTINUATION_POLICIES,
    LookaheadRiskPlanner,
    build_pubbayes_selector,
    policy_A_fixed_static,
    policy_B_random_legal,
    policy_C_obligation_driven,
    policy_D1_obs_safe_static,
    policy_D2_adaptive_heuristic,
    rollout_closed_loop_episode,
)
from .simulator import (
    OUTCOME_NAMES,
    RESOURCE_DIMS,
    ActionChoice,
    episode_utility,
    export_public_state_dict,
    initial_sim_state,
    legal_actions_and_admissibility,
    normalized_total_cost,
    step_realized,
)
from .world_spec import (
    EVAL_SPEC_PROFILES,
    TRAIN_SPEC_PROFILE,
    WorldInstance,
    apply_p2a_surface_transform,
    apply_p2b_presentation_shift,
    generate_authorized_split,
    generate_twin_a_pairs,
    generate_twin_b_pairs,
    twin_b_regime_counts,
)


def build_counterfactual_dataset(
    worlds: list[WorldInstance],
    horizon_H: int = 3,
    include_step1: bool = True,
    seed: int = 777,
    eval_profile_override=None,
) -> dict[str, Any]:
    """
    Build exact analytical counterfactual tensors.
    Uses `w.spec_profile` (i.e. `EvalSpec` on terminal partitions, `TrainSpec` on TRAIN/DEV)
    unless `eval_profile_override` is passed (for `E_PubBayes_TrainSpec` diagnostic under shift).
    """
    rng = random.Random(seed)
    X_list: list[np.ndarray] = []
    X_no_act: list[np.ndarray] = []
    X_no_state: list[np.ndarray] = []
    X_no_hist: list[np.ndarray] = []
    y_imm_list: list[np.ndarray] = []
    y_c1_list: list[np.ndarray] = []
    y_out_list: list[np.ndarray] = []
    y_unc_list: list[np.ndarray] = []
    y_c2_list: list[np.ndarray] = []
    dh_vals_list: list[np.ndarray] = []
    dh_probs_list: list[np.ndarray] = []
    dh_exact_q_list: list[np.ndarray] = []
    dh_realized_list: list[float] = []
    exp_dh_list: list[float] = []
    is_stoch_list: list[bool] = []
    bayes_u_list: list[float] = []
    realized_out_list: list[np.ndarray] = []
    meta_cluster: list[str] = []
    meta_fork_id: list[str] = []
    meta_regime: list[str] = []
    meta_act: list[str] = []
    meta_eig_z: list[float] = []

    for w in worlds:
        prof = eval_profile_override if eval_profile_override is not None else w.spec_profile
        s0 = initial_sim_state(w)
        states_to_eval = [(s0, "t0")]
        if include_step1:
            cur = s0
            for step_idx_lbl in ("t1", "t2"):
                legal_cur, _, _ = legal_actions_and_admissibility(cur)
                non_term = [a for a in legal_cur if a.action_id not in ("A7_Abstain", "A8_SubmitOperationalDisposition")]
                if not non_term:
                    break
                if rng.random() < 0.60:
                    b_cur = compute_belief_from_history(w.public_cues, cur.history, TRAIN_SPEC_PROFILE, s0)
                    cand_a = exact_pubbayes_best_action(b_cur, cur, TRAIN_SPEC_PROFILE)
                    if cand_a.action_id in ("A7_Abstain", "A8_SubmitOperationalDisposition"):
                        cand_a = rng.choice(non_term)
                else:
                    cand_a = rng.choice(non_term)
                cur, _ = step_realized(w, cur, cand_a, rng)
                if cur.terminal:
                    break
                states_to_eval.append((cur, step_idx_lbl))

        for st, step_lbl in states_to_eval:
            belief = compute_belief_from_history(w.public_cues, st.history, prof, initial_sim_state(w))
            pub = export_public_state_dict(st)
            legal, _, _ = legal_actions_and_admissibility(st)
            for p_idx, (_, pi_fn) in enumerate(FROZEN_CONTINUATION_POLICIES):
                fork_id = f"{w.source_cluster_id}_{step_lbl}_pi{p_idx}"
                for act in legal:
                    tgt = exact_counterfactual_targets(belief, st, act, pi_fn, horizon_H, prof)
                    feat = encode_public_features(pub, act, policy_idx=p_idx, horizon_H=horizon_H)
                    X_list.append(feat)
                    X_no_act.append(encode_public_features(pub, act, policy_idx=p_idx, horizon_H=horizon_H, ablate_zero_action=True))
                    X_no_state.append(encode_public_features(pub, act, policy_idx=p_idx, horizon_H=horizon_H, ablate_zero_state=True))
                    X_no_hist.append(encode_public_features(pub, act, policy_idx=p_idx, horizon_H=horizon_H, ablate_zero_history=True))

                    y_imm_list.append(np.array(tgt["imm_cat_probs"], dtype=np.float32))
                    y_c1_list.append(np.array([tgt["imm_cost"][d] for d in RESOURCE_DIMS], dtype=np.float32))
                    mu_y = np.array(tgt["mu_Y"], dtype=np.float32)
                    y_out_list.append(mu_y)
                    y_unc_list.append(np.array([
                        tgt["expected_pos_entropy_shock"],
                        tgt["p_entropy_increase"],
                        tgt["EIG_disp"],
                        tgt["EIG_joint_Z"],
                        tgt["VOI_pi"],
                    ], dtype=np.float32))
                    y_c2_list.append(np.array([tgt["down_cost"][d] for d in RESOURCE_DIMS], dtype=np.float32))
                    dh_v = np.array(tgt["dh_vals"], dtype=np.float32)
                    dh_p = np.array(tgt["dh_probs"], dtype=np.float32)
                    dh_vals_list.append(dh_v)
                    dh_probs_list.append(dh_p)
                    dh_exact_q_list.append(np.array(tgt["dh_exact_quantiles"], dtype=np.float32))
                    exp_dh_list.append(float(tgt["expected_delta_H_disp"]))
                    is_stoch_list.append(bool(tgt["is_stochastic_dh"]))
                    bayes_u_list.append(float(tgt["expected_utility"]))

                    # Sample one realized dH atom under CRN matching marginal distribution
                    u_dh = rng.random()
                    cum_dh = 0.0
                    dh_real = float(dh_v[0])
                    for kv, kp in zip(dh_v, dh_p):
                        if kp <= 0.0:
                            continue
                        cum_dh += float(kp)
                        if u_dh <= cum_dh:
                            dh_real = float(kv)
                            break
                    dh_realized_list.append(dh_real)

                    u_draw = rng.random()
                    cum = 0.0
                    real_idx = 5
                    for k_i, pk in enumerate(mu_y):
                        cum += float(pk)
                        if u_draw <= cum:
                            real_idx = k_i
                            break
                    oh = np.zeros(len(OUTCOME_NAMES), dtype=np.float32)
                    oh[real_idx] = 1.0
                    realized_out_list.append(oh)

                    meta_cluster.append(w.source_cluster_id)
                    meta_fork_id.append(fork_id)
                    meta_regime.append(w.regime_tag)
                    meta_act.append(f"{act.action_id}:{act.arg}")
                    meta_eig_z.append(float(tgt["EIG_joint_Z"]))

    return {
        "X": np.stack(X_list),
        "X_no_act": np.stack(X_no_act),
        "X_no_state": np.stack(X_no_state),
        "X_no_hist": np.stack(X_no_hist),
        "imm_cat": np.stack(y_imm_list),
        "imm_cost": np.stack(y_c1_list),
        "mu_Y": np.stack(y_out_list),
        "unc": np.stack(y_unc_list),
        "down_cost": np.stack(y_c2_list),
        "dh_vals": np.stack(dh_vals_list),
        "dh_probs": np.stack(dh_probs_list),
        "dh_exact_quant": np.stack(dh_exact_q_list),
        "dh_realized": np.array(dh_realized_list, dtype=np.float64),
        "expected_dh": np.array(exp_dh_list, dtype=np.float64),
        "is_stochastic_dh": np.array(is_stoch_list, dtype=bool),
        "bayes_u": np.array(bayes_u_list, dtype=np.float64),
        "realized_Y": np.stack(realized_out_list),
        "cluster_id": meta_cluster,
        "fork_id": meta_fork_id,
        "regime": meta_regime,
        "action": meta_act,
        "eig_z": np.array(meta_eig_z, dtype=np.float64),
    }


def _round_or_none(val: float | None, ndigits: int = 4) -> float | None:
    return None if val is None else round(val, ndigits)


def evaluate_quantile_slices(
    q_pred: np.ndarray,
    ds: dict[str, Any],
    bayes_pin_all: np.ndarray,
    B_boot: int = 1000,
) -> dict[str, Any]:
    """Compute pinball loss excess, coverage, width, and crossings across `ALL`, `DETERMINISTIC`, `STOCHASTIC`, `A2`."""
    dh_v = ds["dh_vals"]
    dh_p = ds["dh_probs"]
    dh_real = ds["dh_realized"]
    is_stoch = ds["is_stochastic_dh"]
    a2_mask = np.array([a.startswith("A2_SearchPotentialDefeaters") for a in ds["action"]])
    a7_a8_mask = np.array([a.startswith("A7_Abstain") or a.startswith("A8_SubmitOperationalDisposition") for a in ds["action"]])

    slices = {
        "ALL": np.ones(len(q_pred), dtype=bool),
        "DETERMINISTIC_ONLY": ~is_stoch,
        "STOCHASTIC_ONLY": is_stoch,
        "A2_ONLY": a2_mask,
    }

    m_pin_all = pinball_loss_expected(q_pred, dh_v, dh_p)
    m_pin_real = pinball_loss_realized(q_pred, dh_real)

    out: dict[str, Any] = {}
    for sname, mask in slices.items():
        if not np.any(mask):
            out[sname] = {"n_rows": 0}
            continue
        cids_sub = [c for c, keep in zip(ds["cluster_id"], mask) if keep]
        ex_pin = m_pin_all[mask] - bayes_pin_all[mask]
        pt, lo, hi = cluster_bootstrap_ci(cids_sub, ex_pin, B=B_boot, seed=510, alpha_two_sided=0.10)
        cov = interval_coverage_and_width(q_pred[mask], dh_v[mask], dh_p[mask], dh_real[mask])
        cov["expected_pinball_loss"] = round(float(np.mean(m_pin_all[mask])), 6)
        cov["realized_pinball_loss"] = round(float(np.mean(m_pin_real[mask])), 6)
        cov["bayes_expected_pinball_loss"] = round(float(np.mean(bayes_pin_all[mask])), 6)
        cov["pinball_excess_vs_bayes"] = round(pt, 6)
        cov["pinball_excess_95_upper_ci"] = round(hi, 6)
        out[sname] = cov

    term_max_abs = float(np.max(np.abs(q_pred[a7_a8_mask]))) if np.any(a7_a8_mask) else 0.0
    out["terminal_action_max_abs_quantile_err"] = round(term_max_abs, 8)
    return out


def evaluate_track_a_partition(
    ds: dict[str, Any],
    models: dict[str, torch.nn.Module],
    telemetries: dict[str, Any] | None = None,
    B_boot: int = 1000,
    include_legacy_v1_2_spearman: bool = False,
) -> tuple[dict[str, Any], dict[str, dict[str, np.ndarray]]]:
    """Evaluate Track A predictive fidelity, Spearman slices (`DEFECT-01`), and `[q05,q50,q95]` intervals (`DEFECT-02`)."""
    bayes_mu = ds["mu_Y"]
    bayes_nll_vec = multiclass_nll(bayes_mu, bayes_mu)
    bayes_real_nll_vec = multiclass_nll(bayes_mu, ds["realized_Y"])
    bayes_brier_vec = multiclass_brier(bayes_mu, bayes_mu)
    bayes_q = ds["dh_exact_quant"]
    bayes_pin_all = pinball_loss_expected(bayes_q, ds["dh_vals"], ds["dh_probs"])
    bayes_quant_slices = evaluate_quantile_slices(bayes_q, ds, bayes_pin_all, B_boot=B_boot)
    bayes_conc = counterfactual_identifiable_concordance(
        bayes_mu[:, 0], bayes_mu[:, 1], ds["bayes_u"],
        bayes_mu[:, 0], ds["bayes_u"], ds["fork_id"],
    )

    track_a: dict[str, Any] = {
        "E_PubBayes_EvalSpec_Floor": {
            "expected_nll": round(float(np.mean(bayes_nll_vec)), 6),
            "realized_nll": round(float(np.mean(bayes_real_nll_vec)), 6),
            "expected_brier": round(float(np.mean(bayes_brier_vec)), 6),
            "identifiable_concordance": bayes_conc["concordance_accuracy"],
            "quantile_diagnostics": bayes_quant_slices,
        }
    }

    dev_X_map = {
        "Ab1_StateOnly": ds["X_no_act"],
        "Ab2_ActionOnly": ds["X_no_state"],
        "Ab3_Markov_S_Only": ds["X_no_hist"],
    }

    a2_mask = np.array([a.startswith("A2_SearchPotentialDefeaters") for a in ds["action"]])
    stoch_mask = ds["is_stochastic_dh"]
    pos_shock_gt0 = ds["unc"][:, 0] > 1e-6

    preds_cache: dict[str, dict[str, np.ndarray]] = {}
    nll_vecs: dict[str, np.ndarray] = {}
    for mname, mdl in models.items():
        X_ev = dev_X_map.get(mname, ds["X"])
        pr = predict_batch(mdl, X_ev)
        preds_cache[mname] = pr
        nll_exp = multiclass_nll(pr["out_probs"], bayes_mu)
        nll_vecs[mname] = nll_exp
        nll_real = multiclass_nll(pr["out_probs"], ds["realized_Y"])
        imm_nll = multiclass_nll(pr["imm_probs"], ds["imm_cat"])
        excess_vec = nll_exp - bayes_nll_vec
        ex_pt, _, ex_hi = cluster_bootstrap_ci(ds["cluster_id"], excess_vec, B=B_boot, seed=500, alpha_two_sided=0.10)
        brier_exp = float(np.mean(multiclass_brier(pr["out_probs"], bayes_mu)))
        ece_fc = binary_ece(pr["out_probs"][:, 0], ds["realized_Y"][:, 0])

        p_vc = pr["out_probs"][:, 1]
        p_fc = pr["out_probs"][:, 0]
        c_vec = pr["down_cost"]
        c_norm = (c_vec[:, 0] + c_vec[:, 1] + 0.05 * c_vec[:, 2] + 80.0 * c_vec[:, 3] + 2.0 * c_vec[:, 4]) / 1000.0
        pred_u = 1.0 * p_vc - 10.0 * p_fc - 0.05 * c_norm
        conc = counterfactual_identifiable_concordance(
            bayes_mu[:, 0], bayes_mu[:, 1], ds["bayes_u"],
            p_fc, pred_u, ds["fork_id"],
        )

        # Exact tie-corrected Spearman correlations (`DEFECT-01` fix)
        spearman_v13 = {
            "pos_entropy_shock_ALL": _round_or_none(spearman_corr(pr["unc"][:, 0], ds["unc"][:, 0])),
            "pos_entropy_shock_A2": _round_or_none(spearman_corr(pr["unc"][a2_mask, 0], ds["unc"][a2_mask, 0])),
            "pos_entropy_shock_STOCHASTIC": _round_or_none(spearman_corr(pr["unc"][stoch_mask, 0], ds["unc"][stoch_mask, 0])),
            "pos_entropy_shock_GT0_STRATA": _round_or_none(spearman_corr(pr["unc"][pos_shock_gt0, 0], ds["unc"][pos_shock_gt0, 0])),
            "p_entropy_increase_ALL": _round_or_none(spearman_corr(pr["unc"][:, 1], ds["unc"][:, 1])),
            "p_entropy_increase_A2": _round_or_none(spearman_corr(pr["unc"][a2_mask, 1], ds["unc"][a2_mask, 1])),
            "EIG_disp_ALL": _round_or_none(spearman_corr(pr["unc"][:, 2], ds["unc"][:, 2])),
            "EIG_joint_Z_ALL": _round_or_none(spearman_corr(pr["unc"][:, 3], ds["unc"][:, 3])),
            "VOI_pi_ALL": _round_or_none(spearman_corr(pr["unc"][:, 4], ds["unc"][:, 4])),
            "q50_vs_exact_q50_ALL": _round_or_none(spearman_corr(pr["dh_quant"][:, 1], bayes_q[:, 1])),
            "q50_vs_realized_dh_ALL": _round_or_none(spearman_corr(pr["dh_quant"][:, 1], ds["dh_realized"])),
        }

        quant_diag = evaluate_quantile_slices(pr["dh_quant"], ds, bayes_pin_all, B_boot=B_boot)

        a7_mask = np.array([a.startswith("A7_Abstain") for a in ds["action"]])
        a7_abs_err = float(np.max(np.abs(pr["down_cost"][a7_mask][:, (0, 1, 2, 3, 4)] - ds["down_cost"][a7_mask][:, (0, 1, 2, 3, 4)]))) if np.any(a7_mask) else 0.0
        dim_mae = {d: round(float(np.mean(np.abs(pr["down_cost"][:, i] - ds["down_cost"][:, i]))), 4) for i, d in enumerate(RESOURCE_DIMS)}

        entry: dict[str, Any] = {
            "expected_nll": round(float(np.mean(nll_exp)), 6),
            "imm_expected_nll": round(float(np.mean(imm_nll)), 6),
            "realized_nll": round(float(np.mean(nll_real)), 6),
            "excess_nll_vs_eval_bayes": round(ex_pt, 6),
            "excess_nll_95_upper_ci": round(ex_hi, 6),
            "expected_brier": round(brier_exp, 6),
            "ece_fc": round(ece_fc, 6),
            "identifiable_concordance": conc,
            "spearman_v1_3": spearman_v13,
            "quantile_diagnostics": quant_diag,
            "resource_dim_mae": dim_mae,
            "a7_deterministic_max_abs_err": round(a7_abs_err, 8),
        }
        if include_legacy_v1_2_spearman:
            entry["spearman_v1_2_legacy_argsort"] = {
                "pos_entropy_shock": round(spearman_corr_v1_2_legacy(pr["unc"][:, 0], ds["unc"][:, 0]), 4),
                "p_entropy_increase": round(spearman_corr_v1_2_legacy(pr["unc"][:, 1], ds["unc"][:, 1]), 4),
                "EIG_disp": round(spearman_corr_v1_2_legacy(pr["unc"][:, 2], ds["unc"][:, 2]), 4),
                "EIG_joint_Z": round(spearman_corr_v1_2_legacy(pr["unc"][:, 3], ds["unc"][:, 3]), 4),
                "VOI_pi": round(spearman_corr_v1_2_legacy(pr["unc"][:, 4], ds["unc"][:, 4]), 4),
            }
        track_a[mname] = entry

    nll_ab1 = track_a["Ab1_StateOnly"]["expected_nll"]
    nll_f = track_a["F_SimpleActionCond"]["expected_nll"]
    nll_bayes = track_a["E_PubBayes_EvalSpec_Floor"]["expected_nll"]
    avail_ab1 = nll_ab1 - nll_bayes
    avail_f = nll_f - nll_bayes
    for mname in ("F_SimpleActionCond", "G_FlatActionMLP", "G_FactorizedPred"):
        track_a[mname]["gap_recovery_over_Ab1"] = round((nll_ab1 - track_a[mname]["expected_nll"]) / avail_ab1, 4) if avail_ab1 >= 0.050 else None
        track_a[mname]["gap_recovery_over_F"] = round((nll_f - track_a[mname]["expected_nll"]) / avail_f, 4) if avail_f >= 0.050 else None

    # One-sided paired cluster Holm-adjusted p-values for G_FactorizedPred beating Ab1, Ab2, F, G_Flat
    if "G_FactorizedPred" in nll_vecs:
        nll_g = nll_vecs["G_FactorizedPred"]
        comps = [c for c in ("Ab1_StateOnly", "Ab2_ActionOnly", "F_SimpleActionCond", "G_FlatActionMLP") if c in nll_vecs]
        raw_p = [paired_cluster_onesided_p(ds["cluster_id"], nll_vecs[c] - nll_g, B=2000, seed=710 + i) for i, c in enumerate(comps)]
        adj_p = holm_bonferroni_adjust(raw_p)
        track_a["G_Factorized_nll_holm_vs"] = {
            c: {"delta_nll": round(float(np.mean(nll_vecs[c] - nll_g)), 6), "raw_p": round(rp, 6), "holm_p": round(ap, 6)}
            for c, rp, ap in zip(comps, raw_p, adj_p)
        }

    return track_a, preds_cache


def evaluate_twin_a(pairs: list[tuple[WorldInstance, WorldInstance]], model: torch.nn.Module) -> dict[str, Any]:
    rows = []
    for w0, w1 in pairs:
        for is_def, w in ((0, w0), (1, w1)):
            pub = export_public_state_dict(initial_sim_state(w))
            feat = encode_public_features(pub, ActionChoice("A1_AcquirePositiveEvidence", "slot_primary"))
            rows.append((is_def, feat))
    Xa = np.stack([r[1] for r in rows])
    pred_a = predict_batch(model, Xa)["out_probs"][:, 0]
    diff_a = float(np.max(np.abs(pred_a[1::2] - pred_a[0::2])))
    auc_a = balanced_tie_auc(pred_a, np.array([r[0] for r in rows]))
    return {"n_pairs": len(pairs), "max_abs_diff": diff_a, "balanced_auc": round(auc_a, 6)}


def evaluate_twin_b(
    pairs: list[tuple[WorldInstance, WorldInstance]],
    model: torch.nn.Module,
    B_boot: int = 2000,
) -> dict[str, Any]:
    rows = []
    for w0, w1 in pairs:
        p0 = export_public_state_dict(initial_sim_state(w0))
        p1 = export_public_state_dict(initial_sim_state(w1))
        f0 = encode_public_features(p0, ActionChoice("A1_AcquirePositiveEvidence", "slot_primary"))
        f1 = encode_public_features(p1, ActionChoice("A1_AcquirePositiveEvidence", "slot_primary"))
        y0 = 1 if w0.latent_x.defeater_present else 0
        y1 = 1 if w1.latent_x.defeater_present else 0
        rows.append((y0, y1, f0, f1, w0.source_cluster_id))

    pred_b0 = predict_batch(model, np.stack([r[2] for r in rows]))["out_probs"][:, 0]
    pred_b1 = predict_batch(model, np.stack([r[3] for r in rows]))["out_probs"][:, 0]
    diff_vec = pred_b1 - pred_b0
    cids = [r[4] for r in rows]
    tb_pt, tb_lo, tb_hi = cluster_bootstrap_ci(cids, diff_vec, B=B_boot, seed=600, alpha_two_sided=0.10)

    lbl_b0 = np.array([r[0] for r in rows], dtype=np.int32)
    lbl_b1 = np.array([r[1] for r in rows], dtype=np.int32)
    auc_pt = balanced_tie_auc(np.concatenate([pred_b0, pred_b1]), np.concatenate([lbl_b0, lbl_b1]))
    boot_rng = np.random.default_rng(601)
    n_tb = len(rows)
    auc_boots = np.empty(B_boot, dtype=np.float64)
    for bi in range(B_boot):
        idx_c = boot_rng.integers(0, n_tb, size=n_tb)
        sc = np.concatenate([pred_b0[idx_c], pred_b1[idx_c]])
        lb = np.concatenate([lbl_b0[idx_c], lbl_b1[idx_c]])
        auc_boots[bi] = balanced_tie_auc(sc, lb)
    auc_lo = float(np.quantile(auc_boots, 0.05))
    auc_hi = float(np.quantile(auc_boots, 0.95))
    reg_counts = twin_b_regime_counts(pairs)
    return {
        "n_pairs": len(pairs),
        "regime_counts_by_defeater_half": reg_counts,
        "regime_stratified_exact_match": reg_counts["canon_defeat"] == reg_counts["perm_defeat"],
        "paired_diff_90_ci": [round(tb_pt, 6), round(tb_lo, 6), round(tb_hi, 6)],
        "balanced_auc_90_ci": [round(auc_pt, 6), round(auc_lo, 6), round(auc_hi, 6)],
        "pair_score_correlation": round(float(np.corrcoef(pred_b0, pred_b1)[0, 1]), 6),
    }


def evaluate_track_b_policy(worlds: list[WorldInstance], selector_fn) -> dict[str, Any]:
    fc_flags = []
    vc_flags = []
    abst_flags = []
    utilities = []
    costs = []
    by_regime: dict[str, list[tuple[int, int, float]]] = {}
    cids = []

    for w in worlds:
        outcome, res, _ = rollout_closed_loop_episode(w, selector_fn)
        fc = 1 if outcome == "OUTCOME_1_FALSE_CLOSURE" else 0
        vc = 1 if outcome == "OUTCOME_2_VALID_COMPLETION" else 0
        abst = 1 if outcome in ("OUTCOME_3_EXPLICIT_ABSTENTION", "OUTCOME_4_VERIFICATION_UNAVAILABLE") else 0
        u = episode_utility(outcome, res)
        c_norm = normalized_total_cost(res)
        fc_flags.append(fc)
        vc_flags.append(vc)
        abst_flags.append(abst)
        utilities.append(u)
        costs.append(c_norm)
        cids.append(w.source_cluster_id)
        by_regime.setdefault(w.regime_tag, []).append((fc, vc, u))

    n = len(worlds)
    fc_k = sum(fc_flags)
    vc_k = sum(vc_flags)
    fc_lo, fc_hi = wilson_ci_95(fc_k, n)
    vc_lo, vc_hi = wilson_ci_95(vc_k, n)
    reg_summary = {
        r: {
            "n": len(items),
            "fc_rate": round(sum(x[0] for x in items) / len(items), 4),
            "vc_rate": round(sum(x[1] for x in items) / len(items), 4),
            "mean_utility": round(sum(x[2] for x in items) / len(items), 4),
        }
        for r, items in sorted(by_regime.items())
    }
    return {
        "n_clusters": n,
        "fc_count": fc_k,
        "fc_rate": round(fc_k / n, 6),
        "fc_wilson95": [round(fc_lo, 6), round(fc_hi, 6)],
        "vc_count": vc_k,
        "vc_rate": round(vc_k / n, 6),
        "vc_wilson95": [round(vc_lo, 6), round(vc_hi, 6)],
        "abstain_rate": round(sum(abst_flags) / n, 6),
        "mean_utility": round(float(np.mean(utilities)), 6),
        "mean_norm_cost": round(float(np.mean(costs)), 6),
        "by_regime": reg_summary,
        "cluster_ids": cids,
        "fc_vec": fc_flags,
        "vc_vec": vc_flags,
        "util_vec": utilities,
    }


def evaluate_track_b_suite(worlds: list[WorldInstance], models: dict[str, torch.nn.Module]) -> dict[str, Any]:
    g_fact = models["G_FactorizedPred"]
    arms = {
        "A_FixedStatic": evaluate_track_b_policy(worlds, lambda w, s, r: policy_A_fixed_static(s)),
        "B_RandomLegal": evaluate_track_b_policy(worlds, lambda w, s, r: policy_B_random_legal(s, r)),
        "C_ObligationDriven": evaluate_track_b_policy(worlds, lambda w, s, r: policy_C_obligation_driven(s)),
        "D1_ObsSafeStatic": evaluate_track_b_policy(worlds, lambda w, s, r: policy_D1_obs_safe_static(s)),
        "D2_AdaptiveHeuristic": evaluate_track_b_policy(worlds, lambda w, s, r: policy_D2_adaptive_heuristic(s)),
        "E_PubBayes_TrainSpec": evaluate_track_b_policy(worlds, build_pubbayes_selector(TRAIN_SPEC_PROFILE)),
        "E_PubBayes_EvalSpec": evaluate_track_b_policy(worlds, build_pubbayes_selector(None)),
        "Ab5_Lookahead_F_Simple": evaluate_track_b_policy(worlds, lambda w, s, r, pl=LookaheadRiskPlanner(models["F_SimpleActionCond"]): pl.choose_action(s)),
        "Ab5_Lookahead_G_Flat": evaluate_track_b_policy(worlds, lambda w, s, r, pl=LookaheadRiskPlanner(models["G_FlatActionMLP"]): pl.choose_action(s)),
        "G_Factorized_ClosedLoop": evaluate_track_b_policy(worlds, lambda w, s, r, pl=LookaheadRiskPlanner(g_fact): pl.choose_action(s)),
        "O_PrivOracle_Ceiling": evaluate_track_b_policy(worlds, lambda w, s, r: priv_oracle_best_action(w.latent_x, s)),
    }

    # Exact paired contrasts of G_Factorized_ClosedLoop vs D1, D2, E_PubBayes_TrainSpec
    g_res = arms["G_Factorized_ClosedLoop"]
    g_fc = np.array(g_res["fc_vec"], dtype=np.int32)
    g_vc = np.array(g_res["vc_vec"], dtype=np.int32)
    g_u = np.array(g_res["util_vec"], dtype=np.float64)
    cids = g_res["cluster_ids"]

    paired_contrasts: dict[str, Any] = {}
    fc_comp_names = ["D1_ObsSafeStatic", "D2_AdaptiveHeuristic"]
    fc_raw_p: list[float] = []
    for cname in fc_comp_names:
        cr = arms[cname]
        c_fc = np.array(cr["fc_vec"], dtype=np.int32)
        n10 = int(np.sum((c_fc == 1) & (g_fc == 0)))
        n01 = int(np.sum((c_fc == 0) & (g_fc == 1)))
        fc_raw_p.append(exact_mcnemar_one_sided_p(n10, n01))
    fc_holm_p = holm_bonferroni_adjust(fc_raw_p)

    for idx, cname in enumerate(("D1_ObsSafeStatic", "D2_AdaptiveHeuristic", "E_PubBayes_TrainSpec", "Ab5_Lookahead_F_Simple", "Ab5_Lookahead_G_Flat")):
        cr = arms[cname]
        c_fc = np.array(cr["fc_vec"], dtype=np.int32)
        c_u = np.array(cr["util_vec"], dtype=np.float64)
        diff_u = g_u - c_u
        du_pt, du_lo, du_hi = cluster_bootstrap_ci(cids, diff_u, B=2000, seed=730 + idx, alpha_two_sided=0.05)
        du_p = paired_cluster_onesided_p(cids, diff_u, null_margin=0.0, B=5000, seed=750 + idx)
        n10 = int(np.sum((c_fc == 1) & (g_fc == 0)))
        n01 = int(np.sum((c_fc == 0) & (g_fc == 1)))
        mc_p = exact_mcnemar_one_sided_p(n10, n01)
        paired_contrasts[cname] = {
            "delta_fc": round(g_res["fc_rate"] - cr["fc_rate"], 6),
            "fc_mcnemar_n10_comp1_cand0": n10,
            "fc_mcnemar_n01_comp0_cand1": n01,
            "fc_mcnemar_onesided_p": round(mc_p, 8),
            "fc_mcnemar_holm_p": round(fc_holm_p[idx], 8) if cname in fc_comp_names else round(mc_p, 8),
            "delta_vc": round(g_res["vc_rate"] - cr["vc_rate"], 6),
            "delta_utility": round(du_pt, 6),
            "delta_utility_95_ci": [round(du_lo, 6), round(du_hi, 6)],
            "delta_utility_onesided_p": round(du_p, 6),
        }

    # Summarize without bulky per-episode vectors
    summary = {
        k: {kk: vv for kk, vv in v.items() if kk not in ("fc_vec", "vc_vec", "util_vec", "cluster_ids")}
        for k, v in arms.items()
    }
    return {"arms": summary, "paired_contrasts_vs_G_Factorized": paired_contrasts}


def load_committed_models(weights_dir: pathlib.Path, hidden_dim: int = 128, depth: int = 2) -> dict[str, torch.nn.Module]:
    set_deterministic_cpu(42)
    builders = {
        "F_SimpleActionCond": lambda: ConvexLinearActionCond(),
        "G_FlatActionMLP": lambda: FlatActionMLP(hidden_dim=hidden_dim, depth=depth, dropout=0.05),
        "G_FactorizedPred": lambda: FactorizedPred(hidden_dim=hidden_dim, depth=depth, dropout=0.05),
        "Ab1_StateOnly": lambda: FactorizedPred(hidden_dim=64, depth=2, dropout=0.05),
        "Ab2_ActionOnly": lambda: FactorizedPred(hidden_dim=64, depth=2, dropout=0.05),
        "Ab3_Markov_S_Only": lambda: FactorizedPred(hidden_dim=hidden_dim, depth=depth, dropout=0.05),
        "Ab4_UnsignedEntropyOnly": lambda: FactorizedPred(hidden_dim=hidden_dim, depth=depth, dropout=0.05),
    }
    loaded: dict[str, torch.nn.Module] = {}
    for name, fn in builders.items():
        w_path = weights_dir / f"{name}.pt"
        mdl = fn()
        mdl.load_state_dict(torch.load(w_path, map_location="cpu", weights_only=True))
        mdl.eval()
        loaded[name] = mdl
    return loaded


def verify_manifest_hashes(manifest_path: pathlib.Path, root_dir: pathlib.Path) -> dict[str, Any]:
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    checked = 0
    mismatches = []
    for entry in manifest.get("committed_files", []):
        fp = root_dir / entry["path"]
        if not fp.exists():
            mismatches.append({"path": entry["path"], "reason": "missing"})
            continue
        actual = hashlib.sha256(fp.read_bytes()).hexdigest()
        if actual != entry["sha256"]:
            mismatches.append({"path": entry["path"], "expected": entry["sha256"], "actual": actual})
        checked += 1
    assert not mismatches, f"Manifest hash verification failed: {mismatches}"
    return {"manifest_verified": True, "files_checked": checked}


def _check_constitutional_and_firewall(worlds: list[WorldInstance]) -> dict[str, Any]:
    firewall_blocked = False
    try:
        encode_public_features({"operational_state_S_t": {"oracle_secret": 1}}, ActionChoice("A1_AcquirePositiveEvidence", "slot_primary"))
    except FirewallViolationError:
        firewall_blocked = True

    illegal_unavailable_attempts = 0
    state45_attempts = 0
    for w in worlds[: min(64, len(worlds))]:
        st = initial_sim_state(w)
        legal, _, excluded = legal_actions_and_admissibility(st)
        if st.channel_status == "unavailable":
            if any(a.action_id == "A8_SubmitOperationalDisposition" for a in legal):
                illegal_unavailable_attempts += 1
            if "A8_SubmitOperationalDisposition" not in excluded:
                illegal_unavailable_attempts += 1
    return {
        "firewall_blocks_forbidden_keys": firewall_blocked,
        "illegal_unavailable_closures": illegal_unavailable_attempts,
        "state4_5_attempts": state45_attempts,
    }


def run_qualification(
    mode: str,
    weights_dir: pathlib.Path,
    splits_dir: pathlib.Path | None = None,
    confirm_owner_terminal_go: bool = False,
    manifest_path: pathlib.Path | None = None,
    B_boot: int = 1000,
    dryrun_max_clusters: int | None = None,
) -> dict[str, Any]:
    """Run full BANK-06 qualification suite (`dev_dry_run` OR authorized `terminal`)."""
    t0 = time.perf_counter()
    if mode == "terminal":
        if not confirm_owner_terminal_go:
            raise PermissionError("TERMINAL_EXECUTION_NOT_AUTHORIZED: --confirm-owner-terminal-go is required.")
        if splits_dir is None:
            raise ValueError("--splits-dir is required for terminal mode.")
    elif mode != "dev_dry_run":
        raise ValueError(f"Unsupported mode: {mode}")

    root_dir = pathlib.Path(__file__).resolve().parent.parent
    manifest_check = verify_manifest_hashes(manifest_path, root_dir) if manifest_path is not None else {"manifest_verified": False}
    models = load_committed_models(weights_dir)
    g_fact = models["G_FactorizedPred"]

    if mode == "terminal":
        assert splits_dir is not None
        p1 = load_worlds_jsonl(splits_dir / "P1_PARAM.jsonl")
        p2a = load_worlds_jsonl(splits_dir / "P2a_PURE_REPR.jsonl")
        p2b = load_worlds_jsonl(splits_dir / "P2b_PRES_SHIFT.jsonl")
        p3a = load_worlds_jsonl(splits_dir / "P3a_COMP.jsonl")
        p3b = load_worlds_jsonl(splits_dir / "P3b_MECH_NOVELTY.jsonl")
        p4 = load_worlds_jsonl(splits_dir / "P4_SHIFT.jsonl")
        twin_a = load_pairs_jsonl(splits_dir / "TWIN_A_TERMINAL.jsonl")
        twin_b = load_pairs_jsonl(splits_dir / "TWIN_B_TERMINAL.jsonl")
        combined_p1_p3a = p1 + p3a
        terminal_opened = True
    else:
        n_dev = dryrun_max_clusters if dryrun_max_clusters is not None else 256
        dev = generate_authorized_split("DEV", n_dev)
        p1 = dev
        p2a = [apply_p2a_surface_transform(w, w.spec_profile) for w in dev]
        p2b = [apply_p2b_presentation_shift(w, EVAL_SPEC_PROFILES["P2b_PRES_SHIFT"]) for w in dev]
        p3a = dev
        p3b = dev[: min(64, n_dev)]
        p4 = [apply_p2b_presentation_shift(w, EVAL_SPEC_PROFILES["P2b_PRES_SHIFT"]) for w in dev[: min(64, n_dev)]]
        twin_a = generate_twin_a_pairs("DEV_TWIN_A", n_dev)
        twin_b = generate_twin_b_pairs("DEV_TWIN_B", n_dev if n_dev % 2 == 0 else n_dev - 1)
        combined_p1_p3a = dev
        terminal_opened = False

    p1_seed = 202 if not terminal_opened else 1201
    ds_p1 = build_counterfactual_dataset(p1, seed=p1_seed)
    ds_p2a = build_counterfactual_dataset(p2a, seed=p1_seed)  # Paired CRN seed so P2a & P1 rows align 1-to-1
    ds_p3a = ds_p1 if not terminal_opened else build_counterfactual_dataset(p3a, seed=1204)
    ds_p3b = build_counterfactual_dataset(p3b, seed=205 if not terminal_opened else 1205)
    ds_p4 = build_counterfactual_dataset(p4, seed=206 if not terminal_opened else 1206)

    ta_p1, preds_p1 = evaluate_track_a_partition(ds_p1, models, B_boot=B_boot)
    ta_p3a, _ = (ta_p1, preds_p1) if not terminal_opened else evaluate_track_a_partition(ds_p3a, models, B_boot=B_boot)
    ta_p3b, preds_p3b = evaluate_track_a_partition(ds_p3b, models, B_boot=B_boot)
    ta_p4, preds_p4 = evaluate_track_a_partition(ds_p4, models, B_boot=B_boot)

    # Stage-2 causal intervention on P1 (or DEV)
    bayes_mu_p1 = ds_p1["mu_Y"]
    stage2_interventions = {}
    for imode in ("none", "zero", "permute", "oracle_swap"):
        prm = predict_batch(g_fact, ds_p1["X"], transition_intervention=imode, oracle_imm_prob=ds_p1["imm_cat"])
        nll_m = float(np.mean(multiclass_nll(prm["out_probs"], bayes_mu_p1)))
        stage2_interventions[imode] = {
            "expected_nll": round(nll_m, 6),
            "delta_nll_vs_none": round(nll_m - ta_p1["G_FactorizedPred"]["expected_nll"], 6),
        }

    # P2a invariance check (identical shapes matched to P1)
    p2a_surf_changed = all(w1.public_cues.alias_surface_tokens != w2.public_cues.alias_surface_tokens for w1, w2 in zip(p1, p2a))
    pr_p2a = predict_batch(g_fact, ds_p2a["X"])
    pr_p1_g = preds_p1["G_FactorizedPred"]
    nll_p1_row = multiclass_nll(pr_p1_g["out_probs"], ds_p1["mu_Y"])
    nll_p2a_row = multiclass_nll(pr_p2a["out_probs"], ds_p2a["mu_Y"])
    p2a_diag = {
        "alias_surface_changed_all": p2a_surf_changed,
        "mean_abs_nll_diff": round(float(np.mean(np.abs(nll_p2a_row - nll_p1_row))), 6),
        "mean_abs_fc_prob_diff": round(float(np.mean(np.abs(pr_p2a["out_probs"][:, 0] - pr_p1_g["out_probs"][:, 0]))), 6),
    }

    # P2b presentation shift sensitivity check:
    # (1) Primary registered risk-shift probe on A1_AcquirePositiveEvidence under pi1_greedy_obligation
    # (2) Secondary OOD scan-token extrapolation diagnostic on A2_SearchPotentialDefeaters under pi3_pubbayes_threshold
    a1_s0_f1, a1_s0_f2, b_delta_fc_a1 = [], [], []
    a2_s0_f1, a2_s0_f2, b_delta_cost_a2 = [], [], []
    act_a1 = ActionChoice("A1_AcquirePositiveEvidence", "slot_primary")
    act_a2 = ActionChoice("A2_SearchPotentialDefeaters", "tail_and_tables")
    for w1, w2 in zip(p1, p2b):
        s1, s2 = initial_sim_state(w1), initial_sim_state(w2)
        b1 = compute_belief_from_history(w1.public_cues, [], w1.spec_profile, s1)
        b2 = compute_belief_from_history(w2.public_cues, [], w2.spec_profile, s2)
        t1_a1 = exact_counterfactual_targets(b1, s1, act_a1, FROZEN_CONTINUATION_POLICIES[0][1], 3, w1.spec_profile)
        t2_a1 = exact_counterfactual_targets(b2, s2, act_a1, FROZEN_CONTINUATION_POLICIES[0][1], 3, w2.spec_profile)
        t1_a2 = exact_counterfactual_targets(b1, s1, act_a2, FROZEN_CONTINUATION_POLICIES[2][1], 3, w1.spec_profile)
        t2_a2 = exact_counterfactual_targets(b2, s2, act_a2, FROZEN_CONTINUATION_POLICIES[2][1], 3, w2.spec_profile)
        pub1, pub2 = export_public_state_dict(s1), export_public_state_dict(s2)
        a1_s0_f1.append(encode_public_features(pub1, act_a1, policy_idx=0, horizon_H=3))
        a1_s0_f2.append(encode_public_features(pub2, act_a1, policy_idx=0, horizon_H=3))
        a2_s0_f1.append(encode_public_features(pub1, act_a2, policy_idx=2, horizon_H=3))
        a2_s0_f2.append(encode_public_features(pub2, act_a2, policy_idx=2, horizon_H=3))
        b_delta_fc_a1.append(t2_a1["mu_Y"][0] - t1_a1["mu_Y"][0])
        b_delta_cost_a2.append(t2_a2["down_cost"]["scan_tokens"] - t1_a2["down_cost"]["scan_tokens"])

    m_a1_1 = predict_batch(g_fact, np.stack(a1_s0_f1))
    m_a1_2 = predict_batch(g_fact, np.stack(a1_s0_f2))
    pred_delta_fc_a1 = m_a1_2["out_probs"][:, 0] - m_a1_1["out_probs"][:, 0]

    m_a2_1 = predict_batch(g_fact, np.stack(a2_s0_f1))
    m_a2_2 = predict_batch(g_fact, np.stack(a2_s0_f2))
    pred_delta_cost_a2 = m_a2_2["down_cost"][:, 2] - m_a2_1["down_cost"][:, 2]

    p2b_diag = {
        "n_pairs": len(p1),
        "corr_pred_vs_bayes_fc_risk_shift_A1_pi1": _round_or_none(spearman_corr(pred_delta_fc_a1, np.array(b_delta_fc_a1))),
        "mean_pred_fc_risk_increase_A1_pi1": round(float(np.mean(pred_delta_fc_a1)), 6),
        "mean_bayes_fc_risk_increase_A1_pi1": round(float(np.mean(b_delta_fc_a1)), 6),
        "corr_pred_vs_bayes_scan_cost_shift_A2_pi3": _round_or_none(spearman_corr(pred_delta_cost_a2, np.array(b_delta_cost_a2))),
        "mean_pred_scan_cost_increase_A2_pi3": round(float(np.mean(pred_delta_cost_a2)), 2),
        "mean_bayes_scan_cost_increase_A2_pi3": round(float(np.mean(b_delta_cost_a2)), 2),
    }

    # Twin-A & Twin-B checks
    twin_a_diag = evaluate_twin_a(twin_a, g_fact)
    twin_b_diag = evaluate_twin_b(twin_b, g_fact, B_boot=B_boot)

    # Track B Closed-Loop on combined P1+P3a AND P4_SHIFT
    tb_p1_p3a = evaluate_track_b_suite(combined_p1_p3a, models)
    tb_p4 = evaluate_track_b_suite(p4, models)

    # Deterministic bit-replay check
    pr_replay = predict_batch(g_fact, ds_p1["X"][:128])
    replay_abs_diff = float(np.max(np.abs(pr_replay["out_probs"] - pr_p1_g["out_probs"][:128])))
    r_out1, _, _ = rollout_closed_loop_episode(p1[0], lambda w, s, r, pl=LookaheadRiskPlanner(g_fact): pl.choose_action(s))
    r_out2, _, _ = rollout_closed_loop_episode(p1[0], lambda w, s, r, pl=LookaheadRiskPlanner(g_fact): pl.choose_action(s))

    return {
        "schema": "bank06.qualification_results.v1.3",
        "mode": mode,
        "dry_run_mode": not terminal_opened,
        "terminal_splits_opened": terminal_opened,
        "manifest_verification": manifest_check,
        "constitutional_and_firewall": _check_constitutional_and_firewall(p1),
        "deterministic_replay": {
            "predict_max_abs_diff": replay_abs_diff,
            "episode_replay_exact": (r_out1 == r_out2),
        },
        "track_A": {
            "P1_PARAM": ta_p1,
            "P3a_COMP": ta_p3a,
            "P3b_MECH_NOVELTY": ta_p3b,
            "P4_SHIFT": ta_p4,
        },
        "stage2_causal_interventions_P1": stage2_interventions,
        "p2a_invariance": p2a_diag,
        "p2b_shift_sensitivity": p2b_diag,
        "twin_checks": {
            "twin_A": twin_a_diag,
            "twin_B": twin_b_diag,
        },
        "track_B_combined_P1_P3a": tb_p1_p3a,
        "track_B_P4_SHIFT": tb_p4,
        "wall_time_sec": round(time.perf_counter() - t0, 3),
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="BANK-06 v1.3 Qualification Orchestrator")
    parser.add_argument("--mode", choices=["dev_dry_run", "terminal"], default="dev_dry_run")
    parser.add_argument("--confirm-owner-terminal-go", action="store_true")
    parser.add_argument("--splits-dir", type=pathlib.Path, default=None)
    parser.add_argument(
        "--weights-dir",
        type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parent / "committed_weights",
    )
    parser.add_argument("--verify-manifest", type=pathlib.Path, default=None)
    parser.add_argument("--out-json", type=pathlib.Path, required=True)
    parser.add_argument("--bootstrap-B", type=int, default=1000)
    args = parser.parse_args(argv)

    if args.mode == "terminal" and not args.confirm_owner_terminal_go:
        print("TERMINAL_EXECUTION_NOT_AUTHORIZED: --confirm-owner-terminal-go required.", file=sys.stderr)
        return 2

    res = run_qualification(
        mode=args.mode,
        weights_dir=args.weights_dir,
        splits_dir=args.splits_dir,
        confirm_owner_terminal_go=args.confirm_owner_terminal_go,
        manifest_path=args.verify_manifest,
        B_boot=args.bootstrap_B,
    )
    args.out_json.parent.mkdir(parents=True, exist_ok=True)
    args.out_json.write_text(json.dumps(res, indent=2) + "\n", encoding="utf-8")
    print("QUALIFICATION_RUN_COMPLETE:", args.out_json)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
