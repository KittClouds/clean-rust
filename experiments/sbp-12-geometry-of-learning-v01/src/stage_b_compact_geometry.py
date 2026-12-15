"""Stage B for FIREFLY XIV / SBP-12: Conditioning and Compact Learning Geometry (16-cell matrix x 120 paired episodes + 5 resource tiers)."""
from __future__ import annotations

import json
import math
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from sbp12_common import (
    DEV_EPISODES_PER_SEED,
    DEV_SEEDS,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXP_ROOT,
    PRIMARY_PEAK_CAP,
    PRIMARY_PERSIST_CAP,
    RESOURCE_TIERS,
    ResourceMonitor,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    build_spectrum,
    enforce_cpu_priority_and_limits,
    paired_family_stats,
    rotation_matrix,
    safe_rel_gain,
    sha256_seed,
    update_results_section,
    write_json_checked,
    write_jsonl,
)
from sbp12_learners import (
    AdaGradLearner,
    BlockRidgeLearner,
    BoundedReplayCGLearner,
    CompactLearner,
    DCFDLearner,
    DCFDMetricProjLearner,
    DiagRidgeLearner,
    FrozenZeroLearner,
    NLMSLearner,
    OracleKnownQLearner,
    PackedExactRLSLearner,
    PlainFDLearner,
)


@dataclass(frozen=True)
class StageBCell:
    cell_id: str
    d: int
    kappa: float
    rotated: bool
    spectrum: str  # "spiked" | "geometric"
    K: int
    is_primary: bool = False


STAGE_B_CELLS: Tuple[StageBCell, ...] = (
    StageBCell("B01_d32_diag_k10_K64", 32, 10.0, False, "spiked", 64),
    StageBCell("B02_d32_rot_k10_K64", 32, 10.0, True, "spiked", 64),
    StageBCell("B03_d32_diag_k100_K64", 32, 100.0, False, "spiked", 64),
    StageBCell("B04_d32_rot_k100_K64", 32, 100.0, True, "spiked", 64),
    StageBCell("B05_d64_diag_k10_K128", 64, 10.0, False, "spiked", 128),
    StageBCell("B06_d64_rot_k10_K128", 64, 10.0, True, "spiked", 128),
    StageBCell("B07_d64_diag_k100_K128", 64, 100.0, False, "spiked", 128),
    StageBCell("B08_d64_rot_k100_K128", 64, 100.0, True, "spiked", 128, is_primary=True),
    StageBCell("B09_d64_rot_k100_K32", 64, 100.0, True, "spiked", 32),
    StageBCell("B10_d64_rot_k100_K64", 64, 100.0, True, "spiked", 64),
    StageBCell("B11_d64_rot_k100_K256", 64, 100.0, True, "spiked", 256),
    StageBCell("B12_d8_rot_k100_K16", 8, 100.0, True, "spiked", 16),
    StageBCell("B13_d16_rot_k100_K32", 16, 100.0, True, "spiked", 32),
    StageBCell("B14_d64_rot_geom_k100_K128", 64, 100.0, True, "geometric", 128),
    StageBCell("B15_d64_rot_iso_k1_K128", 64, 1.0, True, "spiked", 128),
    StageBCell("B16_d64_rot_spiked_k1000_K128", 64, 1000.0, True, "spiked", 128),
)


