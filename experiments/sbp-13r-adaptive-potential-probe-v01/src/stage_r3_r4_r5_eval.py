#!/usr/bin/env python3
"""Stages R3, R4, and R5 Execution for FIREFLY XV-R / SBP-13R (under frozen pre-EVAL design)."""

from __future__ import annotations

import json
import math
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from r_neural_learner import NeuralLearner, StabilityViolation
from sbp13r_common import (
    D_Z,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXP_ROOT,
    LEARNER_PEAK_CAP,
    LEARNER_PERSIST_CAP,
    STABILITY_MAX_VALUE,
    WIDTH_H,
    ResourceMonitor,
    append_exposure_ledger,
    append_resource_ledger,
    build_normalization_bank,
    draw_normalized_teacher,
    enforce_cpu_priority_and_limits,
    eval_teacher,
    paired_family_stats,
    sample_bounded_inputs,
    sample_bounded_queries,
    sha256_seed,
    update_results_section,
    write_json_checked,
    write_jsonl,
    write_jsonl_gz,
)

AGES_R3 = (0, 10, 100, 500)
K_CHECKS = (0, 1, 2, 4, 8, 16, 32)


def _aulc_trapz(curve: Dict[int, float]) -> float:
    """Trapezoidal area under loss curve K in {0,1,2,4,8,16,32} divided by 32."""
    ks = sorted(curve.keys())
    area = 0.0
    for i in range(len(ks) - 1):
        dk = float(ks[i + 1] - ks[i])
        v1, v2 = curve[ks[i]], curve[ks[i + 1]]
        if not (math.isfinite(v1) and math.isfinite(v2)):
            return float("nan")
        area += 0.5 * (v1 + v2) * dk
    return area / 32.0


def _probe_clone(
    cl: NeuralLearner,
    Zp: np.ndarray,
    yp: np.ndarray,
    Zq: np.ndarray,
    yq: np.ndarray,
    cap_1e4: bool = False,
) -> Tuple[Dict[int, float], bool, Optional[Dict[str, Any]], float]:
    """Run K=0..32 1-example probe on independent clone. Returns (curve, valid, fail_rec, anchor_drift)."""
    curve: Dict[int, float] = {}
    if not cl.stable:
        return {k: (STABILITY_MAX_VALUE if cap_1e4 else float("nan")) for k in K_CHECKS}, False, cl.failure_record, float("nan")

    try:
        p0 = cl.forward_z(Zq)
        m0 = float(np.mean((p0 - yq) ** 2))
        if not math.isfinite(m0) or m0 > STABILITY_MAX_VALUE:
            raise StabilityViolation("probe_init", "mse_exceeded", {"mse": m0})
        curve[0] = m0
        for k in range(32):
            cl.step_batch(Zp[k : k + 1], yp[k : k + 1])
            if (k + 1) in K_CHECKS:
                pk = cl.forward_z(Zq)
                mk = float(np.mean((pk - yq) ** 2))
                if not math.isfinite(mk) or mk > STABILITY_MAX_VALUE:
                    raise StabilityViolation(f"probe_k{k+1}", "mse_exceeded", {"k": k + 1, "mse": mk})
                curve[k + 1] = mk
        return curve, True, None, cl.anchor_drift()
    except StabilityViolation as sv:
        for kk in K_CHECKS:
            if kk not in curve:
                curve[kk] = STABILITY_MAX_VALUE if cap_1e4 else float("nan")
        return curve, False, sv.details, cl.anchor_drift()


def _init_stratum(mse0: float) -> str:
    if not math.isfinite(mse0) or mse0 >= 2.0:
        return "[2,inf)"
    if mse0 >= 1.0:
        return "[1,2)"
    if mse0 >= 0.5:
        return "[0.5,1)"
    return "[0,0.5)"


