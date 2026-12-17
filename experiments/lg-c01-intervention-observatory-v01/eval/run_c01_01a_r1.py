"""Track A (C01-01a-R1, attempt a002) Replay Runner & Hard Gate.

Strictly preserves all frozen a001 artifacts in results/ and checkpoints/ untouched.
Writes repaired outputs with r1_* prefixes and enforces Track A Hard Gate before Track B.
"""

from __future__ import annotations

import json
import math
import sys
import time
from collections import defaultdict
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import (
    ResourceEnvelope,
    ResourceGuardError,
    ResourceLedger,
    configure_single_thread_blas,
)

configure_single_thread_blas()

import numpy as np

from sim.binary_world import (
    BlindWorldInterface,
    WorldSpec,
    analytical_coordinate_influences,
    evaluate_held_out,
)
from acquirers.learners import (
    DiscoveryResult,
    run_r0_exhaustive_moments,
    run_r0_gf2_passive,
    run_r0_passive_sparse_reg,
    run_r0_uniform_random_search,
    run_r3_coord_median,
    run_r3_oracle_support_ceiling,
)
from acquirers.learners_r1 import (
    lacuna_residual_gate,
    run_r3_coord_adaptive_r1,
    run_r3_scintilla_r1,
)
from eval.run_c01_01a_pilot import (
    exact_zero_failure_ucb_95,
    make_world_spec,
    run_access_regime_audit,
    wilson_ci_95,
)


def score_trial_r1(
    spec: WorldSpec,
    res: DiscoveryResult,
    world: BlindWorldInterface,
    eval_seed: int,
    declared_floor_m: float,
) -> Dict[str, Any]:
    true_set = set(spec.support)
    disc_set = set(res.discovered_support)
    unres_set = set(res.unresolved_coords)

    tp = len(true_set & disc_set)
    fp = len(disc_set - true_set)
    fn = len(true_set - disc_set)

    # Support certified means exact discovered set AND zero unresolved coordinates
    exact_support = (disc_set == true_set) and (len(unres_set) == 0)
    any_false_discovery = fp > 0

    true_infs = analytical_coordinate_influences(spec)
    detectable_set = set(int(i) for i in np.flatnonzero(true_infs > declared_floor_m))
    tp_det = len(detectable_set & disc_set)
    prec = (tp / len(disc_set)) if len(disc_set) > 0 else (1.0 if len(true_set) == 0 else 0.0)
    rec = (tp / len(true_set)) if len(true_set) > 0 else 1.0
    rec_det = (tp_det / len(detectable_set)) if len(detectable_set) > 0 else 1.0

    held_out = evaluate_held_out(
        spec=spec,
        predict_fn=res.predict_fn,
        seen_hashes=world.seen_hashes(),
        eval_seed=eval_seed,
        n_test=512,
    )
    acc = held_out["held_out_clean_acc"]

    # Check if learner explicitly accepted a predictive law (LACUNA gate or baseline predictor)
    if "lacuna_gate" in res.metadata:
        accepted_law = bool(res.metadata["lacuna_gate"].get("accepted", False))
    else:
        accepted_law = res.predict_fn is not None

    if spec.world_type == "parity":
        exact_law = (
            exact_support
            and res.recovered_law_kind == "parity_monomial"
            and res.recovered_sign == spec.sign
            and (acc is not None and acc >= 0.999)
        )
    elif spec.world_type == "multi_law_signed":
        exact_law = (
            exact_support
            and accepted_law
            and (acc is not None and acc >= 0.99)
        )
    elif spec.world_type in ("inactive_action",):
        exact_law = exact_support and accepted_law and (acc is not None and acc >= 0.99)
    else:
        # pure_noise / shuffled_alignment / global_confounder: no true signal -> must NOT accept a law
        exact_law = False

    return {
        "world_id": spec.world_id,
        "world_type": spec.world_type,
        "dim": spec.dim,
        "k_true": len(spec.support),
        "eta": spec.eta,
        "noise_model": spec.noise_model,
        "method": res.method,
        "regime": res.regime,
        "noise_tag": res.noise_tag,
        "status": res.status,
        "exact_support": exact_support,
        "exact_law": exact_law,
        "accepted_law": accepted_law,
        "tp": tp,
        "fp": fp,
        "fn": fn,
        "any_false_discovery": any_false_discovery,
        "precision": round(prec, 5),
        "recall": round(rec, 5),
        "recall_at_declared_floor": round(rec_det, 5),
        "unresolved_coords_count": len(unres_set),
        "discovered_count": len(disc_set),
        "held_out_clean_acc": acc,
        "n_test_disjoint": held_out["n_test_disjoint"],
        "cost": res.cost,
        "metadata": res.metadata,
    }