def generate_stage_b_episode(
    split: str,
    family: str,
    seed: int,
    ep: int,
    d: int,
    kappa: float,
    rotated: bool,
    spectrum_mode: str,
    K: int,
) -> Dict[str, Any]:
    """Deterministic paired latent-tape episode sharing z, u across diagonal/rotated & K prefixes."""
    lam = build_spectrum(d, kappa, spectrum_mode)
    sqrt_lam = np.sqrt(lam)
    Q = rotation_matrix(d, split, family, seed, ep, f"stageB_d{d}") if rotated else np.eye(d, dtype=np.float64)

    rng_u = np.random.default_rng(sha256_seed(split, family, seed, ep, f"stageB_d{d}", "target_u"))
    u = rng_u.standard_normal(d) / math.sqrt(d)
    w_true = Q @ u

    # Support latent Z generated up to K_max=4*d so prefixes K=d/2, d, 2d, 4d align strictly
    k_max = max(K, 4 * d)
    rng_z = np.random.default_rng(sha256_seed(split, family, seed, ep, f"stageB_d{d}", "support_z"))
    Z_all = rng_z.standard_normal((k_max, d))
    Z = Z_all[:K]
    X = (Z * sqrt_lam[None, :]) @ Q.T
    y = X @ w_true

    # Queries: 128 isotropic N(0, I) mapped Q (E y^2 = E ||u||^2 = 1) + 128 matched support distribution
    rng_q = np.random.default_rng(sha256_seed(split, family, seed, ep, f"stageB_d{d}", "queries"))
    Q_iso = rng_q.standard_normal((128, d)) @ Q.T
    yq_iso = Q_iso @ w_true
    Q_matched = (rng_q.standard_normal((128, d)) * sqrt_lam[None, :]) @ Q.T
    yq_matched = Q_matched @ w_true

    return {
        "Q": Q,
        "lam": lam,
        "w_true": w_true,
        "X": X,
        "y": y,
        "Q_iso": Q_iso,
        "yq_iso": yq_iso,
        "Q_matched": Q_matched,
        "yq_matched": yq_matched,
    }


def make_learner(
    arm_name: str,
    d: int,
    cfg: Dict[str, Any],
    persist_cap: int,
    peak_cap: int,
    Q_for_oracle: Optional[np.ndarray] = None,
) -> CompactLearner:
    if arm_name == "frozen_zero":
        return FrozenZeroLearner(d, persist_cap=persist_cap, peak_cap=peak_cap)
    if arm_name == "nlms":
        return NLMSLearner(d, eta=cfg["eta"], persist_cap=persist_cap, peak_cap=peak_cap)
    if arm_name == "adagrad":
        return AdaGradLearner(d, eta=cfg["eta"], persist_cap=persist_cap, peak_cap=peak_cap)
    if arm_name == "diag_ridge":
        return DiagRidgeLearner(d, alpha=cfg["alpha"], persist_cap=persist_cap, peak_cap=peak_cap)
    if arm_name == "block_ridge_fp64":
        return BlockRidgeLearner(d, bsize=cfg["bsize"], alpha=cfg["alpha"], persist_cap=persist_cap, peak_cap=peak_cap, dtype_str="fp64")
    if arm_name == "plain_fd_fp64":
        return PlainFDLearner(d, r=cfg["r"], alpha=cfg["alpha"], persist_cap=persist_cap, peak_cap=peak_cap, dtype_str="fp64")
    if arm_name == "plain_fd_fp32":
        return PlainFDLearner(d, r=cfg["r"], alpha=cfg["alpha"], persist_cap=persist_cap, peak_cap=peak_cap, dtype_str="fp32")
    if arm_name == "dc_fd_fp64":
        return DCFDLearner(d, r=cfg["r"], alpha=cfg["alpha"], persist_cap=persist_cap, peak_cap=peak_cap, dtype_str="fp64")
    if arm_name == "dc_fd_fp32":
        return DCFDLearner(d, r=cfg["r"], alpha=cfg["alpha"], persist_cap=persist_cap, peak_cap=peak_cap, dtype_str="fp32")
    if arm_name == "dc_fd_metric_proj":
        return DCFDMetricProjLearner(d, r=cfg["r"], cap_m=cfg["cap_m"], alpha_d=1.0, reg=cfg["reg"], eta=1.0, kacz_mode=False, use_diag_comp=True, persist_cap=persist_cap, peak_cap=peak_cap, dtype_str=cfg.get("dtype", "fp32"))
    if arm_name == "bounded_replay_cg_fp64":
        return BoundedReplayCGLearner(d, cap_m=cfg["cap_m"], cg_iters=cfg["cg_iters"], alpha=cfg["alpha"], persist_cap=persist_cap, peak_cap=peak_cap, dtype_str="fp64")
    if arm_name == "bounded_replay_cg_fp32":
        return BoundedReplayCGLearner(d, cap_m=cfg["cap_m"], cg_iters=cfg["cg_iters"], alpha=cfg["alpha"], persist_cap=persist_cap, peak_cap=peak_cap, dtype_str="fp32")
    if arm_name == "packed_exact_rls_fp32":
        return PackedExactRLSLearner(d, alpha=cfg["alpha"], persist_cap=persist_cap, peak_cap=peak_cap, dtype_str="fp32")
    if arm_name == "packed_exact_rls_fp64":
        return PackedExactRLSLearner(d, alpha=cfg["alpha"], persist_cap=persist_cap, peak_cap=peak_cap, dtype_str="fp64")
    if arm_name == "full_rls_ref_fp64":
        return PackedExactRLSLearner(d, alpha=cfg["alpha"], persist_cap=131072, peak_cap=262144, dtype_str="fp64")
    if arm_name == "oracle_known_Q_diag":
        assert Q_for_oracle is not None
        return OracleKnownQLearner(Q_for_oracle, alpha=cfg["alpha"])
    raise ValueError(f"Unknown Stage B arm: {arm_name}")