def run_r3_and_r4(frozen: Dict[str, Any], Z_bank: np.ndarray, raw_traj: List[Dict[str, Any]]) -> Tuple[Dict[str, Any], Dict[str, Any]]:
    t_r3_start = time.perf_counter()
    mon_r3 = ResourceMonitor("StageR3").start()
    append_exposure_ledger("StageR3_EVAL", "LEARNING_AGE_PROBES_4CELLS", "EVAL", [s for _, s in EVAL_FAMILIES], "Running R3 (ages 0,10,100,500) across 4 activation x optimizer cells x 120 eps")

    sel = frozen["selected_configs"]
    r3_cells_out: Dict[str, Any] = {}
    r4_cells_out: Dict[str, Any] = {}
    stability_ledger: List[Dict[str, Any]] = []
    rep_profiles: List[Dict[str, Any]] = []
    curves_json: Dict[str, Any] = {}

    opt_reset_rows: List[Dict[str, Any]] = []
    renewal_rows: List[Dict[str, Any]] = []
    rollback_rows: List[Dict[str, Any]] = []

    # Prebuild immutable paired exogenous EVAL tapes once across all 4 (phi x opt) cells!
    eval_tapes: List[Dict[str, Any]] = []
    for fam, seed in EVAL_FAMILIES:
        for ep in range(EVAL_EPISODES_PER_FAM):
            Wt_p, vt_p, bt_p, sc_p = draw_normalized_teacher(Z_bank, "EVAL", fam, seed, ep, "probe_novel")
            Zp = sample_bounded_inputs(32, fam, "EVAL", seed, ep, "probe_sup", "sup_shared")
            yp = eval_teacher(Zp, Wt_p, vt_p, bt_p, sc_p)
            Zq = sample_bounded_queries(64, fam, "EVAL", seed, ep, "probe_q", "q_shared")
            yq = eval_teacher(Zq, Wt_p, vt_p, bt_p, sc_p)
            age_seq: List[Tuple[np.ndarray, np.ndarray]] = []
            last_age_info: Optional[Dict[str, Any]] = None
            for t_age in range(500):
                Za = sample_bounded_inputs(8, fam, "EVAL", seed, ep, "age_sup", f"t{t_age}")
                Wt_a, vt_a, bt_a, sc_a = draw_normalized_teacher(Z_bank, "EVAL", fam, seed, ep, f"age_{t_age}")
                ya = eval_teacher(Za, Wt_a, vt_a, bt_a, sc_a)
                age_seq.append((Za, ya))
                if t_age == 499:
                    Z_old_q = sample_bounded_queries(64, fam, "EVAL", seed, ep, "age499_old_q", "old_q_shared")
                    y_old_q = eval_teacher(Z_old_q, Wt_a, vt_a, bt_a, sc_a)
                    last_age_info = {"Za": Za, "ya": ya, "Z_old_q": Z_old_q, "y_old_q": y_old_q}
            eval_tapes.append({"fam": fam, "seed": seed, "ep": ep, "Zp": Zp, "yp": yp, "Zq": Zq, "yq": yq, "age_seq": age_seq, "last_age_info": last_age_info})

    # Prepare R4 timing after R3 finishes; collect Age-500 snapshots cleanly so we don't pay aging twice, while metering R4 separately
    age500_snapshots: Dict[str, List[Dict[str, Any]]] = {}

    for cell_key in ("relu_sgd", "relu_adam", "tanh_sgd", "tanh_adam"):
        cfg = sel[cell_key]
        if cfg["blocked"]:
            r3_cells_out[cell_key] = {"blocked": True, "reason": cfg["reason"]}
            r4_cells_out[cell_key] = {"blocked": True, "reason": cfg["reason"]}
            continue

        phi, opt, lr = cfg["phi"], cfg["opt"], float(cfg["lr"])
        age_records: Dict[int, List[Dict[str, Any]]] = {ag: [] for ag in AGES_R3}
        quiet_matches = 0
        max_alloc_persist = 0
        max_alloc_peak = 0
        snaps_cell: List[Dict[str, Any]] = []

        for tp in eval_tapes:
            fam, seed, ep = tp["fam"], tp["seed"], tp["ep"]
            Zp, yp, Zq, yq = tp["Zp"], tp["yp"], tp["Zq"], tp["yq"]
            age_seq, last_age_info = tp["age_seq"], tp["last_age_info"]

            m = NeuralLearner("EVAL", fam, seed, ep, phi, opt, lr, "init_shared")
            # R3.5 quiet-age control: fresh state equivalence with age 0
            mq = NeuralLearner("EVAL", fam, seed, ep, phi, opt, lr, "init_shared")
            if mq.state_digest() == m.state_digest():
                quiet_matches += 1

            for t_age in range(501):
                if t_age in AGES_R3:
                    cl = m.clone()
                    init_digest = m.state_digest()
                    curve, ok, frec, anc_d = _probe_clone(cl, Zp, yp, Zq, yq)
                    if not ok:
                        stability_ledger.append({"stage": "R3", "cell": cell_key, "family": fam, "ep": ep, "age": t_age, "failure": frec})

                    # R3.8 optional bounded representation ridge diagnostic at age 0 and 500
                    ridge_mse = None
                    if t_age in (0, 500) and m.stable:
                        H_sup = m.features(Zp)
                        H_q = m.features(Zq)
                        w_r = np.linalg.solve(H_sup.T @ H_sup + 0.10 * np.eye(WIDTH_H), H_sup.T @ yp)
                        ridge_mse = float(np.mean((H_q @ w_r - yq) ** 2))

                    # Post-update competence on last aging task
                    last_age_mse = None
                    if t_age == 500 and last_age_info is not None and m.stable:
                        last_age_mse = float(np.mean((m.forward_z(last_age_info["Z_old_q"]) - last_age_info["y_old_q"]) ** 2))

                    r_stats = m.activation_and_jacobian_stats(Zq) if m.stable else {"inactive_unit_frac": None, "h_eff_rank": None, "jac_eff_rank": None, "jac_top_sval": None}
                    l0 = curve[0]
                    l32 = curve[32]
                    abs_g = (l0 - l32) if (ok and math.isfinite(l0) and math.isfinite(l32)) else float("nan")
                    frac_g = (abs_g / l0) if (ok and math.isfinite(abs_g) and l0 > 0.02) else None
                    aulc = _aulc_trapz(curve) if ok else float("nan")
                    s2t = next((kk for kk in K_CHECKS if ok and curve[kk] <= 0.10), None)

                    rec = {
                        "family": fam, "seed": seed, "ep": ep, "age": t_age,
                        "valid": ok,
                        "init_mse": l0, "terminal_mse": l32,
                        "abs_gain": abs_g, "frac_gain": frac_g, "aulc_div32": aulc,
                        "s2t_010": s2t, "stratum": _init_stratum(l0),
                        "curve": curve, "anchor_drift": anc_d,
                        "last_aging_mse": last_age_mse,
                        "rep_ridge_k32_mse": ridge_mse,
                        **r_stats,
                        "param_l2": m.param_l2() if m.stable else float("nan"),
                    }
                    age_records[t_age].append(rec)
                    lsum = m.ledger.summary()
                    max_alloc_persist = max(max_alloc_persist, lsum["peak_persist_bytes"])
                    max_alloc_peak = max(max_alloc_peak, lsum["peak_bytes"])
                    if ep < 2:
                        rep_profiles.append({"cell": cell_key, "family": fam, "ep": ep, "age": t_age, "param_l2": round(rec["param_l2"], 4) if math.isfinite(rec["param_l2"]) else None, **{k: v for k, v in r_stats.items()}})
                    raw_traj.append({"stage": "R3", "cell": cell_key, "family": fam, "seed": seed, "ep": ep, "age": t_age, "valid": ok, "step_t": m.step_t, "init_mse": l0 if math.isfinite(l0) else None, "terminal_mse": l32 if math.isfinite(l32) else None, "curve": {str(k): (round(v, 6) if math.isfinite(v) else None) for k, v in curve.items()}, "anchor_drift": anc_d if math.isfinite(anc_d) else None, "digest": init_digest, "persist_bytes": lsum["peak_persist_bytes"], "peak_bytes": lsum["peak_bytes"]})

                if t_age == 500:
                    snaps_cell.append({
                        "fam": fam, "seed": seed, "ep": ep,
                        "m500": m.clone(),
                        "Zp": Zp, "yp": yp, "Zq": Zq, "yq": yq,
                        "last_age": last_age_info,
                    })
                    break

                # Aging task step t_age
                Za, ya = age_seq[t_age]
                if m.stable:
                    try:
                        m.step_batch(Za, ya)
                        m.retain_public_support(Za, ya, "active")
                    except StabilityViolation as sv:
                        stability_ledger.append({"stage": "R3_age", "cell": cell_key, "family": fam, "ep": ep, "age": t_age, "failure": sv.details})

        age500_snapshots[cell_key] = snaps_cell

        # Aggregate R3 per age + Gate R-B contrast (Age 500 vs Age 0)
        cell_sum: Dict[str, Any] = {
            "lr": lr, "quiet_age_equiv": quiet_matches,
            "max_persist_bytes": max_alloc_persist, "max_peak_bytes": max_alloc_peak,
            "ages": {},
        }
        for ag in AGES_R3:
            recs = age_records[ag]
            n_fail = sum(1 for r in recs if not r["valid"])
            # Primary stats finite iff 0 failures; also compute capped 1e4 descriptive sensitivity separately if any fails
            vals_term = [r["terminal_mse"] if r["valid"] else STABILITY_MAX_VALUE for r in recs]
            vals_init = [r["init_mse"] if r["valid"] else STABILITY_MAX_VALUE for r in recs]
            vals_aulc = [r["aulc_div32"] if r["valid"] else STABILITY_MAX_VALUE for r in recs]
            strata_cnt = {st: sum(1 for r in recs if r["stratum"] == st) for st in ("[0,0.5)", "[0.5,1)", "[1,2)", "[2,inf)")}
            strata_means = {
                st: (round(float(np.mean([r["terminal_mse"] for r in recs if r["stratum"] == st and r["valid"]])), 6) if any(r["stratum"] == st and r["valid"] for r in recs) else None)
                for st in ("[0,0.5)", "[0.5,1)", "[1,2)", "[2,inf)")
            }
            valid_fracs = [r["frac_gain"] for r in recs if r["frac_gain"] is not None]
            valid_s2t = [r["s2t_010"] for r in recs if r["s2t_010"] is not None]
            valid_ridge = [r["rep_ridge_k32_mse"] for r in recs if r["rep_ridge_k32_mse"] is not None]
            valid_last_age = [r["last_aging_mse"] for r in recs if r["last_aging_mse"] is not None]
            valid_inact = [r["inactive_unit_frac"] for r in recs if r["inactive_unit_frac"] is not None]
            valid_jrank = [r["jac_eff_rank"] for r in recs if r["jac_eff_rank"] is not None]

            cell_sum["ages"][str(ag)] = {
                "n_failures": n_fail,
                "init_mse_stats": paired_family_stats(vals_init),
                "terminal_mse_stats": paired_family_stats(vals_term),
                "aulc_stats": paired_family_stats(vals_aulc),
                "mean_abs_gain": round(float(np.mean([r["abs_gain"] for r in recs if r["valid"]])), 6) if n_fail < len(recs) else None,
                "mean_frac_gain_gt002": round(float(np.mean(valid_fracs)), 6) if valid_fracs else None,
                "s2t_010_uncensored_rate": round(len(valid_s2t) / len(recs), 4),
                "s2t_010_conditional_mean": round(float(np.mean(valid_s2t)), 2) if valid_s2t else None,
                "curve_mean": {str(kk): round(float(np.mean([r["curve"][kk] if r["valid"] else STABILITY_MAX_VALUE for r in recs])), 6) for kk in K_CHECKS},
                "max_anchor_drift": float(max(r["anchor_drift"] for r in recs if math.isfinite(r["anchor_drift"]))),
                "mean_last_aging_mse": round(float(np.mean(valid_last_age)), 6) if valid_last_age else None,
                "rep_ridge_k32_mse": round(float(np.mean(valid_ridge)), 6) if valid_ridge else None,
                "mean_inactive_frac": round(float(np.mean(valid_inact)), 4) if valid_inact else None,
                "mean_jac_eff_rank": round(float(np.mean(valid_jrank)), 2) if valid_jrank else None,
                "strata_counts": strata_cnt,
                "strata_terminal_mse": strata_means,
            }

        tot_fails_cell = sum(cell_sum["ages"][str(ag)]["n_failures"] for ag in AGES_R3)
        diffs_500_0 = [
            (r5["terminal_mse"] - r0["terminal_mse"]) if (r5["valid"] and r0["valid"]) else float("nan")
            for r5, r0 in zip(age_records[500], age_records[0])
        ]
        # Only compute primary Gate R-B if 0 failures in Age 0 and Age 500!
        f0_500 = cell_sum["ages"]["0"]["n_failures"] + cell_sum["ages"]["500"]["n_failures"]
        if f0_500 == 0:
            deg_stats = paired_family_stats(diffs_500_0)
            m0_mean = cell_sum["ages"]["0"]["terminal_mse_stats"]["mean"]
            rel_inc = deg_stats["mean"] / max(1e-9, m0_mean)
            if deg_stats["mean"] >= 0.02 and rel_inc >= 0.20 and deg_stats["family_t_ci_low"] > 0.0:
                diag_label = "DEGRADATION_DETECTED"
            elif deg_stats["family_one_sided_upper"] <= 0.02:
                diag_label = "NO_MEANINGFUL_TERMINAL_DEGRADATION"
            else:
                diag_label = "INCONCLUSIVE"
        else:
            capped_d = [(r5["terminal_mse"] if r5["valid"] else STABILITY_MAX_VALUE) - (r0["terminal_mse"] if r0["valid"] else STABILITY_MAX_VALUE) for r5, r0 in zip(age_records[500], age_records[0])]
            deg_stats = {"invalidated_by_failures": f0_500, "capped_1e4_sensitivity": paired_family_stats(capped_d)}
            diag_label = "INVALIDATED_NUMERICAL_FAILURE"

        # Speed difference (AULC Age 500 - Age 0)
        aulc_diffs = [
            (r5["aulc_div32"] if r5["valid"] else STABILITY_MAX_VALUE) - (r0["aulc_div32"] if r0["valid"] else STABILITY_MAX_VALUE)
            for r5, r0 in zip(age_records[500], age_records[0])
        ]
        cell_sum["total_failures"] = tot_fails_cell
        cell_sum["age500_vs_age0_terminal_diff"] = deg_stats
        cell_sum["age500_vs_age0_aulc_diff"] = paired_family_stats(aulc_diffs)
        cell_sum["gate_r_b_classification"] = diag_label
        r3_cells_out[cell_key] = cell_sum
        curves_json[cell_key] = {str(ag): cell_sum["ages"][str(ag)]["curve_mean"] for ag in AGES_R3}

    mon_r3_info = mon_r3.stop()
    append_resource_ledger("StageR3_EVAL", time.perf_counter() - t_r3_start, mon_r3_info, {"cells": list(r3_cells_out.keys())})

    # -----------------------------------------------------------------------
    # Stage R4: Causal Restoration on Independent Age-500 Clones
    # -----------------------------------------------------------------------
    t_r4_start = time.perf_counter()
    mon_r4 = ResourceMonitor("StageR4").start()
    append_exposure_ledger("StageR4_EVAL", "CAUSAL_RESTORATION_AGE500", "EVAL", [s for _, s in EVAL_FAMILIES], "Running R4 6 interventions on Age-500 independent clones x 4 cells x 120 eps")

    r4_arms = ("native", "sham", "opt_reset", "selective_renewal", "random_renewal", "full_reset_diag")
    for cell_key, snaps in age500_snapshots.items():
        arm_ep_res: Dict[str, List[Dict[str, Any]]] = {a: [] for a in r4_arms}
        for sn in snaps:
            fam, seed, ep = sn["fam"], sn["seed"], sn["ep"]
            m500: NeuralLearner = sn["m500"]
            Zp, yp, Zq, yq = sn["Zp"], sn["yp"], sn["Zq"], sn["yq"]
            la = sn["last_age"]
            Za, ya, Z_old_q, y_old_q = la["Za"], la["ya"], la["Z_old_q"], la["y_old_q"]

            phi, opt = m500.phi, m500.opt
            # Matched new-weight random tape across BOTH selective and random renewal!
            rng_tape = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, f"R4_{cell_key}", "renewal_weight_tape"))
            new_w_vec = rng_tape.standard_normal(D_Z) / math.sqrt(D_Z)
            rng_rand_u = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, f"R4_{cell_key}", "rand_uid"))
            rand_uid = int(rng_rand_u.integers(0, WIDTH_H))

            y_old_pre_q = m500.forward_z(Z_old_q) if m500.stable else np.zeros(len(Z_old_q))
            mse_old_pre_q = float(np.mean((y_old_pre_q - y_old_q) ** 2)) if m500.stable else STABILITY_MAX_VALUE
            y_sup_pre = m500.forward_z(Za) if m500.stable else np.zeros(len(Za))
            mse_sup_pre = float(np.mean((y_sup_pre - ya) ** 2)) if m500.stable else STABILITY_MAX_VALUE

            for arm in r4_arms:
                cl = m500.clone()
                rolled_back = False
                chosen_uid = None
                pre_rst_digest = cl.state_digest()
                fn_diff_opt = 0.0

                if not cl.stable:
                    arm_ep_res[arm].append({"valid": False, "fresh_k32_mse": STABILITY_MAX_VALUE, "d_old_imm": STABILITY_MAX_VALUE, "old_loss_diff_imm": STABILITY_MAX_VALUE, "anchor_drift": float("nan"), "rolled_back": False, "d_old_post_acq": STABILITY_MAX_VALUE})
                    continue

                if arm == "opt_reset":
                    pre_p = cl.forward_z(Z_old_q)
                    cl.reset_optimizer()
                    fn_diff_opt = float(np.max(np.abs(cl.forward_z(Z_old_q) - pre_p)))
                    opt_reset_rows.append({"cell": cell_key, "family": fam, "ep": ep, "pre_digest": pre_rst_digest, "post_digest": cl.state_digest(), "exact_fn_unchanged": fn_diff_opt == 0.0})
                elif arm in ("selective_renewal", "random_renewal"):
                    # Retain rollback copy in memory & charge peak cap cleanly!
                    rb_bytes = cl.param_count() * 8 + (2 * cl.param_count() * 8 if opt == "adam" else 0)
                    cl.ledger.set_temp("rollback_copy", rb_bytes, 64)
                    H_sup = np.abs(cl.features(Za))
                    util = np.abs(cl.v) * np.mean(H_sup, axis=0)
                    # Tie-broken deterministically by lowest index
                    chosen_uid = int(np.argmin(util)) if arm == "selective_renewal" else rand_uid
                    W_b, b_b, v_b = cl.W[chosen_uid].copy(), float(cl.b[chosen_uid]), float(cl.v[chosen_uid])
                    mW_b, vW_b, mb_b, vb_b, mv_b, vv_b = cl.mW[chosen_uid].copy(), cl.vW[chosen_uid].copy(), float(cl.mb[chosen_uid]), float(cl.vb[chosen_uid]), float(cl.mv[chosen_uid]), float(cl.vv[chosen_uid])

                    # Perform 1 attempt (global step_t preserved cleanly)
                    cl.W[chosen_uid] = new_w_vec
                    cl.b[chosen_uid] = 0.0
                    cl.v[chosen_uid] = 0.0
                    cl.mW[chosen_uid] = 0.0; cl.vW[chosen_uid] = 0.0; cl.mb[chosen_uid] = 0.0; cl.vb[chosen_uid] = 0.0; cl.mv[chosen_uid] = 0.0; cl.vv[chosen_uid] = 0.0

                    # Public support validation gate (<= 0.02 output drift & <= 0.02 loss degradation)
                    y_sup_post = cl.forward_z(Za)
                    out_chg = float(np.mean((y_sup_post - y_sup_pre) ** 2))
                    mse_sup_post = float(np.mean((y_sup_post - ya) ** 2))
                    if (not math.isfinite(out_chg)) or (out_chg > 0.02) or ((mse_sup_post - mse_sup_pre) > 0.02):
                        cl.W[chosen_uid], cl.b[chosen_uid], cl.v[chosen_uid] = W_b, b_b, v_b
                        cl.mW[chosen_uid], cl.vW[chosen_uid], cl.mb[chosen_uid], cl.vb[chosen_uid], cl.mv[chosen_uid], cl.vv[chosen_uid] = mW_b, vW_b, mb_b, vb_b, mv_b, vv_b
                        rolled_back = True
                    cl.ledger.clear_temp()
                    if ep < 2:
                        renewal_rows.append({"cell": cell_key, "family": fam, "ep": ep, "arm": arm, "uid": chosen_uid, "out_chg_sup": round(out_chg, 6), "rolled_back": rolled_back})
                elif arm == "full_reset_diag":
                    rng_f = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, f"R4_{cell_key}", "full_reset"))
                    cl.W = rng_f.standard_normal((WIDTH_H, D_Z)) / math.sqrt(D_Z)
                    cl.b[:] = 0.0
                    cl.v = rng_f.standard_normal(WIDTH_H) / math.sqrt(WIDTH_H)
                    cl.reset_optimizer()

                # Immediate unseen old-task evaluation
                y_old_imm = cl.forward_z(Z_old_q)
                d_old_imm = float(np.mean((y_old_imm - y_old_pre_q) ** 2))
                old_loss_diff_imm = float(np.mean((y_old_imm - y_old_q) ** 2)) - mse_old_pre_q

                if arm in ("selective_renewal", "random_renewal", "sham") and ep < 2:
                    rollback_rows.append({"cell": cell_key, "family": fam, "ep": ep, "arm": arm, "rolled_back": rolled_back, "d_old_imm": round(d_old_imm, 6), "old_loss_diff_imm": round(old_loss_diff_imm, 6)})

                # Fresh K=32 novel acquisition
                curve_r4, ok_r4, frec_r4, anc_r4 = _probe_clone(cl, Zp, yp, Zq, yq)
                if not ok_r4:
                    stability_ledger.append({"stage": "R4", "cell": cell_key, "arm": arm, "family": fam, "ep": ep, "failure": frec_r4})
                d_old_post_acq = float(np.mean((cl.forward_z(Z_old_q) - y_old_pre_q) ** 2)) if ok_r4 else STABILITY_MAX_VALUE

                arm_ep_res[arm].append({
                    "valid": ok_r4,
                    "fresh_k32_mse": curve_r4[32],
                    "aulc": _aulc_trapz(curve_r4) if ok_r4 else STABILITY_MAX_VALUE,
                    "d_old_imm": d_old_imm,
                    "old_loss_diff_imm": old_loss_diff_imm,
                    "d_old_post_acq": d_old_post_acq,
                    "anchor_drift": anc_r4,
                    "rolled_back": rolled_back,
                    "fn_diff_opt": fn_diff_opt,
                })
                raw_traj.append({"stage": "R4", "cell": cell_key, "arm": arm, "family": fam, "seed": seed, "ep": ep, "valid": ok_r4, "uid": chosen_uid, "fresh_k32_mse": curve_r4[32] if ok_r4 else None, "d_old_imm": round(d_old_imm, 6), "d_old_post_acq": round(d_old_post_acq, 6) if math.isfinite(d_old_post_acq) else None, "anchor_drift": anc_r4 if math.isfinite(anc_r4) else None, "rolled_back": rolled_back, "digest": cl.state_digest(), "peak_bytes": cl.ledger.summary()["peak_bytes"]})

        # Summarize R4 for this cell + Gate R-C
        c4_sum: Dict[str, Any] = {}
        nat_rows = arm_ep_res["native"]
        for arm in r4_arms:
            ar = arm_ep_res[arm]
            nf = sum(1 for r in ar if not r["valid"])
            diffs_vs_nat = [
                (rn["fresh_k32_mse"] if rn["valid"] else STABILITY_MAX_VALUE) - (ra["fresh_k32_mse"] if ra["valid"] else STABILITY_MAX_VALUE)
                for rn, ra in zip(nat_rows, ar)
            ]
            c4_sum[arm] = {
                "n_failures": nf,
                "rollbacks": sum(1 for r in ar if r["rolled_back"]),
                "fresh_k32_stats": paired_family_stats([r["fresh_k32_mse"] for r in ar]),
                "vs_native_gain_stats": paired_family_stats(diffs_vs_nat),
                "d_old_imm_stats": paired_family_stats([r["d_old_imm"] for r in ar]),
                "old_loss_diff_imm_stats": paired_family_stats([r["old_loss_diff_imm"] for r in ar]),
                "mean_d_old_post_acq": round(float(np.mean([r["d_old_post_acq"] for r in ar])), 6),
                "max_anchor_drift": float(max(r["anchor_drift"] for r in ar if math.isfinite(r["anchor_drift"]))),
            }
        # Evaluate Gate R-C conditional on Gate R-B degradation existing!
        prior_deg = (r3_cells_out[cell_key]["gate_r_b_classification"] == "DEGRADATION_DETECTED")
        sel_r4 = c4_sum["selective_renewal"]
        nat_mean = c4_sum["native"]["fresh_k32_stats"]["mean"]
        gain_mean = sel_r4["vs_native_gain_stats"]["mean"]
        sel_vs_rand_diff = [
            rr["fresh_k32_mse"] - rs["fresh_k32_mse"]
            for rr, rs in zip(arm_ep_res["random_renewal"], arm_ep_res["selective_renewal"])
        ]
        gate_r_c_pass = bool(
            prior_deg
            and sel_r4["n_failures"] == 0
            and c4_sum["native"]["n_failures"] == 0
            and gain_mean >= 0.02
            and (gain_mean / max(1e-9, nat_mean)) >= 0.20
            and sel_r4["vs_native_gain_stats"]["family_t_ci_low"] > 0.0
            and sel_r4["d_old_imm_stats"]["family_one_sided_upper"] <= 0.02
            and sel_r4["old_loss_diff_imm_stats"]["family_one_sided_upper"] <= 0.02
            and sel_r4["max_anchor_drift"] <= 1e-8
        )
        c4_sum["selective_vs_random_gain_stats"] = paired_family_stats(sel_vs_rand_diff)
        c4_sum["gate_r_c_qualified_restoration"] = gate_r_c_pass
        r4_cells_out[cell_key] = c4_sum

    mon_r4_info = mon_r4.stop()
    append_resource_ledger("StageR4_EVAL", time.perf_counter() - t_r4_start, mon_r4_info, {"cells": list(r4_cells_out.keys())})

    # Write R3 & R4 deliverables
    write_json_checked(EXP_ROOT / "FUTURE-ACQUISITION-CURVES.json", curves_json)
    write_jsonl(EXP_ROOT / "NUMERICAL-STABILITY-LEDGER.jsonl", stability_ledger)
    write_jsonl(EXP_ROOT / "REPRESENTATION-AND-GRADIENT-PROFILES.jsonl", rep_profiles)
    write_jsonl(EXP_ROOT / "OPTIMIZER-RESET-COUNTERFACTUALS.jsonl", opt_reset_rows)
    write_jsonl(EXP_ROOT / "SELECTIVE-RENEWAL-AND-SHAM-LEDGER.jsonl", renewal_rows)
    write_jsonl(EXP_ROOT / "FUNCTIONAL-DRIFT-AND-ROLLBACK-RECEIPTS.jsonl", rollback_rows)

    return {"cells": r3_cells_out, "total_failures": len(stability_ledger)}, r4_cells_out


