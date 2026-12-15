#!/usr/bin/env python3
"""Immutable BANK-FORGE-JEV-C1 Confirmatory Scorer & Adjudication Library.

Pure evaluation and adjudication logic:
- Verifies frozen bundle SHA-256 custody integrity before scoring.
- Enforces zero opposite-fold / train-eval host overlap.
- Computes exact cohort metrics, dose-and-coverage-matched random comparators,
  honest computational expenditure, and paired host-cluster statistics.
- Reconciles cohort utility differences with paired host-cluster differences (< 1e-9).
- Guards against zero-positive NLL-catastrophe discrimination claims.
"""
from __future__ import annotations

import hashlib
import json
import math
from collections import defaultdict
from pathlib import Path
from typing import Any

import numpy as np


class CustodyTamperError(RuntimeError):
    """Raised when a frozen policy bundle or scorecard SHA-256 mismatches."""


class OppositeFoldLeakageError(RuntimeError):
    """Raised when a host appears across train/tune and evaluation partitions."""


class EstimandReconciliationError(RuntimeError):
    """Raised when cohort utility delta diverges from weighted host-cluster delta."""


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_custody_hashes(
    scorecard: dict[str, Any],
    bundle_path: Path,
    bundle_pt_path: Path | None = None,
) -> dict[str, str]:
    actual_bundle_sha = sha256_file(bundle_path)
    expected_bundle_sha = scorecard["custody_bindings"]["frozen_bundle_json_sha256"]
    if actual_bundle_sha != expected_bundle_sha:
        raise CustodyTamperError(
            f"Frozen bundle SHA-256 mismatch: expected {expected_bundle_sha}, got {actual_bundle_sha}"
        )
    out = {"frozen_bundle_json_sha256": actual_bundle_sha}
    if bundle_pt_path is not None:
        actual_pt_sha = sha256_file(bundle_pt_path)
        expected_pt_sha = scorecard["custody_bindings"]["frozen_bundle_pt_sha256"]
        if actual_pt_sha != expected_pt_sha:
            raise CustodyTamperError(
                f"Frozen bundle weights SHA-256 mismatch: expected {expected_pt_sha}, got {actual_pt_sha}"
            )
        out["frozen_bundle_pt_sha256"] = actual_pt_sha
    return out


def verify_zero_opposite_fold_leakage(
    train_hosts: set[str],
    eval_hosts_by_fold: dict[str, set[str]],
) -> None:
    all_eval = set().union(*eval_hosts_by_fold.values()) if eval_hosts_by_fold else set()
    overlap = train_hosts & all_eval
    if overlap:
        raise OppositeFoldLeakageError(
            f"Train/eval host leakage detected ({len(overlap)} shared hosts): {sorted(overlap)[:5]}"
        )


def verify_partition_disjointness(
    tr_hosts: set[str],
    te_hosts: set[str],
    context: str = "",
) -> None:
    overlap = tr_hosts & te_hosts
    if overlap:
        raise OppositeFoldLeakageError(
            f"Opposite-fold / host-partition leakage in {context}: {sorted(overlap)[:5]}"
        )


def compute_action_utility(row: dict[str, Any] | None, wc: float, wg: float = 1.0, wr: float = 1.0) -> dict[str, float]:
    """Registered Space-3 behavioral utility (expenditure E disclosed separately, w_e = 0)."""
    if row is None:
        return {
            "G": 0.0,
            "C": 0.0,
            "R": 0.0,
            "U": 0.0,
            "dSn": 0.0,
            "dNLL": 0.0,
            "dAcc": 0.0,
            "cat_Sn": 0.0,
            "cat_nll": 0.0,
        }
    t = row["targets"]
    f = row["features"]
    d_sn = float(t["target_delta_norm_margin"])
    d_nll = float(t["target_delta_nll"])
    d_acc = float(t["target_delta_decision_acc"])
    cat_sn = float(t.get("target_cat_Sn", int(d_sn < -0.05)))
    cat_nll = float(t.get("target_cat_nll", int(d_nll > 0.05)))
    cat_u = float(t.get("target_cat_Sn_or_nll", int((cat_sn > 0.5) or (cat_nll > 0.5))))

    sfg = f.get("src_fit_gain_norm")
    sfn = f.get("src_fit_nll_delta")
    ret_pen = 0.0
    if sfg is not None:
        ret_pen += max(0.0, -float(sfg)) / 0.10
    if sfn is not None:
        ret_pen += max(0.0, float(sfn)) / 0.05

    G = d_sn / 0.10
    U = wg * G - wc * cat_u - wr * ret_pen
    return {
        "G": G,
        "C": cat_u,
        "R": ret_pen,
        "U": U,
        "dSn": d_sn,
        "dNLL": d_nll,
        "dAcc": d_acc,
        "cat_Sn": cat_sn,
        "cat_nll": cat_nll,
    }