ALL_STAGE_B_ARMS: Tuple[str, ...] = (
    "frozen_zero",
    "nlms",
    "adagrad",
    "diag_ridge",
    "block_ridge_fp64",
    "plain_fd_fp64",
    "plain_fd_fp32",
    "dc_fd_fp64",
    "dc_fd_fp32",
    "dc_fd_metric_proj",
    "bounded_replay_cg_fp64",
    "bounded_replay_cg_fp32",
    "packed_exact_rls_fp32",
    "packed_exact_rls_fp64",
    "full_rls_ref_fp64",
    "oracle_known_Q_diag",
)


def candidate_grid_for_arm(arm_name: str, d: int) -> List[Dict[str, Any]]:
    """Bounded deterministic staged hyperparameter grid per arm/dim (calibrated only on DEV)."""
    if arm_name == "frozen_zero":
        return [{}]
    if arm_name == "nlms":
        return [{"eta": eta} for eta in (0.1, 0.25, 0.5, 1.0)]
    if arm_name == "adagrad":
        return [{"eta": eta} for eta in (0.05, 0.2, 0.5)]
    if arm_name in ("diag_ridge", "packed_exact_rls_fp32", "packed_exact_rls_fp64", "full_rls_ref_fp64", "oracle_known_Q_diag"):
        return [{"alpha": a} for a in (0.001, 0.01, 0.1, 1.0)]
    if arm_name == "block_ridge_fp64":
        return [{"bsize": bs, "alpha": a} for bs in (4, 8, 16) if bs <= d for a in (0.001, 0.01, 0.1, 1.0)]
    if arm_name in ("plain_fd_fp64", "plain_fd_fp32", "dc_fd_fp64", "dc_fd_fp32"):
        # Staged deterministic: test all (r, alpha) cleanly over finite 3x4 = 12 candidates (only feasible <= cap survive)
        return [{"r": r, "alpha": a} for r in (2, 4, 8) if 2 * r <= d for a in (0.001, 0.01, 0.1, 1.0)]
    if arm_name == "dc_fd_metric_proj":
        return [{"r": r, "cap_m": m, "reg": rg, "dtype": dt} for r in (2, 4, 5) if 2 * r <= d for m in (8, 12) for rg in (0.001, 0.01) for dt in ("fp32", "fp64")]
    if arm_name in ("bounded_replay_cg_fp64", "bounded_replay_cg_fp32"):
        return [{"cap_m": m, "cg_iters": it, "alpha": a} for m in (8, 16, 32) for it in (4, 16) for a in (0.01, 0.1)]
    raise ValueError(arm_name)