def run_r5_preservation(frozen: Dict[str, Any], Z_bank: np.ndarray, raw_traj: List[Dict[str, Any]]) -> Dict[str, Any]:
    """Stage R5: Nontrivial Shared-Trunk Acquired-Function Preservation (ReLU Adam R2-selected lr)."""
    t0 = time.perf_counter()
    mon = ResourceMonitor("StageR5").start()
    append_exposure_ledger("StageR5_EVAL", "SHARED_VS_FROZEN_TRUNK_CONTINUITY", "EVAL", [s for _, s in EVAL_FAMILIES], "Running R5 A(1024) + 500 aging tasks + renewal x 120 eps")

    cfg = frozen["selected_configs"]["relu_adam"]
    if cfg["blocked"]:
        out = {"blocked": True, "reason": cfg["reason"]}
        mon_info = mon.stop()
        append_resource_ledger("StageR5_EVAL", time.perf_counter() - t0, mon_info, {"blocked": True})
        return out

    lr = float(cfg["lr"])
    branches = ("shared_trunk_adaptive", "frozen_trunk_comparator")
    r5_ep_rows: Dict[str, List[Dict[str, Any]]] = {b: [] for b in branches}
    r5_ren_rows: Dict[str, List[Dict[str, Any]]] = {"shared_selective_renewal": [], "shared_random_renewal": []}
    traj_sample: List[Dict[str, Any]] = []

    for fam, seed in EVAL_FAMILIES:
        for ep in range(EVAL_EPISODES_PER_FAM):
            # 1. Acquire Function A: 1,024 distinct public inputs = 128 batches of 8, eval on 128 queries
            base = NeuralLearner("EVAL", fam, seed, ep, "relu", "adam", lr, "r5_init", dual_head=True)
            Wt_A, vt_A, bt_A, sc_A = draw_normalized_teacher(Z_bank, "EVAL", fam, seed, ep, "r5_task_A")
            Z_A_train = sample_bounded_inputs(1024, fam, "EVAL", seed, ep, "r5_A_train", "inputs")
            y_A_train = eval_teacher(Z_A_train, Wt_A, vt_A, bt_A, sc_A)
            Z_A_q = sample_bounded_queries(128, fam, "EVAL", seed, ep, "r5_A_q", "queries")
            y_A_q = eval_teacher(Z_A_q, Wt_A, vt_A, bt_A, sc_A)

            # Novel final task B_novel for probe
            Wt_N, vt_N, bt_N, sc_N = draw_normalized_teacher(Z_bank, "EVAL", fam, seed, ep, "r5_novel")
            Z_N_sup = sample_bounded_inputs(32, fam, "EVAL", seed, ep, "r5_novel_sup", "inputs")
            y_N_sup = eval_teacher(Z_N_sup, Wt_N, vt_N, bt_N, sc_N)
            Z_N_q = sample_bounded_queries(64, fam, "EVAL", seed, ep, "r5_novel_q", "queries")
            y_N_q = eval_teacher(Z_N_q, Wt_N, vt_N, bt_N, sc_N)

            ok_A_train = True
            try:
                for b_i in range(128):
                    sl = slice(b_i * 8, (b_i + 1) * 8)
                    base.step_batch(Z_A_train[sl], y_A_train[sl], update_A_head=True)
                base.retain_public_support(Z_A_train, y_A_train, slot="A")  # final 32 charged!
            except StabilityViolation:
                ok_A_train = False

            y_A_q_init = base.forward_z(Z_A_q, head="A") if ok_A_train else np.zeros(128)
            init_A_mse = float(np.mean((y_A_q_init - y_A_q) ** 2)) if ok_A_train else STABILITY_MAX_VALUE
            acquired_A_ok = ok_A_train and (init_A_mse <= 0.10)

            # Fork exact acquired checkpoint & reset optimizer identically
            br_models: Dict[str, NeuralLearner] = {}
            for bname in branches:
                bm = base.clone()
                bm.reset_optimizer()
                bm.frozen_trunk = (bname == "frozen_trunk_comparator")
                br_models[bname] = bm

            last_act = None
            age_probes: Dict[str, Dict[int, Dict[str, float]]] = {b: {} for b in branches}

            for t_age in range(501):
                if t_age in (0, 100, 500):
                    for bname in branches:
                        bm = br_models[bname]
                        cl = bm.clone()
                        y_A_pre = cl.forward_z(Z_A_q, head="A") if cl.stable else np.zeros(128)
                        mse_A_pre = float(np.mean((y_A_pre - y_A_q) ** 2)) if cl.stable else STABILITY_MAX_VALUE
                        c_n, ok_n, _, anc_n = _probe_clone(cl, Z_N_sup, y_N_sup, Z_N_q, y_N_q)
                        y_A_post = cl.forward_z(Z_A_q, head="A") if ok_n else np.zeros(128)
                        mse_A_post = float(np.mean((y_A_post - y_A_q) ** 2)) if ok_n else STABILITY_MAX_VALUE
                        d_old_A = float(np.mean((y_A_post - y_A_q_init) ** 2)) if ok_n else STABILITY_MAX_VALUE
                        age_probes[bname][t_age] = {
                            "valid": ok_n,
                            "mse_A_pre": mse_A_pre, "mse_A_post": mse_A_post,
                            "d_old_A": d_old_A, "novel_k32_mse": c_n[32],
                            "anchor_drift": anc_n,
                        }

                if t_age == 500:
                    break
                Za = sample_bounded_inputs(8, fam, "EVAL", seed, ep, "r5_age_sup", f"t{t_age}")
                Wt_a, vt_a, bt_a, sc_a = draw_normalized_teacher(Z_bank, "EVAL", fam, seed, ep, f"r5_age_{t_age}")
                ya = eval_teacher(Za, Wt_a, vt_a, bt_a, sc_a)
                last_act = (Za, ya)
                for bname in branches:
                    bm = br_models[bname]
                    if bm.stable:
                        try:
                            bm.step_batch(Za, ya, update_A_head=False)
                            bm.retain_public_support(Za, ya, slot="active")
                        except StabilityViolation:
                            pass

            for bname in branches:
                p500 = age_probes[bname][500]
                a_deg = p500["mse_A_post"] - init_A_mse
                lsum = br_models[bname].ledger.summary()
                jp = bool(
                    ok_A_train and p500["valid"]
                    and init_A_mse <= 0.10
                    and p500["mse_A_post"] <= 0.10
                    and a_deg <= 0.02
                    and p500["d_old_A"] <= 0.02
                    and p500["novel_k32_mse"] <= 0.10
                    and math.isfinite(p500["anchor_drift"]) and p500["anchor_drift"] <= 1e-8
                    and lsum["violations"] == 0
                )
                row = {
                    "family": fam, "ep": ep,
                    "ok_A_train": ok_A_train, "acquired_A_ok": acquired_A_ok,
                    "init_A_mse": init_A_mse,
                    "age500_A_pre": p500["mse_A_pre"],
                    "age500_A_post": p500["mse_A_post"],
                    "A_deg": a_deg, "d_old_A": p500["d_old_A"],
                    "novel_k32_mse": p500["novel_k32_mse"],
                    "anchor_drift": p500["anchor_drift"],
                    "joint_pass": jp,
                    "persist_bytes": lsum["peak_persist_bytes"],
                    "peak_bytes": lsum["peak_bytes"],
                }
                r5_ep_rows[bname].append(row)
                if ep == 0:
                    traj_sample.append({"branch": bname, "family": fam, "ep": ep, "init_A_mse": round(init_A_mse, 5), "age500_A_post": round(p500["mse_A_post"], 5), "novel_k32_mse": round(p500["novel_k32_mse"], 5), "joint_pass": jp})
                raw_traj.append({"stage": "R5", "branch": bname, "family": fam, "seed": seed, "ep": ep, "init_A_mse": round(init_A_mse, 6), "age500_A_post": round(p500["mse_A_post"], 6), "d_old_A": round(p500["d_old_A"], 6), "novel_k32_mse": round(p500["novel_k32_mse"], 6), "anchor_drift": p500["anchor_drift"], "joint_pass": jp, "persist_bytes": lsum["peak_persist_bytes"], "peak_bytes": lsum["peak_bytes"]})

            # R5.5 Mandatory age-500 shared-trunk selective vs matched random renewal (authorized old head zeroing exception!)
            rng_tape = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "R5_renewal", "weight_tape"))
            new_w_vec = rng_tape.standard_normal(D_Z) / math.sqrt(D_Z)
            rand_u = int(np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "R5_renewal", "rand_uid")).integers(0, WIDTH_H))
            sh_base = br_models["shared_trunk_adaptive"]

            for rname in ("shared_selective_renewal", "shared_random_renewal"):
                cl = sh_base.clone()
                rolled_back = False
                if cl.stable and cl.ret_A_Z is not None and last_act is not None:
                    Za_l, ya_l = last_act
                    Z_comb = np.vstack([Za_l, cl.ret_A_Z])  # last 8 active + 32 retained A = 40 public!
                    H_c = np.abs(cl.features(Z_comb))
                    util_c = (np.abs(cl.v_A) + np.abs(cl.v)) * np.mean(H_c, axis=0)
                    uid = int(np.argmin(util_c)) if rname == "shared_selective_renewal" else rand_u

                    yA_sup_pre = cl.forward_z(cl.ret_A_Z, head="A")
                    mA_sup_pre = float(np.mean((yA_sup_pre - cl.ret_A_y) ** 2))
                    ya_sup_pre = cl.forward_z(Za_l, head="active")
                    ma_sup_pre = float(np.mean((ya_sup_pre - ya_l) ** 2))

                    bak = (cl.W[uid].copy(), float(cl.b[uid]), float(cl.v[uid]), float(cl.v_A[uid]), cl.mW[uid].copy(), cl.vW[uid].copy(), float(cl.mb[uid]), float(cl.vb[uid]), float(cl.mv[uid]), float(cl.vv[uid]))
                    cl.W[uid] = new_w_vec; cl.b[uid] = 0.0; cl.v[uid] = 0.0; cl.v_A[uid] = 0.0
                    cl.mW[uid] = 0.0; cl.vW[uid] = 0.0; cl.mb[uid] = 0.0; cl.vb[uid] = 0.0; cl.mv[uid] = 0.0; cl.vv[uid] = 0.0

                    yA_sup_p = cl.forward_z(cl.ret_A_Z, head="A")
                    ya_sup_p = cl.forward_z(Za_l, head="active")
                    chgA = float(np.mean((yA_sup_p - yA_sup_pre) ** 2))
                    chga = float(np.mean((ya_sup_p - ya_sup_pre) ** 2))
                    degA = float(np.mean((yA_sup_p - cl.ret_A_y) ** 2)) - mA_sup_pre
                    dega = float(np.mean((ya_sup_p - ya_l) ** 2)) - ma_sup_pre
                    if any((not math.isfinite(v)) for v in (chgA, chga, degA, dega)) or chgA > 0.02 or chga > 0.02 or degA > 0.02 or dega > 0.02:
                        cl.W[uid], cl.b[uid], cl.v[uid], cl.v_A[uid], cl.mW[uid], cl.vW[uid], cl.mb[uid], cl.vb[uid], cl.mv[uid], cl.vv[uid] = bak
                        rolled_back = True

                c_n, ok_n, _, anc_n = _probe_clone(cl, Z_N_sup, y_N_sup, Z_N_q, y_N_q)
                y_A_post = cl.forward_z(Z_A_q, head="A") if ok_n else np.zeros(128)
                mse_A_post = float(np.mean((y_A_post - y_A_q) ** 2)) if ok_n else STABILITY_MAX_VALUE
                d_old_A = float(np.mean((y_A_post - y_A_q_init) ** 2)) if ok_n else STABILITY_MAX_VALUE
                jp_r = bool(ok_n and init_A_mse <= 0.10 and mse_A_post <= 0.10 and (mse_A_post - init_A_mse) <= 0.02 and d_old_A <= 0.02 and c_n[32] <= 0.10 and anc_n <= 1e-8)
                r5_ren_rows[rname].append({"family": fam, "ep": ep, "rolled_back": rolled_back, "novel_k32_mse": c_n[32], "mse_A_post": mse_A_post, "d_old_A": d_old_A, "joint_pass": jp_r})

    write_jsonl(EXP_ROOT / "NONTRIVIAL-PRESERVATION-TRAJECTORIES.jsonl", traj_sample)

    # Summarize R5 (unconditional ALL 120 + conditional on initial A <= 0.10 separately!)
    r5_sum: Dict[str, Any] = {"lr": lr, "branches": {}, "renewals": {}}
    for bname, rows in r5_ep_rows.items():
        fam_js = {f: round(float(np.mean([1.0 if r["joint_pass"] else 0.0 for r in rows if r["family"] == f])), 4) for f, _ in EVAL_FAMILIES}
        cond_rows = [r for r in rows if r["acquired_A_ok"]]
        r5_sum["branches"][bname] = {
            "A_initial_acquire_rate": round(sum(1 for r in rows if r["acquired_A_ok"]) / len(rows), 4),
            "unconditional_joint_success": round(float(np.mean([1.0 if r["joint_pass"] else 0.0 for r in rows])), 4),
            "per_family_joint_success": fam_js,
            "conditional_joint_success_given_A": round(float(np.mean([1.0 if r["joint_pass"] else 0.0 for r in cond_rows])), 4) if cond_rows else 0.0,
            "init_A_mse_mean": round(float(np.mean([r["init_A_mse"] for r in rows])), 6),
            "age500_A_pre_mean": round(float(np.mean([r["age500_A_pre"] for r in rows])), 6),
            "age500_A_post_mean": round(float(np.mean([r["age500_A_post"] for r in rows])), 6),
            "A_deg_stats": paired_family_stats([r["A_deg"] for r in rows]),
            "d_old_A_stats": paired_family_stats([r["d_old_A"] for r in rows]),
            "novel_k32_stats": paired_family_stats([r["novel_k32_mse"] for r in rows]),
            "max_anchor_drift": float(max(r["anchor_drift"] for r in rows if math.isfinite(r["anchor_drift"]))),
            "persist_bytes": max(r["persist_bytes"] for r in rows),
            "peak_bytes": max(r["peak_bytes"] for r in rows),
        }
    for rname, rows in r5_ren_rows.items():
        r5_sum["renewals"][rname] = {
            "rollbacks": sum(1 for r in rows if r["rolled_back"]),
            "unconditional_joint_success": round(float(np.mean([1.0 if r["joint_pass"] else 0.0 for r in rows])), 4),
            "age500_A_post_mean": round(float(np.mean([r["mse_A_post"] for r in rows])), 6),
            "d_old_A_mean": round(float(np.mean([r["d_old_A"] for r in rows])), 6),
            "novel_k32_mean": round(float(np.mean([r["novel_k32_mse"] for r in rows])), 6),
        }

    sh = r5_sum["branches"]["shared_trunk_adaptive"]
    fr = r5_sum["branches"]["frozen_trunk_comparator"]
    r5_sum["gate_r_d_shared_target_met"] = bool(sh["unconditional_joint_success"] >= 0.90 and min(sh["per_family_joint_success"].values()) >= 0.80)
    r5_sum["gate_r_d_frozen_target_met"] = bool(fr["unconditional_joint_success"] >= 0.90 and min(fr["per_family_joint_success"].values()) >= 0.80)

    mon_info = mon.stop()
    append_resource_ledger("StageR5_EVAL", time.perf_counter() - t0, mon_info, {"sh_joint": sh["unconditional_joint_success"], "fr_joint": fr["unconditional_joint_success"]})
    return r5_sum


