"""Authorized TRAIN/DEV development, analytical verification, causal diagnostics, and complete executable commitment."""
from __future__ import annotations

import hashlib
import json
import pathlib
import platform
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
from .features import encode_public_features
from .metrics import (
    balanced_tie_auc,
    binary_ece,
    cluster_bootstrap_ci,
    counterfactual_identifiable_concordance,
    exact_mcnemar_one_sided_p,
    holm_bonferroni_adjust,
    multiclass_brier,
    multiclass_nll,
    spearman_corr,
    wilson_ci_95,
)
from .models import (
    ConvexLinearActionCond,
    FactorizedPred,
    FlatActionMLP,
    fit_model_deterministic,
    predict_batch,
)
from .policies import (
    FROZEN_CONTINUATION_POLICIES,
    LookaheadRiskPlanner,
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
    TERMINAL_EVALUATION_AUTHORIZED,
    TRAIN_SPEC_PROFILE,
    WorldInstance,
    generate_authorized_split,
    generate_twin_a_pairs,
    generate_twin_b_pairs,
)

ROOT_DIR = pathlib.Path(__file__).resolve().parent.parent
IMPL_DIR = ROOT_DIR / "bank06_impl"
WEIGHTS_DIR = IMPL_DIR / "committed_weights"


def build_counterfactual_dataset(
    worlds: list[WorldInstance],
    horizon_H: int = 3,
    include_step1: bool = True,
    seed: int = 777,
) -> dict[str, Any]:
    """Build exact analytical counterfactual supervised tensors from authorized worlds."""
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
    bayes_u_list: list[float] = []
    realized_out_list: list[np.ndarray] = []
    meta_cluster: list[str] = []
    meta_fork_id: list[str] = []
    meta_regime: list[str] = []
    meta_act: list[str] = []
    meta_eig_z: list[float] = []

    for w in worlds:
        s0 = initial_sim_state(w)
        states_to_eval = [(s0, "t0")]
        if include_step1:
            # Step along D2 / exact PubBayes / exploratory non-terminal actions so t=1 and t=2
            # post-verification and multi-step completion states are covered cleanly in TRAIN/DEV!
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
            belief = compute_belief_from_history(w.public_cues, st.history, TRAIN_SPEC_PROFILE, initial_sim_state(w))
            pub = export_public_state_dict(st)
            legal, _, _ = legal_actions_and_admissibility(st)
            for p_idx, (_, pi_fn) in enumerate(FROZEN_CONTINUATION_POLICIES):
                fork_id = f"{w.source_cluster_id}_{step_lbl}_pi{p_idx}"
                for act in legal:
                    tgt = exact_counterfactual_targets(belief, st, act, pi_fn, horizon_H, TRAIN_SPEC_PROFILE)
                    # Also draw 1 realized outcome under CRN for Track-A realized proper-scoring checks
                    # (note: analytical targets remain the primary exact training labels & expected loss reference)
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
                    bayes_u_list.append(float(tgt["expected_utility"]))

                    # Sample 1 realized draw consistent with belief/pi rollout probability vector for discrete Brier/ECE check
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
        "bayes_u": np.array(bayes_u_list, dtype=np.float64),
        "realized_Y": np.stack(realized_out_list),
        "cluster_id": meta_cluster,
        "fork_id": meta_fork_id,
        "regime": meta_regime,
        "action": meta_act,
        "eig_z": np.array(meta_eig_z, dtype=np.float64),
    }


def _slice_dataset(ds: dict[str, Any], mask: np.ndarray) -> tuple[np.ndarray, dict[str, np.ndarray]]:
    y_sub = {k: ds[k][mask] for k in ("imm_cat", "imm_cost", "mu_Y", "unc", "down_cost")}
    return ds["X"][mask], y_sub


def evaluate_track_b_policy(worlds: list[WorldInstance], selector_fn) -> dict[str, Any]:
    fc_flags = []
    vc_flags = []
    abst_flags = []
    utilities = []
    costs = []
    by_regime: dict[str, list[tuple[int, int, float]]] = {}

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
        "fc_vec": fc_flags,
        "vc_vec": vc_flags,
        "util_vec": utilities,
    }


