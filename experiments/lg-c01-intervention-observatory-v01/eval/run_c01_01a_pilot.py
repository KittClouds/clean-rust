"""C01-01a Bounded Influence Observatory Pilot Runner.

Enforces:
- Hard prerequisite check: C01-00 receipt must be PASS.
- Live host RAM (>= 2.5 GiB), process RSS (<= 2.0 GiB), and CPU core-hour (<= 4.0h) guards.
- Per-condition checkpointing and per-trial JSONL persistence.
- Strict separation of world generation, blind learner interface, and disjoint held-out evaluation.
- Exact confidence intervals (Wilson / Clopper-Pearson one-sided upper bound for 0-failure nulls).
"""

from __future__ import annotations

import json
import math
import sys
import time
from collections import defaultdict
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import (
    ResourceGuardError,
    ResourceLedger,
    configure_single_thread_blas,
)

configure_single_thread_blas()

import numpy as np

from sim.terra01 import RegimeViolationError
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
    run_r3_coord_repeat_cal,
    run_r3_oracle_support_ceiling,
    run_r3_scintilla_01,
)


def wilson_ci_95(successes: int, n: int) -> Tuple[float, float]:
    if n <= 0:
        return (0.0, 1.0)
    z = 1.959963984540054
    p = successes / n
    denom = 1.0 + z * z / n
    center = (p + z * z / (2.0 * n)) / denom
    half = (z * math.sqrt((p * (1.0 - p) + z * z / (4.0 * n)) / n)) / denom
    return (round(max(0.0, center - half), 5), round(min(1.0, center + half), 5))


def exact_zero_failure_ucb_95(failures: int, n: int) -> Optional[float]:
    if n <= 0 or failures != 0:
        return None
    return round(1.0 - (0.05 ** (1.0 / n)), 5)


def make_world_spec(
    condition_id: str,
    trial_idx: int,
    dim: int,
    world_type: str,
    k: int,
    eta: float,
    noise_model: str = "independent_symmetric",
    base_seed: int = 700000,
) -> WorldSpec:
    # Deterministic independent world/support/sign seed per (condition, trial)
    cond_hash = sum((i + 1) * ord(ch) for i, ch in enumerate(condition_id)) % 100000
    w_seed = base_seed + cond_hash * 100 + trial_idx
    rng = np.random.Generator(np.random.PCG64(w_seed))

    if world_type in ("pure_noise", "shuffled_alignment", "inactive_action", "global_confounder"):
        support: Tuple[int, ...] = ()
        sign = 1
    elif world_type == "multi_law_signed":
        support = tuple(sorted(int(i) for i in rng.choice(dim, size=6, replace=False)))
        sign = 1
    elif world_type == "sleeping_dependency":
        # 1 target + r=5 gates -> 6 coordinates, first is target
        chosen = [int(i) for i in rng.choice(dim, size=6, replace=False)]
        support = tuple(chosen)
        sign = 1
    else:
        support = tuple(sorted(int(i) for i in rng.choice(dim, size=k, replace=False)))
        sign = int(rng.choice([-1, 1]))

    return WorldSpec(
        world_id=f"{condition_id}_t{trial_idx:03d}",
        world_type=world_type,
        dim=dim,
        support=support,
        sign=sign,
        eta=eta,
        noise_model=noise_model,
        seed=w_seed,
    )