def _normal_cdf(x: float) -> float:
    return 0.5 * (1.0 + math.erf(x / math.sqrt(2.0)))


def paired_host_cluster_test(
    units: list[tuple[str, str]],
    u_arm: np.ndarray,
    u_comp: np.ndarray,
    weight_mode: str = "fold_weighted",
    n_boot: int = 4000,
    seed: int = 2026,
    shrink_factor: float = 1.0,
    sim_n_hosts: int | None = None,
) -> dict[str, Any]:
    """Exact paired host-cluster inference.
    - weight_mode='fold_weighted': host weight w_h = n_folds(h) / len(units), so
      weighted mean over hosts equals unit mean(u_arm - u_comp) identically!
    - weight_mode='balanced_twofold': unweighted mean over hosts (all hosts must have
      identical fold count, guaranteeing exact equality with unit mean!).
    """
    n_u = len(units)
    by_host: dict[str, list[float]] = defaultdict(list)
    for i, (_f, h) in enumerate(units):
        by_host[h].append(float(u_arm[i] - u_comp[i]))
    hosts = sorted(by_host.keys())
    n_h = len(hosts)
    counts = np.array([len(by_host[h]) for h in hosts], dtype=np.float64)
    if weight_mode == "balanced_twofold":
        assert np.all(counts == counts[0]), "balanced_twofold requires equal fold counts per host"
        w = np.full(n_h, 1.0 / n_h, dtype=np.float64)
    elif weight_mode == "fold_weighted":
        w = counts / float(n_u)
    elif weight_mode == "unweighted":
        w = np.full(n_h, 1.0 / n_h, dtype=np.float64)
    else:
        raise ValueError(f"Unknown weight_mode: {weight_mode}")

    d_host = np.array([float(np.mean(by_host[h])) for h in hosts], dtype=np.float64)
    raw_unit_diff = float(np.mean(u_arm - u_comp))
    mean_d = float(np.sum(w * d_host))
    reconcile_err = abs(mean_d - raw_unit_diff)
    if weight_mode in ("balanced_twofold", "fold_weighted") and reconcile_err > 1e-9:
        raise EstimandReconciliationError(
            f"Estimand mismatch under {weight_mode}: host_mean={mean_d}, unit_mean={raw_unit_diff}"
        )

    # Effective weighted variance across clusters
    var_w = float(np.sum(w * (d_host - mean_d) ** 2) * (n_h / max(1, n_h - 1)))
    sd_d = math.sqrt(max(0.0, var_w))
    dz = (mean_d * shrink_factor) / sd_d if sd_d > 1e-12 else 0.0

    z_crit = 1.959963984540054  # one-sided alpha = 0.025
    target_n = sim_n_hosts if sim_n_hosts is not None else n_h
    ana_pwr = _normal_cdf(dz * math.sqrt(float(target_n)) - z_crit) if dz != 0.0 else 0.025

    # Resample clusters proportional to 1/n_h with host weights w_i normalized inside replicate
    # Shift mean by (shrink_factor - 1.0) * mean_d for conservative shrinkage power simulation
    shifted_d = d_host + (shrink_factor - 1.0) * mean_d
    rng = np.random.default_rng(seed)
    idx_obs = rng.integers(0, n_h, size=(n_boot, n_h))
    w_s = w[idx_obs]
    w_norm = w_s / np.sum(w_s, axis=1, keepdims=True)
    means_obs = np.sum(w_norm * shifted_d[idx_obs], axis=1)
    p_one_sided = float(np.mean(means_obs <= 0.0))

    if target_n == n_h:
        idx_sim, m_sim, w_sim_norm = idx_obs, means_obs, w_norm
    else:
        idx_sim = rng.integers(0, n_h, size=(n_boot, target_n))
        w_ss = w[idx_sim]
        w_sim_norm = w_ss / np.sum(w_ss, axis=1, keepdims=True)
        m_sim = np.sum(w_sim_norm * shifted_d[idx_sim], axis=1)
    var_sim = np.sum(w_sim_norm * (shifted_d[idx_sim] - m_sim[:, None]) ** 2, axis=1) * (target_n / max(1, target_n - 1))
    se_sim = np.sqrt(np.maximum(var_sim, 0.0) / float(target_n))
    t_crit = 1.97882 if target_n >= 128 else 1.99834
    with np.errstate(divide="ignore", invalid="ignore"):
        t_vals = np.where(se_sim > 1e-12, m_sim / se_sim, 0.0)
    boot_pwr = float(np.mean(t_vals > t_crit))

    return {
        "n_unique_hosts": n_h,
        "weight_mode": weight_mode,
        "shrink_factor": shrink_factor,
        "sim_n_hosts": target_n,
        "mean_delta_u": round(mean_d * shrink_factor, 6),
        "raw_unit_delta_u": round(raw_unit_diff, 6),
        "estimand_reconciliation_abs_err": float(f"{reconcile_err:.2e}"),
        "sd_host_cluster": round(sd_d, 4),
        "effect_size_dz": round(dz, 4),
        "ci95_host_cluster": [round(float(np.percentile(means_obs, 2.5)), 4), round(float(np.percentile(means_obs, 97.5)), 4)],
        "one_sided_boot_p": round(p_one_sided, 4),
        "analytic_power": round(ana_pwr, 4),
        "cluster_boot_power": round(boot_pwr, 4),
    }