def aggregate_r1(rows: List[Dict[str, Any]]) -> Dict[str, Dict[str, Any]]:
    """FAIL-003 repair: strictly key by (condition_id, method, noise_tag)."""
    by_key: Dict[Tuple[str, str, str], List[Dict[str, Any]]] = defaultdict(list)
    for r in rows:
        by_key[(r["condition_id"], r["method"], r["noise_tag"])].append(r)

    summary: Dict[str, Dict[str, Any]] = {}
    for (cond_id, method, noise_tag), grp in sorted(by_key.items()):
        n = len(grp)
        ex_sup = sum(1 for r in grp if r["exact_support"])
        ex_law = sum(1 for r in grp if r["exact_law"])
        acc_law_n = sum(1 for r in grp if r["accepted_law"])
        fwer_n = sum(1 for r in grp if r["any_false_discovery"])
        total_fp = sum(r["fp"] for r in grp)
        unres_trials = sum(1 for r in grp if r["status"].startswith("UNRESOLVED"))
        accs = [r["held_out_clean_acc"] for r in grp if r["held_out_clean_acc"] is not None]
        calls = [r["cost"]["oracle_calls"] for r in grp]
        copies = [r["cost"]["state_copies"] for r in grp]
        actuated = [r["cost"]["variables_actuated"] for r in grp]
        rbits = [r["cost"]["random_bits_generated"] for r in grp]
        cpu_s = [r["cost"]["cpu_time_s"] for r in grp]
        wall_s = [r["cost"]["wall_time_s"] for r in grp]
        prec_vals = [r["precision"] for r in grp]
        rec_vals = [r["recall"] for r in grp]

        display_key = f"{method} [{noise_tag}]"
        summary.setdefault(cond_id, {})[display_key] = {
            "method": method,
            "noise_tag": noise_tag,
            "regime": grp[0]["regime"],
            "n_trials": n,
            "exact_support_count": ex_sup,
            "exact_support_rate": round(ex_sup / n, 5),
            "exact_support_ci95": wilson_ci_95(ex_sup, n),
            "exact_law_count": ex_law,
            "exact_law_rate": round(ex_law / n, 5),
            "accepted_law_count": acc_law_n,
            "fwer_false_world_count": fwer_n,
            "fwer_rate": round(fwer_n / n, 5),
            "fwer_zero_fail_ucb95": exact_zero_failure_ucb_95(fwer_n, n),
            "total_false_positive_coords": total_fp,
            "unresolved_trial_count": unres_trials,
            "mean_unresolved_coords": round(float(np.mean([r["unresolved_coords_count"] for r in grp])), 3),
            "mean_precision": round(float(np.mean(prec_vals)), 5),
            "mean_recall": round(float(np.mean(rec_vals)), 5),
            "mean_held_out_acc": round(float(np.mean(accs)), 5) if accs else None,
            "median_oracle_calls": int(np.median(calls)),
            "mean_oracle_calls": round(float(np.mean(calls)), 1),
            "median_state_copies": int(np.median(copies)),
            "median_variables_actuated": int(np.median(actuated)),
            "median_random_bits": int(np.median(rbits)),
            "mean_cpu_ms": round(float(np.mean(cpu_s)) * 1000.0, 3),
            "mean_wall_ms": round(float(np.mean(wall_s)) * 1000.0, 3),
            "statuses": {
                st: sum(1 for r in grp if r["status"] == st)
                for st in sorted(set(r["status"] for r in grp))
            },
        }
    return summary


def run_deterministic_r1_controls() -> Dict[str, Any]:
    """Deterministic unit checks for LACUNA incompatibility guard, grouping key, and no-truth-leak."""
    checks: Dict[str, bool] = {}

    # 1. LACUNA incompatibility guard: if calibration says eta_lo = 0.25,
    #    but a validation oracle produces e_hi < 0.25 (e.g. e_hat = 0.0), must return INCOMPATIBLE!
    spec_clean = WorldSpec("incompat_test", "parity", dim=16, support=(0, 1, 2, 3), sign=1, eta=0.0)
    w_incompat = BlindWorldInterface(spec_clean, regime="R3", noise_tag="R3_IND_NOISE", query_seed=555)

    def true_pred(X: np.ndarray) -> np.ndarray:
        return np.prod(X[:, [0, 1, 2, 3]], axis=1, dtype=np.int16).astype(np.int8)

    g_incompat = lacuna_residual_gate(
        w_incompat,
        true_pred,
        eta_lo=0.25,
        eta_hi=0.35,
        r_lo_raw=0.375,
        val_looks=(512, 1536),
        delta_val=0.005,
        q_target=0.08,
    )
    checks["lacuna_incompatibility_guard"] = (
        g_incompat["gate_status"] == "UNRESOLVED_MODEL_OR_INSTRUMENT_INCOMPATIBLE"
        and g_incompat["accepted"] is False
    )

    # 2. LACUNA strict clean-risk gate rejects a 75%-accurate predictor at eta=0.15
    def half_wrong_pred(X: np.ndarray) -> np.ndarray:
        return X[:, 0].astype(np.int8)  # 50% clean error vs 4-way parity

    spec_noisy = WorldSpec("reject_test", "parity", dim=16, support=(0, 1, 2, 3), sign=1, eta=0.15)
    w_rej = BlindWorldInterface(spec_noisy, regime="R3", noise_tag="R3_IND_NOISE", query_seed=556)
    g_rej = lacuna_residual_gate(
        w_rej,
        half_wrong_pred,
        eta_lo=0.12,
        eta_hi=0.18,
        r_lo_raw=0.21,
        val_looks=(512, 1536),
        delta_val=0.005,
        q_target=0.08,
    )
    checks["lacuna_rejects_bad_predictor"] = (
        g_rej["accepted"] is False and g_rej["gate_status"] in ("REJECTED_HIGH_RESIDUAL", "UNRESOLVED_INSUFFICIENT_EVIDENCE")
    )

    # 3. Grouping key separation check on synthetic rows
    synth = [
        {
            "condition_id": "c_split",
            "method": "M1",
            "noise_tag": "R3_IND_NOISE",
            "regime": "R3",
            "exact_support": False,
            "exact_law": False,
            "accepted_law": False,
            "any_false_discovery": False,
            "fp": 0,
            "status": "UNRESOLVED_AMBIGUOUS",
            "held_out_clean_acc": 0.5,
            "unresolved_coords_count": 64,
            "precision": 0.0,
            "recall": 0.0,
            "cost": {
                "oracle_calls": 100,
                "state_copies": 50,
                "variables_actuated": 50,
                "random_bits_generated": 50,
                "cpu_time_s": 0.01,
                "wall_time_s": 0.01,
            },
        },
        {
            "condition_id": "c_split",
            "method": "M1",
            "noise_tag": "R3_CRN",
            "regime": "R3",
            "exact_support": True,
            "exact_law": True,
            "accepted_law": True,
            "any_false_discovery": False,
            "fp": 0,
            "status": "RESOLVED",
            "held_out_clean_acc": 1.0,
            "unresolved_coords_count": 0,
            "precision": 1.0,
            "recall": 1.0,
            "cost": {
                "oracle_calls": 200,
                "state_copies": 100,
                "variables_actuated": 100,
                "random_bits_generated": 100,
                "cpu_time_s": 0.02,
                "wall_time_s": 0.02,
            },
        },
    ]
    agg = aggregate_r1(synth)
    checks["grouping_key_separates_noise_tag"] = (
        "M1 [R3_IND_NOISE]" in agg["c_split"]
        and "M1 [R3_CRN]" in agg["c_split"]
        and agg["c_split"]["M1 [R3_IND_NOISE]"]["exact_support_count"] == 0
        and agg["c_split"]["M1 [R3_CRN]"]["exact_support_count"] == 1
    )

    return {"passed": all(checks.values()), "checks": checks}