def main() -> None:
    frozen = json.loads((EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json").read_text(encoding="utf-8"))
    env = enforce_cpu_priority_and_limits()
    Z_bank = build_normalization_bank()
    raw_traj: List[Dict[str, Any]] = []

    r3_out, r4_out = run_r3_and_r4(frozen, Z_bank, raw_traj)
    r5_out = run_r5_preservation(frozen, Z_bank, raw_traj)

    gz_count = write_jsonl_gz(EXP_ROOT / "RAW-TRAJECTORIES.jsonl.gz", raw_traj)
    update_results_section("stage_r3", r3_out)
    update_results_section("stage_r4", r4_out)
    update_results_section("stage_r5", r5_out)
    update_results_section("raw_trajectory_rows", gz_count)

    # Write Stage R3, R4, R5 Markdown Atlases
    r3_lines = [
        "# LEARNING AGE ATLAS (`Stage R3 · ReLU & tanh x SGD & Adam`)",
        "",
        "| Cell | lr | Fails | Age 0 Term MSE | Age 500 Term MSE | 500-0 Diff (df=4 CI) | AULC Diff | Mean Inact (0->500) | Gate R-B Classification |",
        "|---|---:|---:|---:|---:|---|---:|---|---|",
    ]
    for ck, cd in r3_out["cells"].items():
        if cd.get("blocked"):
            r3_lines.append(f"| {ck} | - | - | - | - | - | - | - | BLOCKED |")
            continue
        a0 = cd["ages"]["0"]; a5 = cd["ages"]["500"]; dg = cd["age500_vs_age0_terminal_diff"]
        dg_s = f"{dg['mean']:+.5f} `[{dg['family_t_ci_low']:+.5f},{dg['family_t_ci_high']:+.5f}]`" if "mean" in dg else f"INVALIDATED ({dg['invalidated_by_failures']})"
        r3_lines.append(f"| {ck} | {cd['lr']} | {cd['total_failures']} | {a0['terminal_mse_stats']['mean']:.5f} | {a5['terminal_mse_stats']['mean']:.5f} | {dg_s} | {cd['age500_vs_age0_aulc_diff']['mean']:+.5f} | {a0['mean_inactive_frac']} -> {a5['mean_inactive_frac']} | **{cd['gate_r_b_classification']}** |")
    (EXP_ROOT / "LEARNING-AGE-ATLAS.md").write_text("\n".join(r3_lines) + "\n", encoding="utf-8")

    hd_lines = ["# INITIAL COMPETENCE AND HEADROOM (`Stage R3.7–R3.8`)", "", "| Cell | Age | Init MSE | Term MSE | Abs Gain | Rep Ridge K=32 (0/500) | Strata Counts (`[0,.5)`, `[.5,1)`, `[1,2)`, `[2,inf)`) |", "|---|---:|---:|---:|---:|---:|---|"]
    for ck, cd in r3_out["cells"].items():
        if cd.get("blocked"): continue
        for ag in ("0", "10", "100", "500"):
            ad = cd["ages"][ag]
            rg = f"{ad['rep_ridge_k32_mse']:.5f}" if ad["rep_ridge_k32_mse"] is not None else "-"
            st = [ad["strata_counts"][k] for k in ("[0,0.5)", "[0.5,1)", "[1,2)", "[2,inf)")]
            hd_lines.append(f"| {ck} | {ag} | {ad['init_mse_stats']['mean']:.5f} | {ad['terminal_mse_stats']['mean']:.5f} | {ad['mean_abs_gain']:+.5f} | {rg} | {st} |")
    (EXP_ROOT / "INITIAL-COMPETENCE-AND-HEADROOM.md").write_text("\n".join(hd_lines) + "\n", encoding="utf-8")

    r4_lines = ["# CAUSAL PLASTICITY RESTORATION ATLAS (`Stage R4 · Age 500 Clones`)", "", "| Cell | Arm | Fresh K=32 MSE | Gain vs Native | D_old Imm | Rollbacks | Gate R-C |", "|---|---|---:|---:|---:|---:|:---:|"]
    for ck, cd in r4_out.items():
        if cd.get("blocked"): continue
        for arm in ("native", "sham", "opt_reset", "selective_renewal", "random_renewal", "full_reset_diag"):
            ad = cd[arm]
            gc = str(cd["gate_r_c_qualified_restoration"]) if arm == "selective_renewal" else "-"
            r4_lines.append(f"| {ck} | {arm} | {ad['fresh_k32_stats']['mean']:.5f} | {ad['vs_native_gain_stats']['mean']:+.5f} | {ad['d_old_imm_stats']['mean']:.5f} | {ad['rollbacks']} | {gc} |")
    (EXP_ROOT / "CAUSAL-PLASTICITY-RESTORATION-ATLAS.md").write_text("\n".join(r4_lines) + "\n", encoding="utf-8")

    if not r5_out.get("blocked"):
        sh = r5_out["branches"]["shared_trunk_adaptive"]; fr = r5_out["branches"]["frozen_trunk_comparator"]
        (EXP_ROOT / "ACQUIRED-FUNCTION-CONTINUITY-ATLAS.md").write_text("\n".join([
            "# ACQUIRED FUNCTION CONTINUITY ATLAS (`Stage R5 · Shared vs Frozen Trunk`)", "",
            f"- **Initial A Acquisition Rate (`MSE<=0.10`):** `{sh['A_initial_acquire_rate']:.4f}` (mean `init_A_mse={sh['init_A_mse_mean']:.5f}`)",
            f"- **Unconditional Joint Continuity (`120` eps):** Shared Adaptive `{sh['unconditional_joint_success']:.4f}` (`target>=0.90`: `{r5_out['gate_r_d_shared_target_met']}`) vs Frozen Trunk `{fr['unconditional_joint_success']:.4f}` (`target>=0.90`: `{r5_out['gate_r_d_frozen_target_met']}`)",
            f"- **Conditional Joint Given Initial A (`MSE<=0.10`):** Shared `{sh['conditional_joint_success_given_A']:.4f}` vs Frozen `{fr['conditional_joint_success_given_A']:.4f}`",
        ]) + "\n", encoding="utf-8")
        (EXP_ROOT / "SHARED-VERSUS-FROZEN-TRUNK-REPORT.md").write_text("\n".join([
            "# SHARED VERSUS FROZEN TRUNK REPORT (`Stage R5`)", "",
            "| Arm / Renewal | Uncond Joint | Cond Joint | Age500 A Post MSE | D_old A | Novel K=32 MSE | Rollbacks | Persist / Peak B |",
            "|---|---:|---:|---:|---:|---:|---:|---|",
            f"| shared_trunk_adaptive | {sh['unconditional_joint_success']:.4f} | {sh['conditional_joint_success_given_A']:.4f} | {sh['age500_A_post_mean']:.5f} | {sh['d_old_A_stats']['mean']:.5f} | {sh['novel_k32_stats']['mean']:.5f} | 0 | {sh['persist_bytes']}/{sh['peak_bytes']} |",
            f"| frozen_trunk_comparator | {fr['unconditional_joint_success']:.4f} | {fr['conditional_joint_success_given_A']:.4f} | {fr['age500_A_post_mean']:.5f} | {fr['d_old_A_stats']['mean']:.5f} | {fr['novel_k32_stats']['mean']:.5f} | 0 | {fr['persist_bytes']}/{fr['peak_bytes']} |",
            *[f"| {rn} | {rd['unconditional_joint_success']:.4f} | - | {rd['age500_A_post_mean']:.5f} | {rd['d_old_A_mean']:.5f} | {rd['novel_k32_mean']:.5f} | {rd['rollbacks']} | - |" for rn, rd in r5_out["renewals"].items()],
        ]) + "\n", encoding="utf-8")

    print(json.dumps({
        "r3_classes": {k: v.get("gate_r_b_classification") for k, v in r3_out["cells"].items()},
        "r3_failures": r3_out["total_failures"],
        "r4_gate_c": {k: v.get("gate_r_c_qualified_restoration") for k, v in r4_out.items()},
        "r5_shared_joint": None if r5_out.get("blocked") else r5_out["branches"]["shared_trunk_adaptive"]["unconditional_joint_success"],
        "r5_frozen_joint": None if r5_out.get("blocked") else r5_out["branches"]["frozen_trunk_comparator"]["unconditional_joint_success"],
        "raw_traj_rows": gz_count,
    }, indent=2))


if __name__ == "__main__":
    main()