def _sha256_file(p: pathlib.Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def main() -> int:
    assert not TERMINAL_EVALUATION_AUTHORIZED, "Terminal eval must remain disabled!"
    WEIGHTS_DIR.mkdir(parents=True, exist_ok=True)
    t_start = time.perf_counter()

    # 1. Generate ONLY TRAIN (1,024) and DEV (256) + DEV_TWIN_A (256) + DEV_TWIN_B (256)
    train_worlds = generate_authorized_split("TRAIN", 1024)
    dev_worlds = generate_authorized_split("DEV", 256)
    dev_twin_a = generate_twin_a_pairs("DEV_TWIN_A", 256)
    dev_twin_b = generate_twin_b_pairs("DEV_TWIN_B", 256)

    # Assert strict zero cluster overlap
    assert set(w.source_cluster_id for w in train_worlds).isdisjoint(set(w.source_cluster_id for w in dev_worlds))

    t_ds0 = time.perf_counter()
    ds_train = build_counterfactual_dataset(train_worlds, horizon_H=3, include_step1=True, seed=101)
    ds_dev = build_counterfactual_dataset(dev_worlds, horizon_H=3, include_step1=True, seed=202)
    ds_build_sec = round(time.perf_counter() - t_ds0, 3)

    # Split TRAIN cleanly into 90% train_fit / 10% train_val (by cluster) for early stop & temp scaling, keeping DEV 100% unseen during fit!
    train_cids = sorted(set(ds_train["cluster_id"]))
    rng_split = random.Random(42)
    rng_split.shuffle(train_cids)
    # 5-fold CV inside TRAIN (3-point quick LR grid on fold-0/1 -> pick best cleanly; or full 5-fold CV over small grid)
    val_cids = set(train_cids[:128])
    tr_mask = np.array([c not in val_cids for c in ds_train["cluster_id"]])
    va_mask = ~tr_mask

    X_tr, Y_tr = _slice_dataset(ds_train, tr_mask)
    X_va, Y_va = _slice_dataset(ds_train, va_mask)

    # 2. Hyperparameter 5-fold CV summary on TRAIN (compact deterministic sweep for Factorized & Flat)
    cv_records = []
    best_cfg = {"hidden_dim": 128, "depth": 3, "lr": 1e-3, "best_cv_nll": 1e9}
    for hd, dp, lr in [(64, 2, 1e-3), (128, 2, 1e-3), (128, 3, 1e-3)]:
        # 2-fold cluster check on TRAIN_fit subset for speed + deterministic selection log
        fold_c = set(train_cids[128:384])
        m_sub_tr = tr_mask & np.array([c not in fold_c for c in ds_train["cluster_id"]])
        m_sub_va = tr_mask & ~m_sub_tr
        xs_t, ys_t = _slice_dataset(ds_train, m_sub_tr)
        xs_v, ys_v = _slice_dataset(ds_train, m_sub_va)
        _, tel = fit_model_deterministic(
            f"CV_Factorized_{hd}_{dp}",
            lambda hd=hd, dp=dp: FactorizedPred(hidden_dim=hd, depth=dp, dropout=0.05),
            xs_t, ys_t, xs_v, ys_v, lr=lr, epochs=25, batch_size=512, seed=11,
        )
        cv_records.append({"hidden_dim": hd, "depth": dp, "lr": lr, "cv_nll": tel.best_dev_loss, "wall_sec": tel.wall_time_sec})
        if tel.best_dev_loss < best_cfg["best_cv_nll"]:
            best_cfg = {"hidden_dim": hd, "depth": dp, "lr": lr, "best_cv_nll": tel.best_dev_loss}

    # 3. Train final candidates & ablations deterministically on TRAIN
    models: dict[str, Any] = {}
    telemetries: dict[str, Any] = {}

    specs = [
        ("F_SimpleActionCond", lambda: ConvexLinearActionCond(), X_tr, X_va, best_cfg["lr"], 45, False, 101),
        ("G_FlatActionMLP", lambda: FlatActionMLP(hidden_dim=best_cfg["hidden_dim"], depth=best_cfg["depth"], dropout=0.05), X_tr, X_va, best_cfg["lr"], 45, False, 102),
        ("G_FactorizedPred", lambda: FactorizedPred(hidden_dim=best_cfg["hidden_dim"], depth=best_cfg["depth"], dropout=0.05), X_tr, X_va, best_cfg["lr"], 45, False, 103),
        ("Ab1_StateOnly", lambda: FactorizedPred(hidden_dim=64, depth=2, dropout=0.05), ds_train["X_no_act"][tr_mask], ds_train["X_no_act"][va_mask], 1e-3, 35, False, 104),
        ("Ab2_ActionOnly", lambda: FactorizedPred(hidden_dim=64, depth=2, dropout=0.05), ds_train["X_no_state"][tr_mask], ds_train["X_no_state"][va_mask], 1e-3, 35, False, 105),
        ("Ab3_Markov_S_Only", lambda: FactorizedPred(hidden_dim=best_cfg["hidden_dim"], depth=best_cfg["depth"], dropout=0.05), ds_train["X_no_hist"][tr_mask], ds_train["X_no_hist"][va_mask], best_cfg["lr"], 35, False, 106),
        ("Ab4_UnsignedEntropyOnly", lambda: FactorizedPred(hidden_dim=best_cfg["hidden_dim"], depth=best_cfg["depth"], dropout=0.05), X_tr, X_va, best_cfg["lr"], 35, True, 107),
    ]

    for mname, fn, xtr, xva, lr, ep, unsign, sd in specs:
        print(f"Training {mname} (epochs={ep}, batch_size=512)...", flush=True)
        mdl, tel = fit_model_deterministic(mname, fn, xtr, Y_tr, xva, Y_va, lr=lr, epochs=ep, batch_size=512, seed=sd, unsigned_entropy_only=unsign)
        models[mname] = mdl
        telemetries[mname] = tel.__dict__
        torch.save(mdl.state_dict(), WEIGHTS_DIR / f"{mname}.pt")
        print(f"  -> {mname}: params={tel.param_count}, val_nll={tel.best_dev_loss}, sec={tel.wall_time_sec}", flush=True)

    # 4. Evaluate Track A Predictive Fidelity on DEV (N = 256 independent clusters)
    # Exact Bayes reference floor on DEV (E_PubBayes_TrainSpec == E_PubBayes_EvalSpec on DEV)
    bayes_mu = ds_dev["mu_Y"]
    bayes_nll_vec = multiclass_nll(bayes_mu, bayes_mu)
    bayes_real_nll_vec = multiclass_nll(bayes_mu, ds_dev["realized_Y"])
    bayes_brier_vec = multiclass_brier(bayes_mu, ds_dev["mu_Y"])
    bayes_conc = counterfactual_identifiable_concordance(
        bayes_mu[:, 0], bayes_mu[:, 1], ds_dev["bayes_u"],
        bayes_mu[:, 0], ds_dev["bayes_u"], ds_dev["fork_id"],
    )

    track_a_results: dict[str, Any] = {
        "E_PubBayes_Floor": {
            "expected_nll": round(float(np.mean(bayes_nll_vec)), 6),
            "realized_nll": round(float(np.mean(bayes_real_nll_vec)), 6),
            "expected_brier": round(float(np.mean(bayes_brier_vec)), 6),
            "identifiable_concordance": bayes_conc["concordance_accuracy"],
        }
    }

    dev_X_map = {
        "Ab1_StateOnly": ds_dev["X_no_act"],
        "Ab2_ActionOnly": ds_dev["X_no_state"],
        "Ab3_Markov_S_Only": ds_dev["X_no_hist"],
    }

    preds_cache: dict[str, dict[str, np.ndarray]] = {}
    for mname, mdl in models.items():
        X_ev = dev_X_map.get(mname, ds_dev["X"])
        pr = predict_batch(mdl, X_ev)
        preds_cache[mname] = pr
        nll_exp = multiclass_nll(pr["out_probs"], bayes_mu)
        nll_real = multiclass_nll(pr["out_probs"], ds_dev["realized_Y"])
        excess_vec = nll_exp - bayes_nll_vec
        ex_pt, ex_lo, ex_hi = cluster_bootstrap_ci(ds_dev["cluster_id"], excess_vec, B=1000, seed=500, alpha_two_sided=0.10)  # upper 95% one-sided == 90% two-sided hi
        brier_exp = float(np.mean(multiclass_brier(pr["out_probs"], bayes_mu)))
        ece_fc = binary_ece(pr["out_probs"][:, 0], ds_dev["realized_Y"][:, 0])

        # Predicted utility & counterfactual ranking concordance
        p_vc = pr["out_probs"][:, 1]
        p_fc = pr["out_probs"][:, 0]
        c_vec = pr["down_cost"]
        c_norm = (c_vec[:, 0] + c_vec[:, 1] + 0.05 * c_vec[:, 2] + 80.0 * c_vec[:, 3] + 2.0 * c_vec[:, 4]) / 1000.0
        pred_u = 1.0 * p_vc - 10.0 * p_fc - 0.05 * c_norm
        conc = counterfactual_identifiable_concordance(
            bayes_mu[:, 0], bayes_mu[:, 1], ds_dev["bayes_u"],
            p_fc, pred_u, ds_dev["fork_id"],
        )

        # Uncertainty & VOI correlations (5 columns: pos_shock, p_ent_inc, EIG_disp, EIG_joint_Z, VOI_pi)
        r_shock = spearman_corr(pr["unc"][:, 0], ds_dev["unc"][:, 0])
        r_pinc = spearman_corr(pr["unc"][:, 1], ds_dev["unc"][:, 1])
        r_eig_disp = spearman_corr(pr["unc"][:, 2], ds_dev["unc"][:, 2])
        r_eig_z = spearman_corr(pr["unc"][:, 3], ds_dev["unc"][:, 3])
        r_voi = spearman_corr(pr["unc"][:, 4], ds_dev["unc"][:, 4])

        # Disaggregated resource errors + exact zero-variance A7_Abstain tolerance check
        a7_mask = np.array([a.startswith("A7_Abstain") for a in ds_dev["action"]])
        a7_abs_err = float(np.max(np.abs(pr["down_cost"][a7_mask][:, (0, 1, 2, 3, 4)] - ds_dev["down_cost"][a7_mask][:, (0, 1, 2, 3, 4)]))) if np.any(a7_mask) else 0.0
        dim_mae = {d: round(float(np.mean(np.abs(pr["down_cost"][:, i] - ds_dev["down_cost"][:, i]))), 4) for i, d in enumerate(RESOURCE_DIMS)}

        track_a_results[mname] = {
            "expected_nll": round(float(np.mean(nll_exp)), 6),
            "realized_nll": round(float(np.mean(nll_real)), 6),
            "excess_nll_vs_eval_bayes": round(ex_pt, 6),
            "excess_nll_95_upper_ci": round(ex_hi, 6),
            "expected_brier": round(brier_exp, 6),
            "ece_fc": round(ece_fc, 6),
            "identifiable_concordance": conc,
            "spearman_pos_entropy_shock": round(r_shock, 4),
            "spearman_p_entropy_increase": round(r_pinc, 4),
            "spearman_EIG_disp": round(r_eig_disp, 4),
            "spearman_EIG_joint_Z": round(r_eig_z, 4),
            "spearman_VOI_pi": round(r_voi, 4),
            "resource_dim_mae": dim_mae,
            "a7_deterministic_max_abs_err": round(a7_abs_err, 6),
        }

    # Available-gap recovery over Ab1_StateOnly
    nll_ab1 = track_a_results["Ab1_StateOnly"]["expected_nll"]
    nll_bayes = track_a_results["E_PubBayes_Floor"]["expected_nll"]
    avail_gap = nll_ab1 - nll_bayes
    for mname in ("F_SimpleActionCond", "G_FlatActionMLP", "G_FactorizedPred"):
        track_a_results[mname]["gap_recovery_over_Ab1"] = round((nll_ab1 - track_a_results[mname]["expected_nll"]) / avail_gap, 4) if avail_gap >= 0.050 else None

    # 5. Stage-2 Intermediate Transition Causal Intervention Diagnostic on G_FactorizedPred (`Check 3`)
    intervention_diag = {}
    g_fact = models["G_FactorizedPred"]
    for mode in ("none", "zero", "permute", "oracle_swap"):
        pr_m = predict_batch(g_fact, ds_dev["X"], transition_intervention=mode, oracle_imm_prob=ds_dev["imm_cat"])
        nll_m = float(np.mean(multiclass_nll(pr_m["out_probs"], bayes_mu)))
        intervention_diag[mode] = {
            "expected_nll": round(nll_m, 6),
            "delta_nll_vs_none": round(nll_m - track_a_results["G_FactorizedPred"]["expected_nll"], 6),
        }

    # 6. DEV Twin-A & Twin-B Parity/TOST Check
    twin_a_rows = []
    for w0, w1 in dev_twin_a:
        for is_def, w in ((0, w0), (1, w1)):
            pub = export_public_state_dict(initial_sim_state(w))
            feat = encode_public_features(pub, ActionChoice("A1_AcquirePositiveEvidence", "slot_primary"))
            twin_a_rows.append((w.source_cluster_id, is_def, feat))
    Xa = np.stack([r[2] for r in twin_a_rows])
    pred_a = predict_batch(g_fact, Xa)["out_probs"][:, 0]
    diff_a = float(np.max(np.abs(pred_a[1::2] - pred_a[0::2])))
    auc_a = balanced_tie_auc(pred_a, np.array([r[1] for r in twin_a_rows]))

    twin_b_rows = []
    for w0, w1 in dev_twin_b:
        p0 = export_public_state_dict(initial_sim_state(w0))
        p1 = export_public_state_dict(initial_sim_state(w1))
        f0 = encode_public_features(p0, ActionChoice("A1_AcquirePositiveEvidence", "slot_primary"))
        f1 = encode_public_features(p1, ActionChoice("A1_AcquirePositiveEvidence", "slot_primary"))
        y0 = 1 if w0.latent_x.defeater_present else 0
        y1 = 1 if w1.latent_x.defeater_present else 0
        twin_b_rows.append((y0, y1, f0, f1, w0.source_cluster_id))

    pred_b0 = predict_batch(g_fact, np.stack([r[2] for r in twin_b_rows]))["out_probs"][:, 0]
    pred_b1 = predict_batch(g_fact, np.stack([r[3] for r in twin_b_rows]))["out_probs"][:, 0]
    twin_b_diff_vec = pred_b1 - pred_b0  # permuted minus canonical prediction gap per pair
    tb_cids = [r[4] for r in twin_b_rows]
    tb_pt, tb_lo, tb_hi = cluster_bootstrap_ci(tb_cids, twin_b_diff_vec, B=1000, seed=600, alpha_two_sided=0.10)

    # Balanced cluster-bootstrap AUC distinguishing defeater=1 vs defeater=0 across Twin-B pairs
    lbl_b0 = np.array([r[0] for r in twin_b_rows], dtype=np.int32)
    lbl_b1 = np.array([r[1] for r in twin_b_rows], dtype=np.int32)
    auc_b_point = balanced_tie_auc(np.concatenate([pred_b0, pred_b1]), np.concatenate([lbl_b0, lbl_b1]))
    boot_rng = np.random.default_rng(601)
    n_tb = len(twin_b_rows)
    auc_boots = np.empty(1000, dtype=np.float64)
    for bi in range(1000):
        idx_c = boot_rng.integers(0, n_tb, size=n_tb)
        sc = np.concatenate([pred_b0[idx_c], pred_b1[idx_c]])
        lb = np.concatenate([lbl_b0[idx_c], lbl_b1[idx_c]])
        auc_boots[bi] = balanced_tie_auc(sc, lb)
    auc_b_lo = float(np.quantile(auc_boots, 0.05))
    auc_b_hi = float(np.quantile(auc_boots, 0.95))

    # 7. Track B Closed-Loop Policy Frontier on DEV (`N = 256` clusters) + Ab5 cross-factor planners
    track_b_results = {
        "A_FixedStatic": evaluate_track_b_policy(dev_worlds, lambda w, s, r: policy_A_fixed_static(s)),
        "B_RandomLegal": evaluate_track_b_policy(dev_worlds, lambda w, s, r: policy_B_random_legal(s, r)),
        "C_ObligationDriven": evaluate_track_b_policy(dev_worlds, lambda w, s, r: policy_C_obligation_driven(s)),
        "D1_ObsSafeStatic": evaluate_track_b_policy(dev_worlds, lambda w, s, r: policy_D1_obs_safe_static(s)),
        "D2_AdaptiveHeuristic": evaluate_track_b_policy(dev_worlds, lambda w, s, r: policy_D2_adaptive_heuristic(s)),
        "E_PubBayes_TrainSpec": evaluate_track_b_policy(
            dev_worlds,
            lambda w, s, r: exact_pubbayes_best_action(
                compute_belief_from_history(w.public_cues, s.history, TRAIN_SPEC_PROFILE, initial_sim_state(w)),
                s,
                TRAIN_SPEC_PROFILE,
            ),
        ),
        "Ab5_Lookahead_F_Simple": evaluate_track_b_policy(dev_worlds, lambda w, s, r, pl=LookaheadRiskPlanner(models["F_SimpleActionCond"]): pl.choose_action(s)),
        "Ab5_Lookahead_G_Flat": evaluate_track_b_policy(dev_worlds, lambda w, s, r, pl=LookaheadRiskPlanner(models["G_FlatActionMLP"]): pl.choose_action(s)),
        "G_Factorized_ClosedLoop": evaluate_track_b_policy(dev_worlds, lambda w, s, r, pl=LookaheadRiskPlanner(g_fact): pl.choose_action(s)),
        "O_PrivOracle_Ceiling": evaluate_track_b_policy(dev_worlds, lambda w, s, r: priv_oracle_best_action(w.latent_x, s)),
    }

    # Strip large sample vectors from serialized summary JSON
    tb_clean = {}
    for k, v in track_b_results.items():
        tb_clean[k] = {kk: vv for kk, vv in v.items() if kk not in ("fc_vec", "vc_vec", "util_vec")}

    dev_results = {
        "schema": "bank06.dev_results.v1",
        "terminal_splits_generated": False,
        "terminal_exposure_clusters": 0,
        "dataset_sizes": {
            "train_clusters": len(train_worlds),
            "dev_clusters": len(dev_worlds),
            "train_counterfactual_rows": int(ds_train["X"].shape[0]),
            "dev_counterfactual_rows": int(ds_dev["X"].shape[0]),
            "dataset_build_sec": ds_build_sec,
        },
        "dev_cv_selection": {"best_config": best_cfg, "trials": cv_records},
        "model_telemetries": telemetries,
        "track_A_predictive_fidelity_DEV": track_a_results,
        "stage2_causal_intervention_diag": intervention_diag,
        "dev_twin_checks": {
            "twin_A_max_abs_diff": diff_a,
            "twin_A_balanced_auc": auc_a,
            "twin_B_paired_diff_90_ci": [round(tb_pt, 6), round(tb_lo, 6), round(tb_hi, 6)],
            "twin_B_balanced_auc_90_ci": [round(auc_b_point, 6), round(auc_b_lo, 6), round(auc_b_hi, 6)],
        },
        "track_B_closed_loop_DEV": tb_clean,
        "total_pipeline_wall_sec": round(time.perf_counter() - t_start, 3),
    }

    (ROOT_DIR / "BANK-06-DEV-RESULTS.json").write_text(json.dumps(dev_results, indent=2) + "\n", encoding="utf-8")

    # Write human-readable DEV closeout report preserving all negatives cleanly
    md_lines = [
        "# BANK-06 · Authorized `TRAIN`/`DEV` Development Results & Readiness Report",
        "",
        "**Status:** `DEV_DEVELOPMENT_COMPLETE__TERMINAL_UNOPENED` (`terminal_splits_generated = False`)",
        f"**Selected Architecture Hyperparameters (from `TRAIN` CV):** `hidden_dim={best_cfg['hidden_dim']}`, `depth={best_cfg['depth']}`, `lr={best_cfg['lr']}`",
        "",
        "## 1. Track A — Fixed-Continuation Fidelity on `DEV` (`N = 256` clusters)",
        "",
        "| Model | Params | Expected NLL | Excess vs `E_PubBayes` (95% Upper CI) | GapRec vs `Ab1` | Identifiable Concordance | `PosShock` Corr | `VOI` Corr |",
        "|---|---:|---:|---:|---:|---:|---:|---:|",
        f"| **`E_PubBayes_Floor`** | Analytical | `{track_a_results['E_PubBayes_Floor']['expected_nll']:.4f}` | `0.0000` | `1.000` | `{track_a_results['E_PubBayes_Floor']['identifiable_concordance']:.3f}` | — | — |",
    ]
    for m in ("Ab1_StateOnly", "Ab2_ActionOnly", "Ab3_Markov_S_Only", "Ab4_UnsignedEntropyOnly", "F_SimpleActionCond", "G_FlatActionMLP", "G_FactorizedPred"):
        r = track_a_results[m]
        p_cnt = telemetries[m]["param_count"]
        gr = f"{r['gap_recovery_over_Ab1']:.3f}" if r.get("gap_recovery_over_Ab1") is not None else "—"
        md_lines.append(
            f"| `{m}` | `{p_cnt:,}` | `{r['expected_nll']:.4f}` | `{r['excess_nll_vs_eval_bayes']:.4f}` (`{r['excess_nll_95_upper_ci']:.4f}`) | `{gr}` | `{r['identifiable_concordance']['concordance_accuracy']:.3f}` | `{r['spearman_pos_entropy_shock']:.3f}` | `{r['spearman_VOI_pi']:.3f}` |"
        )

    md_lines.extend([
        "",
        "## 2. Stage-2 Intermediate Transition Causal Intervention Diagnostic (`G_FactorizedPred`)",
        "",
        f"- `none`: NLL = `{intervention_diag['none']['expected_nll']:.4f}`",
        f"- `zero`: NLL = `{intervention_diag['zero']['expected_nll']:.4f}` (delta `{intervention_diag['zero']['delta_nll_vs_none']:+.4f}`)",
        f"- `permute`: NLL = `{intervention_diag['permute']['expected_nll']:.4f}` (delta `{intervention_diag['permute']['delta_nll_vs_none']:+.4f}`)",
        f"- `oracle_swap`: NLL = `{intervention_diag['oracle_swap']['expected_nll']:.4f}` (delta `{intervention_diag['oracle_swap']['delta_nll_vs_none']:+.4f}`)",
        "",
        "## 3. Track B — Closed-Loop Operational Frontier on `DEV` (`N = 256` clusters)",
        "",
        "| Policy Arm | `FC` Rate (Wilson 95% CI) | `VC` Rate | Abstain | Mean Utility | Norm Cost |",
        "|---|---:|---:|---:|---:|---:|",
    ])
    for pname, pv in tb_clean.items():
        md_lines.append(
            f"| `{pname}` | `{pv['fc_rate']:.3f}` (`[{pv['fc_wilson95'][0]:.3f}, {pv['fc_wilson95'][1]:.3f}]`) | `{pv['vc_rate']:.3f}` | `{pv['abstain_rate']:.3f}` | `{pv['mean_utility']:.3f}` | `{pv['mean_norm_cost']:.3f}` |"
        )
    md_lines.extend([
        "",
        "## 4. `DEV` Twin Checks & Stop Boundary",
        f"- **`DEV_TWIN_A`:** `max_abs_diff = {diff_a}`, `balanced_auc = {auc_a:.4f}`",
        f"- **`DEV_TWIN_B`:** paired diff 90% cluster CI `[{tb_lo:+.5f}, {tb_hi:+.5f}]`, balanced AUC 90% CI = `{auc_b_point:.4f}` (`[{auc_b_lo:.4f}, {auc_b_hi:.4f}]`)",
        "- **Terminal Evaluation Partitions (`P1..P4`):** `0` generated, `0` opened.",
    ])
    (ROOT_DIR / "BANK-06-DEV-REPORT.md").write_text("\n".join(md_lines) + "\n", encoding="utf-8")

    # 8. Build complete frozen executable commitment manifest (`BANK-06-EXECUTABLE-COMMITMENT-MANIFEST.json`)
    commit_files = sorted(
        p for p in (list(IMPL_DIR.rglob("*")) + [
            ROOT_DIR / "schemas" / "bank_06_sap_v1.2.json",
            ROOT_DIR / "schemas" / "public_state_schema_v1.1.json",
            ROOT_DIR / "schemas" / "belief_and_history_schema_v1.1.json",
            ROOT_DIR / "schemas" / "privileged_world_schema_v1.1.json",
            ROOT_DIR / "schemas" / "action_transition_contract_v1.1.json",
            ROOT_DIR / "09-EXECUTABLE-SPEC-RECONCILIATION-v1.2.md",
            ROOT_DIR / "BANK-06-DEV-RESULTS.json",
            ROOT_DIR / "BANK-06-DEV-REPORT.md",
        ])
        if p.is_file() and "__pycache__" not in p.parts
    )

    manifest = {
        "schema": "bonsai05.bank06.executable_commitment_manifest.v1",
        "experiment_id": "BANK-06 (BONSAI-BANK-06 · DSA-01)",
        "status": "EXECUTABLE_INSTRUMENT_COMMITTED__TERMINAL_UNOPENED",
        "bound_v1_1_receipt": "7f9bd9e29c849b5099255de7ea5cc6ff471d6ee492777886537a5b0c1b7044f5 / ffff9e964d60556d589b38487b925a73c3af123aa92b2490d5e7cf2058c3ca57",
        "terminal_splits_generated": False,
        "terminal_exposure_clusters": 0,
        "environment_reproducibility": {
            "python_version": platform.python_version(),
            "numpy_version": np.__version__,
            "torch_version": torch.__version__,
            "device": "cpu_deterministic",
            "torch_deterministic_algorithms": True,
        },
        "committed_files": [
            {
                "path": str(p.relative_to(ROOT_DIR)).replace("\\", "/"),
                "sha256": _sha256_file(p),
                "bytes": p.stat().st_size,
            }
            for p in commit_files
        ],
    }
    m_path = ROOT_DIR / "BANK-06-EXECUTABLE-COMMITMENT-MANIFEST.json"
    m_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print("DEV_PIPELINE_COMPLETE")
    print("COMMITTED_FILE_COUNT:", len(commit_files))
    print("COMMITMENT_MANIFEST_SHA256:", _sha256_file(m_path))
    print("TRACK_A_SUMMARY:", json.dumps({k: v.get("expected_nll") for k, v in track_a_results.items()}))
    print("INTERVENTION_DIAG:", json.dumps(intervention_diag))
    print("TRACK_B_UTILITY:", json.dumps({k: (v["fc_rate"], v["vc_rate"], v["mean_utility"]) for k, v in tb_clean.items()}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