def score_trial(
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

    # Exact support match requires exact discovered set AND zero unresolved ambiguity
    exact_support = (disc_set == true_set) and (len(unres_set) == 0) and (res.status == "RESOLVED")
    any_false_discovery = fp > 0

    # Detectable-scope metrics at declared floor m
    true_infs = analytical_coordinate_influences(spec)
    detectable_set = set(int(i) for i in np.flatnonzero(true_infs > declared_floor_m))
    tp_det = len(detectable_set & disc_set)
    prec = (tp / len(disc_set)) if len(disc_set) > 0 else (1.0 if len(true_set) == 0 else 0.0)
    rec = (tp / len(true_set)) if len(true_set) > 0 else 1.0
    rec_det = (tp_det / len(detectable_set)) if len(detectable_set) > 0 else 1.0

    # Exact law recovery (separate from support recovery)
    if spec.world_type == "parity":
        exact_law = (
            exact_support
            and res.recovered_law_kind == "parity_monomial"
            and res.recovered_sign == spec.sign
        )
    elif spec.world_type in ("pure_noise", "shuffled_alignment", "inactive_action", "global_confounder"):
        exact_law = (len(disc_set) == 0) and (len(unres_set) == 0) and (res.status == "RESOLVED")
    else:
        exact_law = False

    held_out = evaluate_held_out(
        spec=spec,
        predict_fn=res.predict_fn,
        seen_hashes=world.seen_hashes(),
        eval_seed=eval_seed,
        n_test=512,
    )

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
        "tp": tp,
        "fp": fp,
        "fn": fn,
        "any_false_discovery": any_false_discovery,
        "precision": round(prec, 5),
        "recall": round(rec, 5),
        "recall_at_declared_floor": round(rec_det, 5),
        "unresolved_coords_count": len(unres_set),
        "discovered_count": len(disc_set),
        "held_out_clean_acc": held_out["held_out_clean_acc"],
        "n_test_disjoint": held_out["n_test_disjoint"],
        "cost": res.cost,
        "metadata": res.metadata,
    }


def run_access_regime_audit() -> Dict[str, Any]:
    """Verify R2 cannot silently exercise R3 clone/reset counterfactual privileges."""
    spec = make_world_spec("audit_r2", 0, dim=64, world_type="parity", k=4, eta=0.0)
    w_r2 = BlindWorldInterface(spec, regime="R2", noise_tag="R2_FEASIBLE", query_seed=999)
    r2_blocks_scintilla = False
    r2_blocks_coord = False
    try:
        run_r3_scintilla_01(w_r2, n_cal=32, look_schedule=(16,), max_node_visits=8)
    except RegimeViolationError:
        r2_blocks_scintilla = True

    w_r2b = BlindWorldInterface(spec, regime="R2", noise_tag="R2_FEASIBLE", query_seed=1000)
    try:
        run_r3_coord_repeat_cal(w_r2b, probes_per_dim=8, n_cal=16)
    except RegimeViolationError:
        r2_blocks_coord = True

    # Verify R2 sequential single-timeline step DOES work without clone
    mask = np.zeros(64, dtype=bool)
    mask[0] = True
    w_r2b.r2_step_flip(mask)
    r2_allows_seq_step = w_r2b.cost.oracle_calls >= 2

    # Verify R0 blocks repeat calibration
    w_r0 = BlindWorldInterface(spec, regime="R0", noise_tag="R0_PASSIVE", query_seed=1001)
    r0_blocks_repeat = False
    try:
        w_r0.repeat_noop_pairs(16)
    except RegimeViolationError:
        r0_blocks_repeat = True

    return {
        "passed": all([r2_blocks_scintilla, r2_blocks_coord, r2_allows_seq_step, r0_blocks_repeat]),
        "r2_blocks_scintilla_paired_counterfactual": r2_blocks_scintilla,
        "r2_blocks_coord_paired_counterfactual": r2_blocks_coord,
        "r2_allows_single_timeline_step": r2_allows_seq_step,
        "r0_blocks_repeat_calibration": r0_blocks_repeat,
    }