def score_confirmatory_cohort(
    records_by_action: dict[str, list[dict[str, Any]]],
    arm_actions: dict[str, list[str]],
    arm_probed_flags: dict[str, list[bool]] | None,
    arm_costs: dict[str, dict[str, float]],
    scorecard: dict[str, Any],
    bundle_path: Path,
    bundle_pt_path: Path | None = None,
    train_hosts: set[str] | None = None,
    weight_mode: str = "balanced_twofold",
    n_boot: int = 2000,
    cat_nll_auroc_candidate: float | None = None,
) -> dict[str, Any]:
    """Full pre-registered confirmatory adjudication on a cohort table."""
    custody = verify_custody_hashes(scorecard, bundle_path, bundle_pt_path=bundle_pt_path)

    ref_act = "Dose-0.50"
    ref_rows = records_by_action[ref_act]
    units = [(r["fold"], r["recipient_host"]) for r in ref_rows]
    n = len(units)
    eval_by_fold: dict[str, set[str]] = defaultdict(set)
    for f, h in units:
        eval_by_fold[f].add(h)
    if train_hosts is not None:
        verify_zero_opposite_fold_leakage(train_hosts, eval_by_fold)

    primary_arm = scorecard["primary_policy_arm"]
    regimes = [
        ("primary_wc5", float(scorecard["primary_regime"]["w_c"]), float(scorecard["primary_regime"]["w_g"]), float(scorecard["primary_regime"]["w_r"])),
        ("secondary_wc2", float(scorecard["secondary_regime"]["w_c"]), float(scorecard["secondary_regime"]["w_g"]), float(scorecard["secondary_regime"]["w_r"])),
        ("diagnostic_wc10", float(scorecard["diagnostic_regime"]["w_c"]), float(scorecard["diagnostic_regime"]["w_g"]), float(scorecard["diagnostic_regime"]["w_r"])),
    ]

    # Guard against zero-positive NLL-catastrophe discrimination claims
    n_pos_nll_total = int(
        sum(
            r["targets"].get("target_cat_nll", int(r["targets"]["target_delta_nll"] > 0.05))
            for act in ("Dose-0.50", "Dose-1.00")
            for r in records_by_action[act]
        )
    )
    nll_guard = {
        "n_pos_cat_nll_events": n_pos_nll_total,
        "cat_nll_auroc": cat_nll_auroc_candidate if n_pos_nll_total > 0 else None,
        "nll_catastrophe_discrimination_claim_permitted": n_pos_nll_total > 0,
    }

    regime_reports: dict[str, Any] = {}
    for rname, wc, wg, wr in regimes:
        arm_metrics: dict[str, Any] = {}
        arm_u: dict[str, np.ndarray] = {}
        for aname, acts in arm_actions.items():
            assert len(acts) == n, f"Length mismatch on arm {aname}"
            u_vec = np.zeros(n, dtype=np.float64)
            gs, cs, c_sn, c_nll, rs, dsns, dnlls, daccs = [], [], [], [], [], [], [], []
            cnt: dict[str, int] = defaultdict(int)
            for i in range(n):
                act = acts[i]
                cnt[act] += 1
                row = None if act == "Abstain" else records_by_action[act][i]
                m = compute_action_utility(row, wc=wc, wg=wg, wr=wr)
                u_vec[i] = m["U"]
                gs.append(m["G"])
                cs.append(m["C"])
                c_sn.append(m["cat_Sn"])
                c_nll.append(m["cat_nll"])
                rs.append(m["R"])
                dsns.append(m["dSn"])
                dnlls.append(m["dNLL"])
                daccs.append(m["dAcc"])
            cov = 1.0 - (cnt["Abstain"] / max(1, n))
            arm_u[aname] = u_vec
            arm_metrics[aname] = {
                "coverage": round(cov, 4),
                "action_counts": dict(sorted(cnt.items())),
                "mean_utility": round(float(np.mean(u_vec)), 6),
                "mean_G": round(float(np.mean(gs)), 4),
                "cat_rate_cohort": round(float(np.mean(cs)), 4),
                "cat_Sn_rate_cohort": round(float(np.mean(c_sn)), 4),
                "cat_nll_rate_cohort": round(float(np.mean(c_nll)), 4),
                "mean_R": round(float(np.mean(rs)), 4),
                "mean_dSn": round(float(np.mean(dsns)), 6),
                "mean_dNLL": round(float(np.mean(dnlls)), 6),
                "mean_dAcc_pp": round(float(np.mean(daccs)) * 100.0, 4),
                "expenditure_ms_per_host": arm_costs.get(aname, {}),
                "stage_b_probe_rate": round(float(np.mean(arm_probed_flags[aname])), 4) if (arm_probed_flags and aname in arm_probed_flags) else None,
            }

        # Exact dose-allocation & coverage matched Arm C (zero outcome access)
        p_acts = arm_actions[primary_arm]
        p_050 = sum(1 for a in p_acts if a == "Dose-0.50") / max(1, n)
        p_100 = sum(1 for a in p_acts if a == "Dose-1.00") / max(1, n)
        u_d050 = arm_u["Arm_B_Always_D050"]
        u_d100 = arm_u["Arm_B2_Always_D100"]
        u_c = p_050 * u_d050 + p_100 * u_d100
        arm_u["Arm_C_DoseMatchedRandom"] = u_c
        b_m = arm_metrics["Arm_B_Always_D050"]
        b2_m = arm_metrics["Arm_B2_Always_D100"]
        arm_metrics["Arm_C_DoseMatchedRandom"] = {
            "coverage": round(p_050 + p_100, 4),
            "expected_dose_fractions": {"Abstain": round(1.0 - p_050 - p_100, 4), "Dose-0.50": round(p_050, 4), "Dose-1.00": round(p_100, 4)},
            "mean_utility": round(float(np.mean(u_c)), 6),
            "cat_rate_cohort": round(p_050 * b_m["cat_rate_cohort"] + p_100 * b2_m["cat_rate_cohort"], 4),
            "mean_dSn": round(p_050 * b_m["mean_dSn"] + p_100 * b2_m["mean_dSn"], 6),
            "mean_dNLL": round(p_050 * b_m["mean_dNLL"] + p_100 * b2_m["mean_dNLL"], 6),
            "mean_dAcc_pp": round(p_050 * b_m["mean_dAcc_pp"] + p_100 * b2_m["mean_dAcc_pp"], 4),
        }

        paired = {}
        for comp_name in ("Arm_B_Always_D050", "Arm_B2_Always_D100", "Arm_C_DoseMatchedRandom", "Arm_D_RecMargin", "Arm_E1_StageA_WeakStratum", "Arm_E2_StageB_SrcFitNLL"):
            if comp_name in arm_u:
                paired[comp_name] = paired_host_cluster_test(
                    units, arm_u[primary_arm], arm_u[comp_name], weight_mode=weight_mode, n_boot=n_boot, seed=2026
                )

        # Adjudicate Rung 1 & Rung 2 pass/fail clauses on primary arm
        pm = arm_metrics[primary_arm]
        g_cov = pm["coverage"] >= float(scorecard["guardrails"]["min_coverage"])
        g_dsn = pm["mean_dSn"] > float(scorecard["guardrails"]["min_mean_dSn"])
        g_dnll = pm["mean_dNLL"] <= float(scorecard["guardrails"]["max_mean_dNLL"])
        g_dacc = pm["mean_dAcc_pp"] >= float(scorecard["guardrails"]["min_mean_dAcc_pp"])
        g_cat = pm["cat_Sn_rate_cohort"] < arm_metrics["Arm_B_Always_D050"]["cat_Sn_rate_cohort"]
        guardrails_pass = bool(g_cov and g_dsn and g_dnll and g_dacc and g_cat)

        alpha = float(scorecard["alpha_one_sided"])
        r1_b = paired["Arm_B_Always_D050"]["mean_delta_u"] > 0.0 and paired["Arm_B_Always_D050"]["one_sided_boot_p"] < alpha
        r1_c = paired["Arm_C_DoseMatchedRandom"]["mean_delta_u"] > 0.0 and paired["Arm_C_DoseMatchedRandom"]["one_sided_boot_p"] < alpha
        rung1_pass = bool(guardrails_pass and r1_b and r1_c)

        r2_d = paired["Arm_D_RecMargin"]["mean_delta_u"] > 0.0 and paired["Arm_D_RecMargin"]["one_sided_boot_p"] < alpha
        rung2_pass = bool(rung1_pass and r2_d)

        regime_reports[rname] = {
            "weights": {"w_g": wg, "w_c": wc, "w_r": wr},
            "arms": arm_metrics,
            "paired_vs_primary": paired,
            "adjudication": {
                "guardrails": {
                    "min_coverage_pass": g_cov,
                    "positive_mean_dSn_pass": g_dsn,
                    "nonregressive_mean_dNLL_pass": g_dnll,
                    "bounded_mean_dAcc_pass": g_dacc,
                    "strict_cat_Sn_reduction_vs_ArmB_pass": g_cat,
                    "all_guardrails_pass": guardrails_pass,
                },
                "rung1_vs_Always_and_DoseMatchedRandom": {"vs_B_pass": r1_b, "vs_C_pass": r1_c, "rung1_pass": rung1_pass},
                "rung2_vs_ArmD_RecMargin_conditional": {"vs_D_pass": r2_d, "rung2_pass": rung2_pass},
            },
        }

    return {
        "custody": custody,
        "weight_mode": weight_mode,
        "n_units": n,
        "n_unique_hosts": len({h for _, h in units}),
        "nll_catastrophe_guard": nll_guard,
        "regimes": regime_reports,
    }