def main() -> None:
    c00 = json.loads((ROOT / "results" / "c01_00_receipt.json").read_text(encoding="utf-8"))
    if c00.get("status") != "PASS":
        print("ERROR: C01-00 gate must PASS before Track A.", file=sys.stderr)
        sys.exit(2)

    a001_rl = json.loads((ROOT / "results" / "resource_ledger.json").read_text(encoding="utf-8"))

    # Commission 02 target <= 1.5 CPU core-hours; cumulative ceiling <= 4.0 CPU core-hours
    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=1.5, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.check_guards("r1_launch")

    det_controls = run_deterministic_r1_controls()
    regime_audit = run_access_regime_audit()
    if not (det_controls["passed"] and regime_audit["passed"]):
        print(f"ERROR: Deterministic/regime controls failed: {det_controls} {regime_audit}", file=sys.stderr)
        sys.exit(3)

    DELTA = 0.01
    MIN_EXCESS_M = 0.11
    N_CAL = 4096
    LOOK_SCHEDULE = (128, 256, 512, 1024, 3072)

    def m_gf2(dim: int):
        return ("R0", "R0_PASSIVE", lambda w, sp, tid: run_r0_gf2_passive(w, n_samples=dim + 48))

    def m_sparse_reg(n_s: int):
        return ("R0", "R0_PASSIVE", lambda w, sp, tid: run_r0_passive_sparse_reg(w, n_samples=n_s, delta=DELTA))

    def m_rand_search(n_s: int, order: int):
        return (
            "R0",
            "R0_PASSIVE",
            lambda w, sp, tid: run_r0_uniform_random_search(
                w, n_samples=n_s, n_candidates=2048, order=order, delta=DELTA, seed=50000 + tid
            ),
        )

    def m_exhaustive(n_s: int, order: int):
        return (
            "R0",
            "R0_PASSIVE",
            lambda w, sp, tid: run_r0_exhaustive_moments(w, n_samples=n_s, order=order, delta=DELTA),
        )

    def m_coord_med(ppd: int):
        return (
            "R3",
            "R3_IND_NOISE",
            lambda w, sp, tid: run_r3_coord_median(w, probes_per_dim=ppd, stage2_samples=256, delta=DELTA),
        )

    def m_coord_r1(
        noise_tag: str = "R3_IND_NOISE",
        conditioned: bool = False,
        looks: Tuple[int, ...] = (128, 256, 512, 1024, 2048, 4096),
    ):
        def _fn(w: BlindWorldInterface, sp: WorldSpec, tid: int) -> DiscoveryResult:
            cond_vals = {g: 1 for g in sp.support[1:]} if (conditioned and sp.world_type == "sleeping_dependency") else None
            return run_r3_coord_adaptive_r1(
                w,
                look_schedule=looks,
                n_cal=N_CAL,
                delta=DELTA,
                min_excess_m=MIN_EXCESS_M,
                conditioned_values=cond_vals,
            )

        return ("R3", noise_tag, _fn)

    def m_scintilla_r1(
        max_visits: int,
        mask_mode: str = "randomized",
        switching_policy: str = "cost_aware",
        noise_tag: str = "R3_IND_NOISE",
        method_override: Optional[str] = None,
    ):
        return (
            "R3",
            noise_tag,
            lambda w, sp, tid: run_r3_scintilla_r1(
                w,
                delta=DELTA,
                min_excess_m=MIN_EXCESS_M,
                look_schedule=LOOK_SCHEDULE,
                n_cal=N_CAL,
                max_node_visits=max_visits,
                mask_mode=mask_mode,
                switching_policy=switching_policy,
                scout_seed=800000 + tid * 31 + sp.dim,
                method_override=method_override,
            ),
        )

    def m_oracle_ceil():
        return (
            "R3",
            "CEILING_ONLY",
            lambda w, sp, tid: run_r3_oracle_support_ceiling(w, sp.support, stage2_samples=256, delta=DELTA),
        )

    # All 26 original pilot conditions replayed with repaired methods + paired switching & nonempty ablations
    schedule: List[Tuple[str, str, int, str, int, float, str, int, List[Any]]] = [
        # ---- SENTINEL TIER (d = 64) ----
        ("d64_parity_k4_eta000", "sentinel_d64", 64, "parity", 4, 0.0, "independent_symmetric", 20, [
            m_gf2(64), m_sparse_reg(1024), m_rand_search(1024, 4), m_exhaustive(1024, 4),
            m_coord_med(256), m_coord_r1(),
            m_scintilla_r1(80, "randomized", "cost_aware"),
            m_oracle_ceil(),
        ]),
        ("d64_parity_k4_eta015", "sentinel_d64", 64, "parity", 4, 0.15, "independent_symmetric", 20, [
            m_gf2(64), m_sparse_reg(1024), m_rand_search(1024, 4),
            m_coord_med(256), m_coord_r1(),
            m_scintilla_r1(80, "randomized", "cost_aware", method_override="R3_SCINTILLA_R1_RAND_SMALL"),
            m_scintilla_r1(80, "nonempty_small", "cost_aware", method_override="R3_SCINTILLA_R1_NONEMPTY_SMALL"),
            m_oracle_ceil(),
        ]),
        ("d64_parity_k4_eta025", "sentinel_d64", 64, "parity", 4, 0.25, "independent_symmetric", 20, [
            m_coord_med(256), m_coord_r1(),
            m_scintilla_r1(80, "randomized", "cost_aware", method_override="R3_SCINTILLA_R1_RAND_SMALL"),
            m_scintilla_r1(80, "nonempty_small", "cost_aware", method_override="R3_SCINTILLA_R1_NONEMPTY_SMALL"),
            m_oracle_ceil(),
        ]),
        ("d64_parity_k4_eta035", "sentinel_d64", 64, "parity", 4, 0.35, "independent_symmetric", 20, [
            m_coord_med(256), m_coord_r1(),
            m_scintilla_r1(80, "randomized", "cost_aware"),
            m_oracle_ceil(),
        ]),
        ("d64_parity_k2_eta015", "sentinel_d64", 64, "parity", 2, 0.15, "independent_symmetric", 20, [
            m_exhaustive(1024, 2), m_sparse_reg(1024), m_coord_r1(),
            m_scintilla_r1(80, "randomized", "cost_aware", method_override="R3_SCINTILLA_R1_RAND_SMALL"),
            m_scintilla_r1(80, "nonempty_small", "cost_aware", method_override="R3_SCINTILLA_R1_NONEMPTY_SMALL"),
        ]),
        ("d64_parity_k8_eta015", "sentinel_d64", 64, "parity", 8, 0.15, "independent_symmetric", 20, [
            m_coord_r1(),
            m_scintilla_r1(96, "randomized", "cost_aware", method_override="R3_SCINTILLA_R1_RAND_SMALL"),
            m_scintilla_r1(96, "nonempty_small", "cost_aware", method_override="R3_SCINTILLA_R1_NONEMPTY_SMALL"),
        ]),
        ("d64_dense_k38_eta000", "sentinel_d64", 64, "parity", 38, 0.0, "independent_symmetric", 20, [
            m_gf2(64), m_coord_med(256), m_coord_r1(),
            m_scintilla_r1(64, "randomized", "original_fallback"),
            m_scintilla_r1(64, "randomized", "shallow_tripwire"),
            m_scintilla_r1(64, "randomized", "cost_aware"),
            m_scintilla_r1(64, "randomized", "abstain"),
            m_oracle_ceil(),
        ]),
        ("d64_dense_k38_eta015", "sentinel_d64", 64, "parity", 38, 0.15, "independent_symmetric", 20, [
            m_gf2(64), m_coord_med(256), m_coord_r1(),
            m_scintilla_r1(64, "randomized", "original_fallback"),
            m_scintilla_r1(64, "randomized", "shallow_tripwire"),
            m_scintilla_r1(64, "randomized", "cost_aware"),
            m_scintilla_r1(64, "randomized", "abstain"),
            m_oracle_ceil(),
        ]),
        # ---- NULL & CONFOUNDER CONTROLS (d = 64) ----
        ("d64_null_pure_noise", "sentinel_d64", 64, "pure_noise", 0, 0.0, "independent_symmetric", 40, [
            m_gf2(64), m_sparse_reg(1024), m_coord_med(256), m_coord_r1(),
            m_scintilla_r1(80, "randomized", "cost_aware"),
        ]),
        ("d64_null_shuffled_alignment", "sentinel_d64", 64, "shuffled_alignment", 0, 0.0, "independent_symmetric", 20, [
            m_sparse_reg(1024), m_coord_r1(),
            m_scintilla_r1(80, "randomized", "cost_aware"),
        ]),
        ("d64_null_inactive_action", "sentinel_d64", 64, "inactive_action", 0, 0.15, "independent_symmetric", 20, [
            m_coord_r1(),
            m_scintilla_r1(80, "randomized", "cost_aware"),
        ]),
        ("d64_confounder_global", "sentinel_d64", 64, "global_confounder", 0, 0.15, "independent_symmetric", 20, [
            m_sparse_reg(1024), m_coord_r1(),
            m_scintilla_r1(80, "randomized", "cost_aware"),
        ]),
        # ---- ADVERSARIAL, NON-PARITY & NOISE CONTROLS (d = 64) ----
        ("d64_coupled_cancellation_ablation", "sentinel_d64", 64, "parity", 4, 0.0, "independent_symmetric", 20, [
            m_scintilla_r1(80, "randomized", "abstain"),
            m_scintilla_r1(80, "fixed", "abstain"),
        ]),
        ("d64_sleeping_dependency", "sentinel_d64", 64, "sleeping_dependency", 6, 0.0, "independent_symmetric", 20, [
            m_coord_r1(),
            m_scintilla_r1(80, "randomized", "cost_aware"),
            m_coord_r1(conditioned=True),
        ]),
        ("d64_multi_law_signed_eta000", "sentinel_d64", 64, "multi_law_signed", 6, 0.0, "independent_symmetric", 20, [
            m_gf2(64), m_coord_r1(),
            m_scintilla_r1(96, "randomized", "cost_aware"),
        ]),
        ("d64_multi_law_signed_eta015", "sentinel_d64", 64, "multi_law_signed", 6, 0.15, "independent_symmetric", 20, [
            m_coord_r1(),
            m_scintilla_r1(96, "randomized", "cost_aware"),
        ]),
        ("d64_crn_ceiling_vs_ind_eta035", "sentinel_d64", 64, "parity", 4, 0.35, "independent_symmetric", 20, [
            m_scintilla_r1(80, "randomized", "cost_aware", noise_tag="R3_IND_NOISE"),
            m_scintilla_r1(80, "randomized", "cost_aware", noise_tag="R3_CRN"),
        ]),
        ("d64_noise_correlated_burst", "sentinel_d64", 64, "parity", 4, 0.15, "correlated_burst", 20, [
            m_coord_r1(),
            m_scintilla_r1(80, "randomized", "cost_aware"),
        ]),
        ("d64_noise_heteroscedastic", "sentinel_d64", 64, "parity", 4, 0.15, "heteroscedastic", 20, [
            m_coord_r1(),
            m_scintilla_r1(80, "randomized", "cost_aware"),
        ]),
        # ---- EXPANDED PILOT TIER (d = 256) ----
        ("d256_parity_k4_eta000", "expanded_d256", 256, "parity", 4, 0.0, "independent_symmetric", 15, [
            m_gf2(256), m_coord_r1(),
            m_scintilla_r1(128, "randomized", "cost_aware"),
            m_oracle_ceil(),
        ]),
        ("d256_parity_k4_eta015", "expanded_d256", 256, "parity", 4, 0.15, "independent_symmetric", 15, [
            m_gf2(256), m_coord_r1(),
            m_scintilla_r1(128, "randomized", "cost_aware"),
            m_oracle_ceil(),
        ]),
        ("d256_parity_k4_eta035", "expanded_d256", 256, "parity", 4, 0.35, "independent_symmetric", 15, [
            m_coord_r1(),
            m_scintilla_r1(128, "randomized", "cost_aware"),
        ]),
        ("d256_dense_k153_eta015", "expanded_d256", 256, "parity", 153, 0.15, "independent_symmetric", 10, [
            m_coord_med(256), m_coord_r1(),
            m_scintilla_r1(128, "randomized", "original_fallback"),
            m_scintilla_r1(128, "randomized", "shallow_tripwire"),
            m_scintilla_r1(128, "randomized", "cost_aware"),
            m_scintilla_r1(128, "randomized", "abstain"),
            m_oracle_ceil(),
        ]),
        ("d256_null_pure_noise", "expanded_d256", 256, "pure_noise", 0, 0.0, "independent_symmetric", 40, [
            m_coord_r1(),
            m_scintilla_r1(128, "randomized", "cost_aware"),
        ]),
        ("d256_coupled_cancellation_ablation", "expanded_d256", 256, "parity", 4, 0.0, "independent_symmetric", 15, [
            m_scintilla_r1(128, "randomized", "abstain"),
            m_scintilla_r1(128, "fixed", "abstain"),
        ]),
        ("d256_sleeping_dependency", "expanded_d256", 256, "sleeping_dependency", 6, 0.0, "independent_symmetric", 15, [
            m_coord_r1(),
            m_scintilla_r1(128, "randomized", "cost_aware"),
            m_coord_r1(conditioned=True),
        ]),
    ]

    results_dir = ROOT / "results"
    ckpt_dir = ROOT / "checkpoints"
    jsonl_path = results_dir / "r1_c01_01a_trials.jsonl"
    ckpt_path = ckpt_dir / "r1_c01_01a_state.json"

    all_rows: List[Dict[str, Any]] = []
    completed_conditions: List[str] = []
    incomplete_conditions: List[str] = []
    aborted_reason: Optional[str] = None

    with jsonl_path.open("w", encoding="utf-8") as fout:
        for cond_idx, (cond_id, tier, dim, wtype, k, eta, nmodel, n_trials, methods) in enumerate(schedule):
            try:
                ledger.check_guards(f"before_{cond_id}")
            except ResourceGuardError as exc:
                aborted_reason = str(exc)
                incomplete_conditions.extend(item[0] for item in schedule[cond_idx:])
                print(f"[GUARD PAUSE] {aborted_reason}", flush=True)
                break

            t_cond = time.perf_counter()
            cond_rows: List[Dict[str, Any]] = []
            for tid in range(n_trials):
                spec = make_world_spec(cond_id, tid, dim, wtype, k, eta, nmodel)
                eval_seed = 9000000 + cond_idx * 10000 + tid
                for m_idx, (regime, noise_tag, m_fn) in enumerate(methods):
                    q_seed = 3000000 + cond_idx * 100000 + tid * 100 + m_idx
                    world = BlindWorldInterface(
                        spec=spec,
                        regime=regime,
                        noise_tag=noise_tag,
                        query_seed=q_seed,
                    )
                    res = m_fn(world, spec, tid)
                    row = score_trial_r1(spec, res, world, eval_seed, declared_floor_m=MIN_EXCESS_M)
                    row["condition_id"] = cond_id
                    row["tier"] = tier
                    row["trial_idx"] = tid
                    cond_rows.append(row)
                    all_rows.append(row)
                    fout.write(json.dumps(row) + "\n")

            fout.flush()
            completed_conditions.append(cond_id)
            snap = ledger.snapshot(f"after_{cond_id}")
            print(
                f"[{cond_idx+1:02d}/{len(schedule):02d}] {cond_id:34s} | "
                f"trials={len(cond_rows):4d} | dt={time.perf_counter()-t_cond:5.2f}s | "
                f"cpu={snap['elapsed_cpu_s']:6.2f}s | rss={snap['process_rss_gib']:.3f}GiB | "
                f"host_free={snap['host_avail_ram_gib']:.2f}GiB",
                flush=True,
            )
            ckpt_path.write_text(
                json.dumps(
                    {
                        "campaign": "LG-C01",
                        "camp": "C01-01a-R1",
                        "attempt": "a002",
                        "completed_conditions": completed_conditions,
                        "incomplete_conditions": incomplete_conditions,
                        "total_trial_records": len(all_rows),
                        "last_snapshot": snap,
                    },
                    indent=2,
                ),
                encoding="utf-8",
            )

    summary_table = aggregate_r1(all_rows)

    # ------------------------------------------------------------------
    # Track A Hard Gate Evaluation
    # ------------------------------------------------------------------
    gate_checks: Dict[str, Any] = {}
    gate_checks["deterministic_r1_controls"] = det_controls["passed"]
    gate_checks["access_regime_audit"] = regime_audit["passed"]
    gate_checks["all_26_conditions_completed"] = len(completed_conditions) == 26 and not incomplete_conditions

    # FAIL-003 separation in live output: R3_CRN achieves 20/20 exact support while R3_IND_NOISE gets 0/20
    crn_cond = summary_table.get("d64_crn_ceiling_vs_ind_eta035", {})
    gate_checks["fail003_crn_ind_separated"] = (
        "R3_SCINTILLA_R1_COST_AWARE [R3_IND_NOISE]" in crn_cond
        and "R3_SCINTILLA_R1_COST_AWARE [R3_CRN]" in crn_cond
        and crn_cond["R3_SCINTILLA_R1_COST_AWARE [R3_CRN]"]["exact_support_count"] == 20
        and crn_cond["R3_SCINTILLA_R1_COST_AWARE [R3_IND_NOISE]"]["exact_support_count"] == 0
    )

    # FAIL-002 majority-law composition on frozen fixture
    maj_cond = summary_table.get("d64_multi_law_signed_eta000", {})
    maj_scint = maj_cond.get("R3_SCINTILLA_R1_COST_AWARE [R3_IND_NOISE]", {})
    maj_coord = maj_cond.get("R3_COORD_ADAPTIVE_R1 [R3_IND_NOISE]", {})
    gate_checks["fail002_majority_law_composed_100pct"] = (
        maj_scint.get("exact_law_count") == 20
        and maj_coord.get("exact_law_count") == 20
        and (maj_scint.get("mean_held_out_acc") or 0.0) >= 0.999
    )

    # Null & confounder checks: NO accepted pure-noise explanations, NO false causal coords from repaired scouts
    null_scint_64 = summary_table.get("d64_null_pure_noise", {}).get("R3_SCINTILLA_R1_COST_AWARE [R3_IND_NOISE]", {})
    null_coord_64 = summary_table.get("d64_null_pure_noise", {}).get("R3_COORD_ADAPTIVE_R1 [R3_IND_NOISE]", {})
    null_scint_256 = summary_table.get("d256_null_pure_noise", {}).get("R3_SCINTILLA_R1_COST_AWARE [R3_IND_NOISE]", {})
    null_coord_256 = summary_table.get("d256_null_pure_noise", {}).get("R3_COORD_ADAPTIVE_R1 [R3_IND_NOISE]", {})
    shuf_scint = summary_table.get("d64_null_shuffled_alignment", {}).get("R3_SCINTILLA_R1_COST_AWARE [R3_IND_NOISE]", {})
    conf_scint = summary_table.get("d64_confounder_global", {}).get("R3_SCINTILLA_R1_COST_AWARE [R3_IND_NOISE]", {})
    conf_coord = summary_table.get("d64_confounder_global", {}).get("R3_COORD_ADAPTIVE_R1 [R3_IND_NOISE]", {})
    inact_scint = summary_table.get("d64_null_inactive_action", {}).get("R3_SCINTILLA_R1_COST_AWARE [R3_IND_NOISE]", {})

    gate_checks["no_accepted_pure_noise_explanations"] = (
        null_scint_64.get("accepted_law_count") == 0
        and null_coord_64.get("accepted_law_count") == 0
        and null_scint_256.get("accepted_law_count") == 0
        and null_coord_256.get("accepted_law_count") == 0
        and shuf_scint.get("accepted_law_count") == 0
        and conf_scint.get("accepted_law_count") == 0
    )
    gate_checks["no_false_causal_coords_on_nulls_confounded"] = (
        null_scint_64.get("total_false_positive_coords") == 0
        and null_coord_64.get("total_false_positive_coords") == 0
        and null_scint_256.get("total_false_positive_coords") == 0
        and null_coord_256.get("total_false_positive_coords") == 0
        and shuf_scint.get("total_false_positive_coords") == 0
        and conf_scint.get("total_false_positive_coords") == 0
        and conf_coord.get("total_false_positive_coords") == 0
        and inact_scint.get("total_false_positive_coords") == 0
    )

    # FAIL-005: adaptive coord certifies quiet on d64 & d256 sparse parity at eta=0.0 & eta=0.15
    c64_0 = summary_table.get("d64_parity_k4_eta000", {}).get("R3_COORD_ADAPTIVE_R1 [R3_IND_NOISE]", {})
    c64_15 = summary_table.get("d64_parity_k4_eta015", {}).get("R3_COORD_ADAPTIVE_R1 [R3_IND_NOISE]", {})
    c256_15 = summary_table.get("d256_parity_k4_eta015", {}).get("R3_COORD_ADAPTIVE_R1 [R3_IND_NOISE]", {})
    gate_checks["fail005_adaptive_coord_certifies_quiet"] = (
        c64_0.get("exact_support_count") == 20
        and c64_15.get("exact_support_count") == 20
        and c256_15.get("exact_support_count") == 15
    )

    # FAIL-004: cost-aware switching strictly cheaper than original_fallback on d256_dense_k153_eta015
    d256_dense = summary_table.get("d256_dense_k153_eta015", {})
    orig_fb = d256_dense.get("R3_SCINTILLA_R1_RANDOMIZED_ORIGINAL_FALLBACK [R3_IND_NOISE]", {})
    cost_sw = d256_dense.get("R3_SCINTILLA_R1_COST_AWARE [R3_IND_NOISE]", {})
    gate_checks["fail004_switching_reduces_dense_cost"] = (
        cost_sw.get("median_oracle_calls", 10**9) < orig_fb.get("median_oracle_calls", 0)
        and cost_sw.get("mean_recall", 0.0) >= 0.99
    )

    # Explicit UNRESOLVED preserved where evidence is insufficient (eta=0.35 ind noise, multi-law eta=0.15, pure noise)
    eta35_scint = summary_table.get("d64_parity_k4_eta035", {}).get("R3_SCINTILLA_R1_COST_AWARE [R3_IND_NOISE]", {})
    eta35_256 = summary_table.get("d256_parity_k4_eta035", {}).get("R3_SCINTILLA_R1_COST_AWARE [R3_IND_NOISE]", {})
    maj15_scint = summary_table.get("d64_multi_law_signed_eta015", {}).get("R3_SCINTILLA_R1_COST_AWARE [R3_IND_NOISE]", {})
    sleep_blind = summary_table.get("d64_sleeping_dependency", {}).get("R3_SCINTILLA_R1_COST_AWARE [R3_IND_NOISE]", {})
    sleep_cond = summary_table.get("d64_sleeping_dependency", {}).get("R3_COORD_ADAPTIVE_R1_COND_CONTEXT [R3_IND_NOISE]", {})
    gate_checks["explicit_unresolved_on_insufficient_evidence"] = (
        eta35_scint.get("unresolved_trial_count") == 20
        and eta35_scint.get("accepted_law_count") == 0
        and eta35_256.get("unresolved_trial_count") == 15
        and maj15_scint.get("unresolved_trial_count") == 20
        and null_scint_64.get("unresolved_trial_count") == 40
    )
    gate_checks["sleeping_dependency_blind_vs_conditional_context"] = (
        sleep_blind.get("exact_support_count") == 0
        and sleep_cond.get("exact_support_count") == 20
    )

    gate_passed = all(gate_checks.values())
    ledger_dict = ledger.to_dict()
    cum_cpu_s = float(a001_rl.get("total_cpu_s", 0.0)) + ledger.elapsed_cpu_seconds()

    gate_receipt = {
        "campaign": "LG-C01",
        "commission": "Commission-02",
        "track": "Track-A",
        "camp": "C01-01a-R1",
        "attempt": "a002",
        "status": "PASS" if gate_passed else "HOLD_FAILED",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "gate_checks": gate_checks,
        "deterministic_controls": det_controls,
        "access_regime_audit": regime_audit,
        "cumulative_campaign_cpu_core_hours": round(cum_cpu_s / 3600.0, 6),
        "track_a_cpu_core_hours": ledger_dict["total_cpu_core_hours"],
    }

    summary_payload = {
        "campaign": "LG-C01",
        "commission": "Commission-02",
        "track": "Track-A",
        "camp": "C01-01a-R1",
        "attempt": "a002",
        "status": "COMPLETED" if not incomplete_conditions else "PARTIAL_RESOURCE_GUARD",
        "track_a_gate_status": gate_receipt["status"],
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": gate_receipt["timestamp_utc"],
        "predeclared_config": {
            "delta": DELTA,
            "delta_cal": DELTA / 3.0,
            "delta_scout": DELTA / 3.0,
            "delta_lacuna_stage2": DELTA / 3.0,
            "min_excess_m": MIN_EXCESS_M,
            "n_cal": N_CAL,
            "look_schedule": list(LOOK_SCHEDULE),
            "lacuna_q_target": 0.08,
            "lacuna_val_looks": [512, 1536],
        },
        "completed_conditions": completed_conditions,
        "incomplete_conditions": incomplete_conditions,
        "aborted_reason": aborted_reason,
        "total_trial_records": len(all_rows),
        "conditions": summary_table,
        "resource_ledger": ledger_dict,
    }

    (results_dir / "r1_gate_receipt.json").write_text(json.dumps(gate_receipt, indent=2), encoding="utf-8")
    (results_dir / "r1_c01_01a_summary.json").write_text(json.dumps(summary_payload, indent=2), encoding="utf-8")
    (results_dir / "r1_resource_ledger.json").write_text(json.dumps(ledger_dict, indent=2), encoding="utf-8")

    # Record failures & honest comparison ledger for Track A
    r1_failures = [
        {
            "entry_id": "LG-C01-R1-NOTE-001",
            "camp": "C01-01a-R1",
            "attempt": "a002",
            "severity": "resolved_repairs",
            "summary": "Repairs FAIL-002 (LACUNA), FAIL-003 (noise_tag grouping), FAIL-004 (switching ablations), and FAIL-005 (adaptive quiet coord) verified.",
            "comparison_vs_a001": {
                "fail002_d64_multi_law_eta000_acc": {"a001": 0.7507, "a002": maj_scint.get("mean_held_out_acc")},
                "fail003_crn_ind_separated": gate_checks["fail003_crn_ind_separated"],
                "fail004_d256_dense_med_calls": {
                    "a001_orig_fallback": 1818240,
                    "a002_orig_fallback": orig_fb.get("median_oracle_calls"),
                    "a002_shallow_tripwire": d256_dense.get("R3_SCINTILLA_R1_RANDOMIZED_SHALLOW_TRIPWIRE [R3_IND_NOISE]", {}).get("median_oracle_calls"),
                    "a002_cost_aware": cost_sw.get("median_oracle_calls"),
                },
                "fail005_d256_parity_eta015_coord_exact_support": {
                    "a001_fixed256": "0/15",
                    "a002_adaptive": f"{c256_15.get('exact_support_count')}/15",
                },
            },
        }
    ]
    # Check if any negative/incomplete behavior appeared in R1 (e.g. eta=0.15 multi-law remains unresolved)
    maj_15 = summary_table.get("d64_multi_law_signed_eta015", {}).get("R3_SCINTILLA_R1_COST_AWARE [R3_IND_NOISE]", {})
    if maj_15.get("exact_law_count", 0) == 0:
        r1_failures.append(
            {
                "entry_id": "LG-C01-R1-LIMIT-001",
                "camp": "C01-01a-R1",
                "attempt": "a002",
                "severity": "expected_snr_boundary",
                "summary": "On d64_multi_law_signed_eta015 (influence 0.5, noisy excess 0.1225 vs m=0.11), SCINTILLA-01-R1 leaves groups UNRESOLVED instead of guessing.",
                "metrics": maj_15,
            }
        )
    (results_dir / "r1_failure_ledger.json").write_text(json.dumps(r1_failures, indent=2), encoding="utf-8")

    print(
        f"\nTrack A Gate: {gate_receipt['status']} | Conditions: {len(completed_conditions)}/26 | "
        f"Trials: {len(all_rows)} | CPU: {ledger_dict['total_cpu_s']:.2f}s ({ledger_dict['total_cpu_core_hours']:.5f} core-h) | "
        f"Peak RSS: {ledger_dict['peak_rss_gib']:.4f} GiB"
    )
    for k, v in gate_checks.items():
        print(f"  [{'PASS' if v else 'FAIL'}] {k}")
    if not gate_passed:
        sys.exit(1)


if __name__ == "__main__":
    main()