def aggregate_condition_rows(rows: List[Dict[str, Any]]) -> Dict[str, Any]:
    by_key: Dict[Tuple[str, str], List[Dict[str, Any]]] = defaultdict(list)
    for r in rows:
        by_key[(r["condition_id"], r["method"])].append(r)

    summary: Dict[str, Dict[str, Any]] = {}
    for (cond_id, method), grp in sorted(by_key.items()):
        n = len(grp)
        ex_sup = sum(1 for r in grp if r["exact_support"])
        ex_law = sum(1 for r in grp if r["exact_law"])
        fwer_n = sum(1 for r in grp if r["any_false_discovery"])
        total_fp = sum(r["fp"] for r in grp)
        unres_trials = sum(1 for r in grp if r["status"] != "RESOLVED")
        accs = [r["held_out_clean_acc"] for r in grp if r["held_out_clean_acc"] is not None]
        calls = [r["cost"]["oracle_calls"] for r in grp]
        copies = [r["cost"]["state_copies"] for r in grp]
        actuated = [r["cost"]["variables_actuated"] for r in grp]
        rbits = [r["cost"]["random_bits_generated"] for r in grp]
        cpu_s = [r["cost"]["cpu_time_s"] for r in grp]
        wall_s = [r["cost"]["wall_time_s"] for r in grp]
        prec_vals = [r["precision"] for r in grp]
        rec_vals = [r["recall"] for r in grp]

        summary.setdefault(cond_id, {})[method] = {
            "n_trials": n,
            "regime": grp[0]["regime"],
            "noise_tag": grp[0]["noise_tag"],
            "exact_support_count": ex_sup,
            "exact_support_rate": round(ex_sup / n, 5),
            "exact_support_ci95": wilson_ci_95(ex_sup, n),
            "exact_law_count": ex_law,
            "exact_law_rate": round(ex_law / n, 5),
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


def main() -> None:
    # 0. Verify C01-00 hard prerequisite
    c00_path = ROOT / "results" / "c01_00_receipt.json"
    if not c00_path.exists():
        print("ERROR: C01-00 receipt missing. Cannot launch C01-01a.", file=sys.stderr)
        sys.exit(2)
    c00 = json.loads(c00_path.read_text(encoding="utf-8"))
    if c00.get("status") != "PASS":
        print(f"ERROR: C01-00 gate status is {c00.get('status')}. C01-01a HELD.", file=sys.stderr)
        sys.exit(2)

    ledger = ResourceLedger()
    # Charge C01-00 CPU/wall time into cumulative envelope!
    c00_rl = c00.get("resource_ledger", {})
    ledger.add_prior_usage(
        cpu_seconds=float(c00_rl.get("total_cpu_s", 0.0)),
        wall_seconds=float(c00_rl.get("total_wall_s", 0.0)),
    )
    ledger.check_guards("c01_01a_launch")

    # Access-regime audit
    regime_audit = run_access_regime_audit()
    if not regime_audit["passed"]:
        print(f"ERROR: Access regime audit failed: {regime_audit}", file=sys.stderr)
        sys.exit(3)

    # Predeclared SCINTILLA-01 and coordinate pilot parameters (FROZEN before execution)
    DELTA = 0.01
    MIN_EXCESS_M = 0.11
    N_CAL = 2048
    LOOK_SCHEDULE = (128, 256, 512, 1024, 3072)

    # Helper builders for each method
    def m_gf2(dim: int) -> Tuple[str, str, Callable[[BlindWorldInterface, WorldSpec, int], DiscoveryResult]]:
        # Pass d + 48 samples so rank is full w.h.p. over F_2
        return ("R0", "R0_PASSIVE", lambda w, sp, tid: run_r0_gf2_passive(w, n_samples=dim + 48))

    def m_sparse_reg(n_s: int) -> Tuple[str, str, Callable[[BlindWorldInterface, WorldSpec, int], DiscoveryResult]]:
        return ("R0", "R0_PASSIVE", lambda w, sp, tid: run_r0_passive_sparse_reg(w, n_samples=n_s, delta=DELTA))

    def m_rand_search(n_s: int, order: int) -> Tuple[str, str, Callable[[BlindWorldInterface, WorldSpec, int], DiscoveryResult]]:
        return (
            "R0",
            "R0_PASSIVE",
            lambda w, sp, tid: run_r0_uniform_random_search(
                w, n_samples=n_s, n_candidates=2048, order=order, delta=DELTA, seed=50000 + tid
            ),
        )

    def m_exhaustive(n_s: int, order: int) -> Tuple[str, str, Callable[[BlindWorldInterface, WorldSpec, int], DiscoveryResult]]:
        return (
            "R0",
            "R0_PASSIVE",
            lambda w, sp, tid: run_r0_exhaustive_moments(w, n_samples=n_s, order=order, delta=DELTA),
        )

    def m_coord_med(ppd: int) -> Tuple[str, str, Callable[[BlindWorldInterface, WorldSpec, int], DiscoveryResult]]:
        return (
            "R3",
            "R3_IND_NOISE",
            lambda w, sp, tid: run_r3_coord_median(w, probes_per_dim=ppd, stage2_samples=256, delta=DELTA),
        )

    def m_coord_rep(
        ppd: int,
        noise_tag: str = "R3_IND_NOISE",
        min_m: float = MIN_EXCESS_M,
        n_cal: int = N_CAL,
        conditioned: bool = False,
    ) -> Tuple[str, str, Callable[[BlindWorldInterface, WorldSpec, int], DiscoveryResult]]:
        def _fn(w: BlindWorldInterface, sp: WorldSpec, tid: int) -> DiscoveryResult:
            cond_vals = None
            if conditioned and sp.world_type == "sleeping_dependency":
                # Targeted context check: hold gates at +1 to verify conditional influence I_i(f|C)
                cond_vals = {g: 1 for g in sp.support[1:]}
            res = run_r3_coord_repeat_cal(
                w,
                probes_per_dim=ppd,
                n_cal=n_cal,
                stage2_samples=256,
                delta=DELTA,
                min_excess_m=min_m,
                conditioned_values=cond_vals,
            )
            if conditioned:
                res.method = "R3_COORD_REPEAT_CAL_COND_CONTEXT"
            elif ppd != 256:
                res.method = f"R3_COORD_REPEAT_CAL_P{ppd}"
            return res

        return ("R3", noise_tag, _fn)

    def m_scintilla(
        max_visits: int,
        mask_mode: str = "randomized",
        dense_policy: str = "coord_fallback",
        noise_tag: str = "R3_IND_NOISE",
        min_m: float = MIN_EXCESS_M,
        n_cal: int = N_CAL,
        looks: Tuple[int, ...] = LOOK_SCHEDULE,
    ) -> Tuple[str, str, Callable[[BlindWorldInterface, WorldSpec, int], DiscoveryResult]]:
        return (
            "R3",
            noise_tag,
            lambda w, sp, tid: run_r3_scintilla_01(
                w,
                delta=DELTA,
                min_excess_m=min_m,
                look_schedule=looks,
                n_cal=n_cal,
                max_node_visits=max_visits,
                mask_mode=mask_mode,
                dense_policy=dense_policy,
                stage2_samples=256,
                scout_seed=800000 + tid * 31 + sp.dim,
            ),
        )

    def m_oracle_ceil() -> Tuple[str, str, Callable[[BlindWorldInterface, WorldSpec, int], DiscoveryResult]]:
        return (
            "R3",
            "CEILING_ONLY",
            lambda w, sp, tid: run_r3_oracle_support_ceiling(w, sp.support, stage2_samples=256, delta=DELTA),
        )

    # Predeclared Sentinel (d=64) + Expanded Pilot (d=256) Schedule
    # (condition_id, tier, dim, world_type, k, eta, noise_model, n_trials, method_list)
    schedule: List[Tuple[str, str, int, str, int, float, str, int, List[Any]]] = [
        # ---- SENTINEL TIER (d = 64) ----
        (
            "d64_parity_k4_eta000",
            "sentinel_d64",
            64,
            "parity",
            4,
            0.0,
            "independent_symmetric",
            20,
            [
                m_gf2(64),
                m_sparse_reg(1024),
                m_rand_search(1024, 4),
                m_exhaustive(1024, 4),
                m_coord_med(256),
                m_coord_rep(256),
                m_scintilla(max_visits=80),
                m_oracle_ceil(),
            ],
        ),
        (
            "d64_parity_k4_eta015",
            "sentinel_d64",
            64,
            "parity",
            4,
            0.15,
            "independent_symmetric",
            20,
            [
                m_gf2(64),
                m_sparse_reg(1024),
                m_rand_search(1024, 4),
                m_coord_med(256),
                m_coord_rep(256),
                m_scintilla(max_visits=80),
                m_oracle_ceil(),
            ],
        ),
        (
            "d64_parity_k4_eta025",
            "sentinel_d64",
            64,
            "parity",
            4,
            0.25,
            "independent_symmetric",
            20,
            [
                m_coord_med(256),
                m_coord_rep(256),
                m_coord_rep(1024),
                m_scintilla(max_visits=80),
                m_oracle_ceil(),
            ],
        ),
        (
            "d64_parity_k4_eta035",
            "sentinel_d64",
            64,
            "parity",
            4,
            0.35,
            "independent_symmetric",
            20,
            [
                m_coord_med(256),
                m_coord_rep(256),
                m_coord_rep(1024),
                m_scintilla(max_visits=80),
                m_oracle_ceil(),
            ],
        ),
        (
            "d64_parity_k2_eta015",
            "sentinel_d64",
            64,
            "parity",
            2,
            0.15,
            "independent_symmetric",
            20,
            [
                m_exhaustive(1024, 2),
                m_sparse_reg(1024),
                m_coord_rep(256),
                m_scintilla(max_visits=80),
            ],
        ),
        (
            "d64_parity_k8_eta015",
            "sentinel_d64",
            64,
            "parity",
            8,
            0.15,
            "independent_symmetric",
            20,
            [
                m_coord_rep(256),
                m_scintilla(max_visits=96),
            ],
        ),
        (
            "d64_dense_k38_eta000",
            "sentinel_d64",
            64,
            "parity",
            38,
            0.0,
            "independent_symmetric",
            20,
            [
                m_gf2(64),
                m_coord_med(256),
                m_coord_rep(256),
                m_scintilla(max_visits=64, dense_policy="coord_fallback"),
                m_scintilla(max_visits=64, dense_policy="abstain"),
                m_oracle_ceil(),
            ],
        ),
        (
            "d64_dense_k38_eta015",
            "sentinel_d64",
            64,
            "parity",
            38,
            0.15,
            "independent_symmetric",
            20,
            [
                m_gf2(64),
                m_coord_med(256),
                m_coord_rep(256),
                m_scintilla(max_visits=64, dense_policy="coord_fallback"),
                m_scintilla(max_visits=64, dense_policy="abstain"),
                m_oracle_ceil(),
            ],
        ),
        # ---- NULL & CONFOUNDER CONTROLS (d = 64) ----
        (
            "d64_null_pure_noise",
            "sentinel_d64",
            64,
            "pure_noise",
            0,
            0.0,
            "independent_symmetric",
            40,
            [
                m_gf2(64),
                m_sparse_reg(1024),
                m_coord_med(256),
                m_coord_rep(256),
                m_scintilla(max_visits=80),
            ],
        ),
        (
            "d64_null_shuffled_alignment",
            "sentinel_d64",
            64,
            "shuffled_alignment",
            0,
            0.0,
            "independent_symmetric",
            20,
            [
                m_sparse_reg(1024),
                m_coord_rep(256),
                m_scintilla(max_visits=80),
            ],
        ),
        (
            "d64_null_inactive_action",
            "sentinel_d64",
            64,
            "inactive_action",
            0,
            0.15,
            "independent_symmetric",
            20,
            [
                m_coord_rep(256),
                m_scintilla(max_visits=80),
            ],
        ),
        (
            "d64_confounder_global",
            "sentinel_d64",
            64,
            "global_confounder",
            0,
            0.15,
            "independent_symmetric",
            20,
            [
                m_sparse_reg(1024),
                m_coord_rep(256),
                m_scintilla(max_visits=80),
            ],
        ),
        # ---- ADVERSARIAL, NON-PARITY & NOISE-MODEL CONTROLS (d = 64) ----
        (
            "d64_coupled_cancellation_ablation",
            "sentinel_d64",
            64,
            "parity",
            4,
            0.0,
            "independent_symmetric",
            20,
            [
                m_scintilla(max_visits=80, mask_mode="randomized", dense_policy="abstain"),
                m_scintilla(max_visits=80, mask_mode="fixed", dense_policy="abstain"),
            ],
        ),
        (
            "d64_sleeping_dependency",
            "sentinel_d64",
            64,
            "sleeping_dependency",
            6,
            0.0,
            "independent_symmetric",
            20,
            [
                m_coord_rep(256),
                m_scintilla(max_visits=80),
                m_coord_rep(256, conditioned=True),
            ],
        ),
        (
            "d64_multi_law_signed_eta000",
            "sentinel_d64",
            64,
            "multi_law_signed",
            6,
            0.0,
            "independent_symmetric",
            20,
            [
                m_gf2(64),
                m_coord_rep(256),
                m_scintilla(max_visits=96),
            ],
        ),
        (
            "d64_multi_law_signed_eta015",
            "sentinel_d64",
            64,
            "multi_law_signed",
            6,
            0.15,
            "independent_symmetric",
            20,
            [
                m_coord_rep(256),
                m_scintilla(max_visits=96),
            ],
        ),
        (
            "d64_crn_ceiling_vs_ind_eta035",
            "sentinel_d64",
            64,
            "parity",
            4,
            0.35,
            "independent_symmetric",
            20,
            [
                m_scintilla(max_visits=80, noise_tag="R3_IND_NOISE"),
                m_scintilla(max_visits=80, noise_tag="R3_CRN"),
            ],
        ),
        (
            "d64_noise_correlated_burst",
            "sentinel_d64",
            64,
            "parity",
            4,
            0.15,
            "correlated_burst",
            20,
            [
                m_coord_rep(256),
                m_scintilla(max_visits=80),
            ],
        ),
        (
            "d64_noise_heteroscedastic",
            "sentinel_d64",
            64,
            "parity",
            4,
            0.15,
            "heteroscedastic",
            20,
            [
                m_coord_rep(256),
                m_scintilla(max_visits=80),
            ],
        ),
        # ---- EXPANDED PILOT TIER (d = 256) ----
        (
            "d256_parity_k4_eta000",
            "expanded_d256",
            256,
            "parity",
            4,
            0.0,
            "independent_symmetric",
            15,
            [
                m_gf2(256),
                m_coord_rep(256),
                m_scintilla(max_visits=128),
                m_oracle_ceil(),
            ],
        ),
        (
            "d256_parity_k4_eta015",
            "expanded_d256",
            256,
            "parity",
            4,
            0.15,
            "independent_symmetric",
            15,
            [
                m_gf2(256),
                m_coord_rep(256),
                m_scintilla(max_visits=128),
                m_oracle_ceil(),
            ],
        ),
        (
            "d256_parity_k4_eta035",
            "expanded_d256",
            256,
            "parity",
            4,
            0.35,
            "independent_symmetric",
            15,
            [
                m_coord_rep(256),
                m_scintilla(max_visits=128),
            ],
        ),
        (
            "d256_dense_k153_eta015",
            "expanded_d256",
            256,
            "parity",
            153,
            0.15,
            "independent_symmetric",
            10,
            [
                m_coord_med(256),
                m_coord_rep(256),
                m_scintilla(max_visits=128, dense_policy="coord_fallback"),
                m_scintilla(max_visits=128, dense_policy="abstain"),
                m_oracle_ceil(),
            ],
        ),
        (
            "d256_null_pure_noise",
            "expanded_d256",
            256,
            "pure_noise",
            0,
            0.0,
            "independent_symmetric",
            40,
            [
                m_coord_rep(256),
                m_scintilla(max_visits=128),
            ],
        ),
        (
            "d256_coupled_cancellation_ablation",
            "expanded_d256",
            256,
            "parity",
            4,
            0.0,
            "independent_symmetric",
            15,
            [
                m_scintilla(max_visits=128, mask_mode="randomized", dense_policy="abstain"),
                m_scintilla(max_visits=128, mask_mode="fixed", dense_policy="abstain"),
            ],
        ),
        (
            "d256_sleeping_dependency",
            "expanded_d256",
            256,
            "sleeping_dependency",
            6,
            0.0,
            "independent_symmetric",
            15,
            [
                m_coord_rep(256),
                m_scintilla(max_visits=128),
                m_coord_rep(256, conditioned=True),
            ],
        ),
    ]

    results_dir = ROOT / "results"
    ckpt_dir = ROOT / "checkpoints"
    results_dir.mkdir(parents=True, exist_ok=True)
    ckpt_dir.mkdir(parents=True, exist_ok=True)

    jsonl_path = results_dir / "c01_01a_trials.jsonl"
    ckpt_path = ckpt_dir / "c01_01a_state.json"

    all_rows: List[Dict[str, Any]] = []
    completed_conditions: List[str] = []
    incomplete_conditions: List[str] = []
    aborted_reason: Optional[str] = None

    with jsonl_path.open("w", encoding="utf-8") as fout:
        for cond_idx, (cond_id, tier, dim, wtype, k, eta, nmodel, n_trials, methods) in enumerate(schedule):
            try:
                snap = ledger.check_guards(f"before_{cond_id}")
            except ResourceGuardError as exc:
                aborted_reason = str(exc)
                incomplete_conditions.extend(item[0] for item in schedule[cond_idx:])
                print(f"[GUARD PAUSE] {aborted_reason}", flush=True)
                break

            t_cond_start = time.perf_counter()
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
                    row = score_trial(spec, res, world, eval_seed, declared_floor_m=MIN_EXCESS_M)
                    row["condition_id"] = cond_id
                    row["tier"] = tier
                    row["trial_idx"] = tid
                    cond_rows.append(row)
                    all_rows.append(row)
                    fout.write(json.dumps(row) + "\n")

            fout.flush()
            completed_conditions.append(cond_id)
            snap_after = ledger.snapshot(f"after_{cond_id}")
            dt_cond = time.perf_counter() - t_cond_start
            print(
                f"[{cond_idx+1:02d}/{len(schedule):02d}] {cond_id:34s} | "
                f"trials={len(cond_rows):4d} | dt={dt_cond:5.2f}s | "
                f"cpu={snap_after['elapsed_cpu_s']:6.2f}s | "
                f"rss={snap_after['process_rss_gib']:.3f}GiB | "
                f"host_free={snap_after['host_avail_ram_gib']:.2f}GiB",
                flush=True,
            )

            # Checkpoint after every condition
            ckpt_payload = {
                "campaign": "LG-C01",
                "camp": "C01-01a",
                "completed_conditions": completed_conditions,
                "incomplete_conditions": incomplete_conditions,
                "total_trial_records": len(all_rows),
                "last_snapshot": snap_after,
            }
            ckpt_path.write_text(json.dumps(ckpt_payload, indent=2), encoding="utf-8")

    summary_table = aggregate_condition_rows(all_rows)
    ledger_dict = ledger.to_dict()

    summary_payload = {
        "campaign": "LG-C01",
        "camp": "C01-01a",
        "status": "COMPLETED" if not incomplete_conditions else "PARTIAL_RESOURCE_GUARD",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "predeclared_config": {
            "delta": DELTA,
            "min_excess_m": MIN_EXCESS_M,
            "n_cal": N_CAL,
            "look_schedule": list(LOOK_SCHEDULE),
            "c01_00_gate_status": c00.get("status"),
        },
        "access_regime_audit": regime_audit,
        "completed_conditions": completed_conditions,
        "incomplete_conditions": incomplete_conditions,
        "aborted_reason": aborted_reason,
        "total_trial_records": len(all_rows),
        "conditions": summary_table,
        "resource_ledger": ledger_dict,
    }

    (results_dir / "c01_01a_summary.json").write_text(
        json.dumps(summary_payload, indent=2), encoding="utf-8"
    )
    (results_dir / "resource_ledger.json").write_text(
        json.dumps(ledger_dict, indent=2), encoding="utf-8"
    )
    print(
        f"\nC01-01a Status: {summary_payload['status']} | "
        f"Conditions: {len(completed_conditions)}/{len(schedule)} | "
        f"Total trial records: {len(all_rows)} | "
        f"Cumulative CPU: {ledger_dict['total_cpu_s']:.2f}s ({ledger_dict['total_cpu_core_hours']:.5f} core-h) | "
        f"Peak RSS: {ledger_dict['peak_rss_gib']:.4f} GiB | "
        f"Min Host Free RAM: {ledger_dict['min_host_free_gib']:.2f} GiB"
    )


if __name__ == "__main__":
    main()