def calibrate_stage_b_dev() -> Tuple[Dict[str, Any], List[Dict[str, Any]]]:
    """Select best per-arm config on DEV_SEEDS across rotated {kappa=10, 100} per (dim, tier) without exposing EVAL."""
    selections: Dict[str, Any] = {}
    ledger_rows: List[Dict[str, Any]] = []

    # Build DEV episode suites once per dimension across kappa=10 and kappa=100 (rotated)
    dev_suites: Dict[int, List[Dict[str, Any]]] = {}
    for d in (8, 16, 32, 64):
        eps = []
        for kap in (10.0, 100.0):
            K_dev = min(2 * d, 128)
            for sd in DEV_SEEDS:
                for ep in range(DEV_EPISODES_PER_SEED // 2):  # 3*4=12 eps/kappa => 24 eps total across kappa 10/100
                    eps.append(generate_stage_b_episode("DEV", f"DEV_{sd}", sd, ep, d, kap, True, "spiked", K_dev))
        dev_suites[d] = eps

    for tier_name, persist_cap, peak_cap in RESOURCE_TIERS:
        tier_sel: Dict[str, Any] = {}
        dims_to_run = (8, 16, 32, 64) if (persist_cap == PRIMARY_PERSIST_CAP) else (64,)
        for d in dims_to_run:
            dim_sel: Dict[str, Any] = {}
            eps = dev_suites[d]
            for arm in ALL_STAGE_B_ARMS:
                cands = candidate_grid_for_arm(arm, d)
                feasible_results = []
                for cfg in cands:
                    mses = []
                    peaks = []
                    persists = []
                    flops = []
                    blocked = False
                    for ep_data in eps:
                        lr = make_learner(arm, d, cfg, persist_cap, peak_cap, Q_for_oracle=ep_data["Q"])
                        if lr.blocked:
                            blocked = True
                            break
                        for t in range(len(ep_data["y"])):
                            lr.update(ep_data["X"][t], float(ep_data["y"][t]))
                            if lr.blocked:
                                blocked = True
                                break
                        if blocked:
                            break
                        pred = lr.predict_batch(ep_data["Q_iso"])
                        mses.append(float(np.mean((pred - ep_data["yq_iso"]) ** 2)))
                        rs = lr.resource_summary()
                        peaks.append(rs["peak_bytes"])
                        persists.append(rs["peak_persist_bytes"])
                        flops.append(rs["ops_flops_est"])
                    row = {
                        "stage": "StageB_DEV",
                        "tier": tier_name,
                        "d": d,
                        "arm": arm,
                        "cfg": cfg,
                        "feasible": not blocked,
                        "dev_mse": None if blocked else round(float(np.mean(mses)), 6),
                        "peak_bytes": None if blocked else int(max(peaks)),
                        "persist_bytes": None if blocked else int(max(persists)),
                        "flops": None if blocked else int(max(flops)),
                    }
                    ledger_rows.append(row)
                    if not blocked:
                        feasible_results.append(row)

                if not feasible_results:
                    dim_sel[arm] = {"feasible": False, "cfg": cands[0], "dev_mse": None}
                else:
                    # Deterministic tie-break: loss (within 1e-6 bucket) -> peak -> persist -> flops -> lex json
                    best_loss = min(r["dev_mse"] for r in feasible_results)
                    best = min(
                        feasible_results,
                        key=lambda r: (
                            0 if abs(r["dev_mse"] - best_loss) <= 1e-6 else 1,
                            round(r["dev_mse"], 6),
                            r["peak_bytes"],
                            r["persist_bytes"],
                            r["flops"],
                            json.dumps(r["cfg"], sort_keys=True),
                        ),
                    )
                    dim_sel[arm] = {
                        "feasible": True,
                        "cfg": best["cfg"],
                        "dev_mse": best["dev_mse"],
                        "peak_bytes": best["peak_bytes"],
                        "persist_bytes": best["persist_bytes"],
                    }
            tier_sel[str(d)] = dim_sel
        selections[tier_name] = tier_sel
    return selections, ledger_rows


def evaluate_cell(
    cell: StageBCell,
    tier_name: str,
    persist_cap: int,
    peak_cap: int,
    frozen_tier_sel: Dict[str, Any],
    cov_ledger_rows: List[Dict[str, Any]],
) -> Dict[str, Any]:
    """Evaluate all Stage B comparators on one 120-episode EVAL cell."""
    dim_sel = frozen_tier_sel[str(cell.d)]
    arm_ep_iso: Dict[str, List[float]] = {a: [] for a in ALL_STAGE_B_ARMS}
    arm_ep_matched: Dict[str, List[float]] = {a: [] for a in ALL_STAGE_B_ARMS}
    arm_curves: Dict[str, Dict[int, List[float]]] = {a: {} for a in ALL_STAGE_B_ARMS}
    arm_res_summary: Dict[str, Dict[str, Any]] = {}
    checkpoints = [c for c in (8, 16, 32, 64, 128, 256) if c <= cell.K]
    if cell.K not in checkpoints:
        checkpoints.append(cell.K)
    for a in ALL_STAGE_B_ARMS:
        for ck in checkpoints:
            arm_curves[a][ck] = []

    sample_ranks = []
    sample_conds = []
    pop_cond = float(np.max(build_spectrum(cell.d, cell.kappa, cell.spectrum)) / max(1e-12, float(np.min(build_spectrum(cell.d, cell.kappa, cell.spectrum)))))

    for fam, seed in EVAL_FAMILIES:
        for ep in range(EVAL_EPISODES_PER_FAM):
            ep_data = generate_stage_b_episode("EVAL", fam, seed, ep, cell.d, cell.kappa, cell.rotated, cell.spectrum, cell.K)
            X, y = ep_data["X"], ep_data["y"]
            svals = np.linalg.svd(X, compute_uv=False)
            eff_rank = int(np.sum(svals > 1e-8))
            cond_samp = float((svals[0] ** 2) / max(1e-12, float(svals[-1] ** 2))) if len(svals) == cell.d and eff_rank == cell.d else float("inf")
            sample_ranks.append(eff_rank)
            sample_conds.append(cond_samp)

            for arm in ALL_STAGE_B_ARMS:
                sel = dim_sel[arm]
                if not sel["feasible"]:
                    arm_ep_iso[arm].append(float("nan"))
                    arm_ep_matched[arm].append(float("nan"))
                    arm_res_summary[arm] = {"feasible": False, "persist_bytes": None, "peak_bytes": None, "block_reason": "DEV_PREFLIGHT_CAP"}
                    continue
                lr = make_learner(arm, cell.d, sel["cfg"], persist_cap, peak_cap, Q_for_oracle=ep_data["Q"])
                for t in range(cell.K):
                    lr.update(X[t], float(y[t]))
                    if lr.blocked:
                        break
                    step1 = t + 1
                    if step1 in arm_curves[arm]:
                        p_ck = lr.predict_batch(ep_data["Q_iso"])
                        arm_curves[arm][step1].append(float(np.mean((p_ck - ep_data["yq_iso"]) ** 2)))
                if lr.blocked:
                    arm_ep_iso[arm].append(float("nan"))
                    arm_ep_matched[arm].append(float("nan"))
                    arm_res_summary[arm] = lr.resource_summary()
                    continue
                pred_iso = lr.predict_batch(ep_data["Q_iso"])
                pred_m = lr.predict_batch(ep_data["Q_matched"])
                mse_iso = float(np.mean((pred_iso - ep_data["yq_iso"]) ** 2))
                mse_m = float(np.mean((pred_m - ep_data["yq_matched"]) ** 2))
                arm_ep_iso[arm].append(mse_iso)
                arm_ep_matched[arm].append(mse_m)
                arm_res_summary[arm] = lr.resource_summary()

                if ep == 0 and arm in ("dc_fd_fp64", "plain_fd_fp64", "diag_ridge", "packed_exact_rls_fp32", "full_rls_ref_fp64"):
                    cov_ledger_rows.append({
                        "cell": cell.cell_id,
                        "tier": tier_name,
                        "family": fam,
                        "ep": ep,
                        "arm": arm,
                        "support_rank": eff_rank,
                        "pop_cond": round(pop_cond, 3),
                        "sample_cond": None if math.isinf(cond_samp) else round(cond_samp, 3),
                        "top4_singular_values": [round(float(v), 5) for v in svals[:4]],
                        "iso_mse": round(mse_iso, 6),
                        "matched_mse": round(mse_m, 6),
                        "peak_bytes": lr.resource_summary()["peak_bytes"],
                        "persist_bytes": lr.resource_summary()["peak_persist_bytes"],
                    })

    arm_agg: Dict[str, Any] = {}
    for arm in ALL_STAGE_B_ARMS:
        vals_i = arm_ep_iso[arm]
        if not vals_i or any(math.isnan(v) for v in vals_i):
            arm_agg[arm] = {"feasible": False, "iso_mse": None, "matched_mse": None, "resource": arm_res_summary.get(arm, {})}
        else:
            st_i = paired_family_stats(vals_i, seed=3100)
            st_m = paired_family_stats(arm_ep_matched[arm], seed=3101)
            curve_mean = {str(ck): round(float(np.mean(v)), 6) for ck, v in arm_curves[arm].items() if len(v) == len(vals_i)}
            arm_agg[arm] = {
                "feasible": True,
                "cfg": dim_sel[arm]["cfg"],
                "iso_mse": st_i["mean"],
                "iso_stats": st_i,
                "matched_mse": st_m["mean"],
                "curve_iso_mse": curve_mean,
                "resource": arm_res_summary[arm],
                "is_diagnostic_oracle": arm == "oracle_known_Q_diag",
            }

    # Strongest feasible simple compact comparator (excluding dc_fd candidate, full_rls_ref, and oracle)
    ordinary_compact_names = [
        a for a in ALL_STAGE_B_ARMS
        if a not in ("dc_fd_metric_proj", "dc_fd_fp64", "dc_fd_fp32", "full_rls_ref_fp64", "oracle_known_Q_diag")
        and arm_agg[a]["feasible"]
    ]
    best_ord_name = min(ordinary_compact_names, key=lambda a: arm_agg[a]["iso_mse"])
    best_cand_name = min([a for a in ("dc_fd_metric_proj", "dc_fd_fp64", "dc_fd_fp32") if arm_agg[a]["feasible"]], key=lambda a: arm_agg[a]["iso_mse"])

    cand_mse = arm_agg[best_cand_name]["iso_mse"]
    ord_mse = arm_agg[best_ord_name]["iso_mse"]
    full_mse = arm_agg["full_rls_ref_fp64"]["iso_mse"]

    diffs_vs_ord = [o - c for o, c in zip(arm_ep_iso[best_ord_name], arm_ep_iso[best_cand_name])]
    contrast_vs_ord = paired_family_stats(diffs_vs_ord, seed=3200)
    abs_gain = ord_mse - cand_mse
    rel_gain = safe_rel_gain(ord_mse, cand_mse)
    gap_to_full = ord_mse - full_mse
    gap_recovery = ((ord_mse - cand_mse) / gap_to_full) if gap_to_full >= 0.02 else None

    return {
        "cell_id": cell.cell_id,
        "d": cell.d,
        "kappa": cell.kappa,
        "rotated": cell.rotated,
        "spectrum": cell.spectrum,
        "K": cell.K,
        "tier": tier_name,
        "is_primary": cell.is_primary,
        "support_rank_min": min(sample_ranks),
        "support_rank_mean": round(float(np.mean(sample_ranks)), 2),
        "pop_cond": round(pop_cond, 3),
        "arms": arm_agg,
        "comparison": {
            "best_candidate": best_cand_name,
            "best_ordinary_compact": best_ord_name,
            "cand_iso_mse": cand_mse,
            "best_ord_iso_mse": ord_mse,
            "full_rls_ref_iso_mse": full_mse,
            "abs_gain_over_best_ord": round(abs_gain, 6),
            "rel_gain_over_best_ord": None if rel_gain is None else round(rel_gain, 6),
            "paired_contrast": contrast_vs_ord,
            "gap_recovery_R": None if gap_recovery is None else round(gap_recovery, 6),
        },
        "_ep_iso_raw": {k: v for k, v in arm_ep_iso.items() if arm_agg[k]["feasible"]},
    }


def run_stage_b_eval(frozen_design: Dict[str, Any]) -> Dict[str, Any]:
    """Execute complete Stage B 16-cell matrix + 5-tier primary sweep using strictly pre-EVAL frozen DEV configs."""
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageB").start()
    append_exposure_ledger("StageB_EVAL", "STAGE_B_16_CELLS_X_120", [s for _, s in EVAL_FAMILIES], "EVAL", "Running 16-cell compact geometry matrix + primary 5-tier sweep")

    dev_sel = frozen_design["dev_selections"]["stage_b"]
    cov_ledger_rows: List[Dict[str, Any]] = []
    cells_out: Dict[str, Any] = {}

    t8_cfg = dev_sel["T8K"]
    for cell in STAGE_B_CELLS:
        res_c = evaluate_cell(cell, "T8K", PRIMARY_PERSIST_CAP, PRIMARY_PEAK_CAP, t8_cfg, cov_ledger_rows)
        cells_out[cell.cell_id] = res_c

    # Primary cell across remaining tiers {T4K, T16K, T32K, T64K}
    primary_cell = next(c for c in STAGE_B_CELLS if c.is_primary)
    tier_sweep: Dict[str, Any] = {"T8K": cells_out[primary_cell.cell_id]}
    for tname, p_cap, pk_cap in RESOURCE_TIERS:
        if tname == "T8K":
            continue
        tier_sweep[tname] = evaluate_cell(primary_cell, tname, p_cap, pk_cap, dev_sel[tname], cov_ledger_rows)

    write_jsonl(EXP_ROOT / "COVARIANCE-RANK-LEDGER.jsonl", cov_ledger_rows)

    # Gate B check on primary rotated cell B08_d64_rot_k100_K128 @ T8K
    prim_comp = cells_out[primary_cell.cell_id]["comparison"]
    gate_b_pass = bool(
        prim_comp["abs_gain_over_best_ord"] >= 0.02
        and (prim_comp["rel_gain_over_best_ord"] or 0.0) >= 0.20
        and prim_comp["paired_contrast"]["family_t_ci_low"] > 0.0
    )

    # Remove raw per-episode arrays before returning JSON summary
    cells_clean = {}
    for cid, cdict in cells_out.items():
        cc = dict(cdict)
        cc.pop("_ep_iso_raw", None)
        cells_clean[cid] = cc
    tiers_clean = {}
    for tn, tdict in tier_sweep.items():
        tc = dict(tdict)
        tc.pop("_ep_iso_raw", None)
        tiers_clean[tn] = tc

    # Markdown reports
    frontier_lines = [
        "# COMPACT LEARNING GEOMETRY FRONTIER (`Stage B · 16 Cells`)",
        "",
        f"- **Primary Gate B (`B08_d64_rot_k100_K128 @ 8 KiB / 16 KiB`):** `PASS={gate_b_pass}` (cand `{prim_comp['best_candidate']}={prim_comp['cand_iso_mse']:.6f}` vs best ordinary `{prim_comp['best_ordinary_compact']}={prim_comp['best_ord_iso_mse']:.6f}`, diff `{prim_comp['abs_gain_over_best_ord']:+.6f}`, rel `{(prim_comp['rel_gain_over_best_ord'] or 0.0)*100:.2f}%`, df=4 CI `[{prim_comp['paired_contrast']['family_t_ci_low']:.6f}, {prim_comp['paired_contrast']['family_t_ci_high']:.6f}]`, full RLS ref `{prim_comp['full_rls_ref_iso_mse']:.6f}`, R `{prim_comp['gap_recovery_R']}`).",
        "",
        "| Cell | d | kappa | rot | K | Best Cand (MSE) | Best Compact Ord (MSE) | Diff | Rel% | Full RLS | R |",
        "|---|---:|---:|:---:|---:|---|---|---|---|---:|---:|",
    ]
    for cid, c in cells_clean.items():
        cp = c["comparison"]
        rel_s = f"{(cp['rel_gain_over_best_ord'] or 0.0)*100:.1f}%" if cp["rel_gain_over_best_ord"] is not None else "N/A"
        R_s = f"{cp['gap_recovery_R']:.3f}" if cp["gap_recovery_R"] is not None else "N/A"
        frontier_lines.append(
            f"| {cid} | {c['d']} | {c['kappa']:.0f} | {c['rotated']} | {c['K']} | {cp['best_candidate']} ({cp['cand_iso_mse']:.4f}) | {cp['best_ordinary_compact']} ({cp['best_ord_iso_mse']:.4f}) | {cp['abs_gain_over_best_ord']:+.4f} | {rel_s} | {cp['full_rls_ref_iso_mse']:.4f} | {R_s} |"
        )
    (EXP_ROOT / "COMPACT-LEARNING-GEOMETRY-FRONTIER.md").write_text("\n".join(frontier_lines) + "\n", encoding="utf-8")

    # Rotation invariance atlas (compare paired diag vs rot for d32/d64 k10/k100)
    rot_pairs = [
        ("d32_k10", "B01_d32_diag_k10_K64", "B02_d32_rot_k10_K64"),
        ("d32_k100", "B03_d32_diag_k100_K64", "B04_d32_rot_k100_K64"),
        ("d64_k10", "B05_d64_diag_k10_K128", "B06_d64_rot_k10_K128"),
        ("d64_k100", "B07_d64_diag_k100_K128", "B08_d64_rot_k100_K128"),
    ]
    rot_lines = ["# ROTATION INVARIANCE ATLAS (`Stage B Diagonal vs Rotated`)", "", "| Regime | Arm | Diag MSE | Rot MSE | Rot-Diag Shift |", "|---|---|---:|---:|---:|"]
    for label, dc_id, rc_id in rot_pairs:
        for arm in ("diag_ridge", "block_ridge_fp64", "plain_fd_fp64", "dc_fd_fp64", "packed_exact_rls_fp32", "full_rls_ref_fp64", "oracle_known_Q_diag"):
            da = cells_clean[dc_id]["arms"][arm]
            ra = cells_clean[rc_id]["arms"][arm]
            if da["feasible"] and ra["feasible"]:
                rot_lines.append(f"| {label} | {arm} | {da['iso_mse']:.5f} | {ra['iso_mse']:.5f} | {ra['iso_mse'] - da['iso_mse']:+.5f} |")
            else:
                rot_lines.append(f"| {label} | {arm} | BLOCKED | BLOCKED | N/A |")
    (EXP_ROOT / "ROTATION-INVARIANCE-ATLAS.md").write_text("\n".join(rot_lines) + "\n", encoding="utf-8")

    # Sample efficiency curves on d64 rotated spiked k100 (B09/B10/B08/B11)
    se_lines = ["# SAMPLE EFFICIENCY CURVES (`d=64, Rotated, Spiked kappa=100, T8K`)", "", "| Arm | K=8 | K=16 | K=32 | K=64 | K=128 | K=256 |", "|---|---:|---:|---:|---:|---:|---:|"]
    b11 = cells_clean["B11_d64_rot_k100_K256"]["arms"]
    for arm in ALL_STAGE_B_ARMS:
        if not b11[arm]["feasible"]:
            continue
        cm = b11[arm]["curve_iso_mse"]
        vals = [f"{cm.get(str(k), float('nan')):.4f}" for k in (8, 16, 32, 64, 128, 256)]
        se_lines.append(f"| {arm} | " + " | ".join(vals) + " |")
    (EXP_ROOT / "SAMPLE-EFFICIENCY-CURVES.md").write_text("\n".join(se_lines) + "\n", encoding="utf-8")

    # Packed solver & resource tier comparator report
    pk_lines = ["# PACKED SOLVER & RESOURCE TIER REPORT (`B08 Primary Cell`)", "", "| Tier | Persist/Peak Cap | Arm | Feasible | Iso MSE | Persist B | Peak B |", "|---|---|---|:---:|---:|---:|---:|"]
    for tname, p_cap, pk_cap in RESOURCE_TIERS:
        tarms = tiers_clean[tname]["arms"]
        for arm in ("diag_ridge", "block_ridge_fp64", "plain_fd_fp64", "dc_fd_fp64", "dc_fd_fp32", "bounded_replay_cg_fp64", "bounded_replay_cg_fp32", "packed_exact_rls_fp32", "packed_exact_rls_fp64", "full_rls_ref_fp64"):
            ad = tarms[arm]
            rs = ad["resource"]
            mse_s = f"{ad['iso_mse']:.5f}" if ad["feasible"] else "BLOCKED"
            pb = str(rs.get("peak_persist_bytes") or "-")
            pkb = str(rs.get("peak_bytes") or "-")
            pk_lines.append(f"| {tname} | {p_cap}/{pk_cap} | {arm} | {ad['feasible']} | {mse_s} | {pb} | {pkb} |")
    (EXP_ROOT / "PACKED-SOLVER-COMPARATOR-REPORT.md").write_text("\n".join(pk_lines) + "\n", encoding="utf-8")

    mon_info = mon.stop()
    elapsed = time.perf_counter() - t0
    append_resource_ledger("StageB_EVAL", elapsed, mon_info, {"gate_b_pass": gate_b_pass, "cells": len(cells_clean)})
    append_dev_iteration("StageB_EVAL", "Completed 16-cell compact geometry EVAL + 5-tier primary sweep", f"GateB={gate_b_pass}")
    return {
        "stage": "StageB",
        "env": env,
        "elapsed_s": round(elapsed, 3),
        "gate_b_pass": gate_b_pass,
        "primary_cell_id": primary_cell.cell_id,
        "primary_comparison": prim_comp,
        "cells": cells_clean,
        "primary_tier_sweep": tiers_clean,
    }


def main() -> None:
    design = json.loads((EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json").read_text(encoding="utf-8"))
    out = run_stage_b_eval(design)
    update_results_section("stage_b", out)
    print(json.dumps({"stage": "StageB", "gate_b_pass": out["gate_b_pass"], "primary": out["primary_comparison"]}, indent=2))


if __name__ == "__main__":
    main()
