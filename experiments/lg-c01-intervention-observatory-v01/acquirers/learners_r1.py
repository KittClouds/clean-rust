"""Track A (C01-01a-R1) repaired acquirers and learners.

Preserves a001 acquirers/learners.py completely untouched and implements:
1. LACUNA residual-gated Stage-2 composition (FAIL-002 repair):
   - Independent repeat-pair noise interval [eta_L, eta_U] (never oracle eta!)
   - Predeclared validation looks with Bonferroni allocation and fresh passive samples
   - Calibration/validation incompatibility guard -> UNRESOLVED_MODEL_OR_INSTRUMENT_INCOMPATIBLE
   - Strict worst-case clean-error gate q_U <= q_target (0.08)
   - Multi-factor bounded composition fallback when single-monomial parity fails residual gate
2. SCINTILLA-01 acquisition-switching ablations (FAIL-004 repair):
   - original_fallback (a001 baseline)
   - shallow_occupancy_tripwire (switch if >= 75% of level-2/3 groups ring)
   - cost_aware_switching (switch when estimated remaining coord cost < estimated tree cost)
   - nonempty_small_group_masks ablation (avoid all-zero mask on small groups 2 <= w <= 8)
3. Adaptive quiet certification for coordinate scouting (FAIL-005 repair):
   - Multi-look coordinate schedule with FWER delta = delta_cal/2 + delta/(2*d*L)
   - Early stopping on RING or QUIET_AT_RESOLUTION
"""

from __future__ import annotations

import math
import time
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

import numpy as np

from sim.binary_world import BlindWorldInterface
from acquirers.learners import DiscoveryResult, _hoeffding_radius


def eta_from_disagree(r: float | np.ndarray) -> float | np.ndarray:
    """Invert symmetric label-noise disagreement rate r = 2*eta*(1-eta) for eta < 0.5."""
    clipped = np.clip(r, 0.0, 0.5)
    return 0.5 * (1.0 - np.sqrt(np.maximum(0.0, 1.0 - 2.0 * clipped)))


def lacuna_residual_gate(
    world: BlindWorldInterface,
    predict_fn: Callable[[np.ndarray], np.ndarray],
    eta_lo: float,
    eta_hi: float,
    r_lo_raw: float,
    val_looks: Tuple[int, ...] = (512, 2048),
    delta_val: float = 0.005,
    q_target: float = 0.08,
) -> Dict[str, Any]:
    """Residual-gated candidate acceptance with predeclared looks and incompatibility guard.

    Never reads true eta or true error from WorldSpec.
    """
    L_val = len(val_looks)
    alpha_look = delta_val / max(1, L_val)

    # Check calibration sanity first: if lower bound on repeat disagreement >= 0.5,
    # noise cannot be distinguished from coin flip under homogeneous symmetric model.
    if r_lo_raw >= 0.5:
        return {
            "gate_status": "UNRESOLVED_INSUFFICIENT_EVIDENCE",
            "accepted": False,
            "reason": "calibration_disagreement_reached_chance",
            "val_samples_used": 0,
            "looks_used": 0,
            "q_upper": 1.0,
            "e_hat": None,
            "e_lo": None,
            "e_hi": None,
            "eta_lo": round(eta_lo, 6),
            "eta_hi": round(eta_hi, 6),
        }

    # Draw fresh validation samples incrementally up to predeclared look schedule
    total_err = 0
    n_used = 0
    looks_used = 0
    last_e_hat = 1.0
    last_e_lo = 0.0
    last_e_hi = 1.0
    last_q_u = 1.0

    for target_n in val_looks:
        add_n = target_n - n_used
        looks_used += 1
        Xv, yv = world.sample_passive(add_n)
        yp = predict_fn(Xv)
        total_err += int(np.count_nonzero(yp != yv))
        n_used = target_n

        r_v = _hoeffding_radius(n_used, alpha_look)
        e_hat = total_err / n_used
        e_lo = max(0.0, e_hat - r_v)
        e_hi = min(1.0, e_hat + r_v)

        # Incompatibility guard: under homogeneous symmetric noise eta < 0.5,
        # expected noisy error is eta + (1 - 2*eta)*q in [eta, 1 - eta].
        # If observed validation error upper bound is strictly below eta_lo,
        # calibration and validation intervals are incompatible!
        if e_hi < eta_lo:
            return {
                "gate_status": "UNRESOLVED_MODEL_OR_INSTRUMENT_INCOMPATIBLE",
                "accepted": False,
                "reason": "validation_error_below_calibrated_noise_floor",
                "val_samples_used": n_used,
                "looks_used": looks_used,
                "q_upper": None,
                "e_hat": round(e_hat, 6),
                "e_lo": round(e_lo, 6),
                "e_hi": round(e_hi, 6),
                "eta_lo": round(eta_lo, 6),
                "eta_hi": round(eta_hi, 6),
            }

        # Worst-case clean error over confidence rectangle [eta_lo, eta_hi] x [e_lo, e_hi]
        if e_hi < 0.5 and eta_lo < 0.5:
            q_u = max(0.0, (e_hi - eta_lo) / (1.0 - 2.0 * eta_lo))
        else:
            q_u = 1.0

        last_e_hat, last_e_lo, last_e_hi, last_q_u = e_hat, e_lo, e_hi, q_u

        if q_u <= q_target:
            return {
                "gate_status": "ACCEPTED",
                "accepted": True,
                "reason": "strict_clean_risk_below_target",
                "val_samples_used": n_used,
                "looks_used": looks_used,
                "q_upper": round(q_u, 6),
                "e_hat": round(e_hat, 6),
                "e_lo": round(e_lo, 6),
                "e_hi": round(e_hi, 6),
                "eta_lo": round(eta_lo, 6),
                "eta_hi": round(eta_hi, 6),
            }

        # Early reject if lower bound on clean risk already exceeds target
        if eta_hi < 0.5:
            q_l = max(0.0, (e_lo - eta_hi) / (1.0 - 2.0 * eta_hi))
            if q_l > q_target:
                return {
                    "gate_status": "REJECTED_HIGH_RESIDUAL",
                    "accepted": False,
                    "reason": "clean_risk_lower_bound_exceeds_target",
                    "val_samples_used": n_used,
                    "looks_used": looks_used,
                    "q_upper": round(q_u, 6),
                    "q_lower": round(q_l, 6),
                    "e_hat": round(e_hat, 6),
                    "e_lo": round(e_lo, 6),
                    "e_hi": round(e_hi, 6),
                    "eta_lo": round(eta_lo, 6),
                    "eta_hi": round(eta_hi, 6),
                }

    return {
        "gate_status": "UNRESOLVED_INSUFFICIENT_EVIDENCE",
        "accepted": False,
        "reason": "validation_looks_exhausted_without_certifying_clean_risk",
        "val_samples_used": n_used,
        "looks_used": looks_used,
        "q_upper": round(last_q_u, 6),
        "e_hat": round(last_e_hat, 6),
        "e_lo": round(last_e_lo, 6),
        "e_hi": round(last_e_hi, 6),
        "eta_lo": round(eta_lo, 6),
        "eta_hi": round(eta_hi, 6),
    }


def calibrate_noise_interval(
    world: BlindWorldInterface,
    n_cal: int,
    delta_cal: float,
) -> Dict[str, float]:
    """Estimate repeat-pair disagreement and symmetric noise confidence interval."""
    y1, y2 = world.repeat_noop_pairs(n_cal)
    r_hat = float(np.mean(y1 != y2))
    r_rad = _hoeffding_radius(n_cal, delta_cal)
    r_lo = max(0.0, r_hat - r_rad)
    r_hi = min(0.5, r_hat + r_rad)
    return {
        "q_hat": r_hat,
        "r_cal": r_rad,
        "r_lo": r_lo,
        "r_hi": r_hi,
        "eta_lo": float(eta_from_disagree(r_lo)),
        "eta_hi": float(eta_from_disagree(r_hi)),
    }


def _fit_stage2_lacuna(
    world: BlindWorldInterface,
    support: Sequence[int],
    cal_info: Dict[str, float],
    n_fit: int = 256,
    val_looks: Tuple[int, ...] = (1024, 3072, 8192),
    delta_stage2: float = 0.01,
    q_target: float = 0.08,
) -> Tuple[Optional[int], str, Optional[Callable[[np.ndarray], np.ndarray]], Dict[str, Any]]:
    """LACUNA residual-gated Stage-2 law composition.

    1. Fit candidate parity monomial on support (direct O(n*|S|)); test with strict LACUNA gate.
    2. If rejected/unresolved AND 1 <= |S| <= 12, compose bounded degree-2 polynomial ridge
       on support; test with strict LACUNA gate (paying multi-candidate Bonferroni budget!).
    3. If |S| == 0, test constant sign with strict LACUNA gate (never accept pure-noise constants!).
    4. Never return a predictor as certified unless LACUNA residual gate ACCEPTS it;
       if all tested candidates fail or lack evidence, return explicit UNRESOLVED state.
    """
    sup = tuple(sorted(set(int(i) for i in support)))
    eta_lo = cal_info["eta_lo"]
    eta_hi = cal_info["eta_hi"]
    r_lo_raw = cal_info["r_lo"]

    # Split Stage-2 validation error budget across up to 2 sequential candidate evaluations
    delta_per_cand = delta_stage2 / 2.0

    X_fit, y_fit = world.sample_passive(n_fit)
    yf = y_fit.astype(np.float64)

    if len(sup) == 0:
        mean_y = float(np.mean(yf))
        c_sign = 1 if mean_y >= 0.0 else -1

        def pred_const(X_in: np.ndarray, c: int = c_sign) -> np.ndarray:
            return np.full(X_in.shape[0], c, dtype=np.int8)

        gate = lacuna_residual_gate(
            world, pred_const, eta_lo, eta_hi, r_lo_raw, val_looks, delta_per_cand, q_target
        )
        if gate["accepted"]:
            return c_sign, "constant", pred_const, {
                "stage2_samples": n_fit,
                "closure_mode": "lacuna_constant_accepted",
                "lacuna_gate": gate,
            }
        return None, "unresolved_constant", None, {
            "stage2_samples": n_fit,
            "closure_mode": "lacuna_constant_not_accepted",
            "lacuna_gate": gate,
        }

    # Candidate 1: Pure parity monomial on discovered support
    prod = np.prod(X_fit[:, list(sup)], axis=1, dtype=np.int16).astype(np.float64)
    parity_moment = float(np.mean(yf * prod))
    cand_sign = 1 if parity_moment >= 0.0 else -1

    def pred_parity(X_in: np.ndarray, s_idx: List[int] = list(sup), sgn: int = cand_sign) -> np.ndarray:
        p = np.prod(X_in[:, s_idx], axis=1, dtype=np.int16)
        return (sgn * p).astype(np.int8)

    gate_p = lacuna_residual_gate(
        world, pred_parity, eta_lo, eta_hi, r_lo_raw, val_looks, delta_per_cand, q_target
    )
    if gate_p["accepted"]:
        return cand_sign, "parity_monomial", pred_parity, {
            "stage2_samples": n_fit,
            "parity_moment": round(parity_moment, 6),
            "closure_mode": "lacuna_parity_accepted",
            "lacuna_gate": gate_p,
        }

    # Candidate 2: Bounded degree-2 multi-factor composition (ONLY when |S| <= 12)
    if len(sup) <= 12:
        Xs = X_fit[:, list(sup)].astype(np.float64)
        feats = [np.ones((n_fit, 1), dtype=np.float64), Xs]
        pair_indices: List[Tuple[int, int]] = []
        for a in range(len(sup)):
            for b in range(a + 1, len(sup)):
                pair_indices.append((a, b))
                feats.append((Xs[:, a] * Xs[:, b])[:, None])
        Phi = np.hstack(feats)
        reg = 1e-3 * np.eye(Phi.shape[1], dtype=np.float64)
        w = np.linalg.solve(Phi.T @ Phi + reg, Phi.T @ yf)

        def pred_poly(
            X_in: np.ndarray,
            s_idx: List[int] = list(sup),
            pairs: List[Tuple[int, int]] = pair_indices,
            weights: np.ndarray = w,
        ) -> np.ndarray:
            Xs_in = X_in[:, s_idx].astype(np.float64)
            f_in = [np.ones((X_in.shape[0], 1), dtype=np.float64), Xs_in]
            for a, b in pairs:
                f_in.append((Xs_in[:, a] * Xs_in[:, b])[:, None])
            scores = np.hstack(f_in) @ weights
            return np.where(scores >= 0.0, 1, -1).astype(np.int8)

        gate_poly = lacuna_residual_gate(
            world, pred_poly, eta_lo, eta_hi, r_lo_raw, val_looks, delta_per_cand, q_target
        )
        if gate_poly["accepted"]:
            return None, "bounded_quadratic_composition", pred_poly, {
                "stage2_samples": n_fit,
                "parity_moment": round(parity_moment, 6),
                "num_poly_features": int(Phi.shape[1]),
                "closure_mode": "lacuna_bounded_deg2_accepted",
                "parity_gate": gate_p,
                "lacuna_gate": gate_poly,
            }
        # If deg-2 was rejected but parity was merely insufficient-evidence with strong moment,
        # keep the unresolved status honest without masking parity_gate.
        return None, "unresolved_composition", None, {
            "stage2_samples": n_fit,
            "parity_moment": round(parity_moment, 6),
            "closure_mode": "lacuna_deg2_rejected_or_unresolved",
            "parity_gate": gate_p,
            "lacuna_gate": gate_p if gate_p["gate_status"] == "UNRESOLVED_INSUFFICIENT_EVIDENCE" else gate_poly,
        }

    return None, "unresolved_dense_nonparity", None, {
        "stage2_samples": n_fit,
        "parity_moment": round(parity_moment, 6),
        "closure_mode": "lacuna_abstained_dense_nonparity",
        "lacuna_gate": gate_p,
    }


# ----------------------------------------------------------------------
# Repaired Coordinate Scout: Statistically Budgeted Adaptive Quiet Certification (FAIL-005)
# ----------------------------------------------------------------------
def run_r3_coord_adaptive_r1(
    world: BlindWorldInterface,
    look_schedule: Tuple[int, ...] = (128, 256, 512, 1024, 2048, 3072),
    n_cal: int = 4096,
    delta: float = 0.01,
    min_excess_m: float = 0.11,
    q_target: float = 0.08,
    conditioned_values: Optional[Dict[int, int]] = None,
) -> DiscoveryResult:
    """Adaptive multi-look coordinate scout paying full FWER budget delta/(2*d*L)."""
    t0_w, t0_c = time.perf_counter(), time.process_time()
    d = world.dim
    L = len(look_schedule)

    # Split delta: delta/3 calibration, delta/3 scouting, delta/3 Stage-2 LACUNA
    cal_info = calibrate_noise_interval(world, n_cal=n_cal, delta_cal=delta / 3.0)
    q_hat = cal_info["q_hat"]
    r_cal = cal_info["r_cal"]
    alpha_coord_look = (delta / 3.0) / (d * L)

    ring: List[int] = []
    quiet: List[int] = []
    unresolved: List[int] = []

    for i in range(d):
        disagreements = 0
        n_so_far = 0
        state = "UNRESOLVED"
        for target_n in look_schedule:
            add_n = target_n - n_so_far
            masks = np.zeros((add_n, d), dtype=bool)
            masks[:, i] = True
            y1, y2 = world.paired_flip_queries(masks, conditioned_values=conditioned_values)
            disagreements += int(np.count_nonzero(y1 != y2))
            n_so_far = target_n

            p_hat = disagreements / n_so_far
            r_c = _hoeffding_radius(n_so_far, alpha_coord_look)
            r_tot = r_c + r_cal
            d_hat = p_hat - q_hat

            if d_hat - r_tot > min_excess_m:
                state = "RING"
                break
            elif d_hat + r_tot < min_excess_m:
                state = "QUIET_AT_RESOLUTION"
                break
        if state == "RING":
            ring.append(i)
        elif state == "QUIET_AT_RESOLUTION":
            quiet.append(i)
        else:
            unresolved.append(i)

    sign, law_kind, pred_fn, s2_meta = _fit_stage2_lacuna(
        world, ring, cal_info, n_fit=512, val_looks=(1024, 3072, 8192), delta_stage2=delta / 3.0, q_target=q_target
    )

    gate_status = s2_meta.get("lacuna_gate", {}).get("gate_status", "")
    if gate_status == "UNRESOLVED_MODEL_OR_INSTRUMENT_INCOMPATIBLE":
        status = "UNRESOLVED_MODEL_OR_INSTRUMENT_INCOMPATIBLE"
    elif len(unresolved) > 0:
        status = "UNRESOLVED_AMBIGUOUS"
    elif not s2_meta.get("lacuna_gate", {}).get("accepted", False):
        status = "UNRESOLVED_INSUFFICIENT_EVIDENCE"
    else:
        status = "RESOLVED"

    world.cost.wall_time_s += time.perf_counter() - t0_w
    world.cost.cpu_time_s += time.process_time() - t0_c
    world.cost.retained_bytes_est = d * 16

    method = (
        "R3_COORD_ADAPTIVE_R1_COND_CONTEXT"
        if conditioned_values is not None
        else "R3_COORD_ADAPTIVE_R1"
    )
    return DiscoveryResult(
        method=method,
        regime=world.regime,
        noise_tag=world.noise_tag,
        status=status,
        discovered_support=tuple(ring),
        unresolved_coords=tuple(unresolved),
        recovered_sign=sign,
        recovered_law_kind=law_kind,
        predict_fn=pred_fn,
        metadata={
            "n_cal": n_cal,
            "look_schedule": list(look_schedule),
            "q_hat": round(q_hat, 6),
            "r_cal": round(r_cal, 6),
            "min_excess_m": min_excess_m,
            "quiet_count": len(quiet),
            "unresolved_count": len(unresolved),
            **s2_meta,
        },
        cost=world.cost.to_dict(),
    )


# ----------------------------------------------------------------------
# Repaired SCINTILLA-01-R1: LACUNA + Switching Ablations + Nonempty-Mask Ablation
# ----------------------------------------------------------------------
def run_r3_scintilla_r1(
    world: BlindWorldInterface,
    delta: float = 0.01,
    min_excess_m: float = 0.11,
    look_schedule: Tuple[int, ...] = (128, 256, 512, 1024, 3072),
    n_cal: int = 4096,
    max_node_visits: int = 160,
    mask_mode: str = "randomized",            # "randomized", "fixed", "nonempty_small"
    switching_policy: str = "cost_aware",     # "original_fallback", "shallow_tripwire", "cost_aware", "abstain"
    q_target: float = 0.08,
    scout_seed: int = 20261215,
    method_override: Optional[str] = None,
) -> DiscoveryResult:
    """Repaired SCINTILLA-01-R1 with full FWER accounting and LACUNA composition."""
    t0_w, t0_c = time.perf_counter(), time.process_time()
    d = world.dim
    rng = np.random.Generator(np.random.PCG64(scout_seed))

    # Strict FWER split: delta/3 calibration, delta/3 scouting (tree + fallback), delta/3 LACUNA Stage-2
    cal_info = calibrate_noise_interval(world, n_cal=n_cal, delta_cal=delta / 3.0)
    q_hat = cal_info["q_hat"]
    r_cal = cal_info["r_cal"]

    M = int(max_node_visits)
    L = len(look_schedule)
    if switching_policy == "abstain":
        delta_tree = delta / 3.0
        delta_fb = 0.0
    else:
        delta_tree = delta / 6.0
        delta_fb = delta / 6.0
    alpha_look = delta_tree / (M * L)

    queue: List[Tuple[int, int]] = [(0, d)]
    ring_coords: List[int] = []
    quiet_groups: List[Tuple[int, int]] = []
    unresolved_groups: List[Tuple[int, int]] = []
    nodes_visited = 0
    total_looks = 0
    switched_to_coord = False
    switch_reason = "none"

    # Track level-based occupancy for shallow_tripwire and cost_aware switching
    shallow_total = 0
    shallow_ring = 0
    avg_probes_per_node_acc = 0

    def _generate_group_masks(n_rows: int, lo: int, hi: int) -> np.ndarray:
        width = hi - lo
        masks = np.zeros((n_rows, d), dtype=bool)
        if width == 1 or mask_mode == "fixed":
            masks[:, lo:hi] = True
            return masks

        sub_mask = rng.random((n_rows, width)) < 0.5
        world.cost.random_bits_generated += n_rows * width

        if mask_mode == "nonempty_small" and 2 <= width <= 8:
            # Isolated small-group ablation: reject empty (all-False) masks so every probe actuates >=1 var
            empty = ~np.any(sub_mask, axis=1)
            while np.any(empty):
                n_emp = int(np.count_nonzero(empty))
                sub_mask[empty] = rng.random((n_emp, width)) < 0.5
                world.cost.random_bits_generated += n_emp * width
                empty = ~np.any(sub_mask, axis=1)

        masks[:, lo:hi] = sub_mask
        return masks

    def probe_group(lo: int, hi: int) -> Tuple[str, float, float, int]:
        nonlocal total_looks, avg_probes_per_node_acc
        disagreements = 0
        n_so_far = 0
        state = "UNRESOLVED"
        d_hat = 0.0
        r_tot = 1.0

        for target_n in look_schedule:
            add_n = target_n - n_so_far
            total_looks += 1
            masks = _generate_group_masks(add_n, lo, hi)
            y1, y2 = world.paired_flip_queries(masks)
            disagreements += int(np.count_nonzero(y1 != y2))
            n_so_far = target_n

            p_hat = disagreements / n_so_far
            r_g = _hoeffding_radius(n_so_far, alpha_look)
            r_tot = r_g + r_cal
            d_hat = p_hat - q_hat

            if d_hat - r_tot > min_excess_m:
                state = "RING"
                break
            elif d_hat + r_tot < min_excess_m:
                state = "QUIET_AT_RESOLUTION"
                break
            else:
                state = "UNRESOLVED"

        avg_probes_per_node_acc += n_so_far
        return state, d_hat, r_tot, n_so_far

    def _run_adaptive_coord_fallback(remaining_coords: List[int]) -> None:
        if not remaining_coords:
            return
        n_rem = len(remaining_coords)
        fb_looks = tuple(n for n in look_schedule if n <= 3072) or (look_schedule[0],)
        L_fb = len(fb_looks)
        alpha_fb = delta_fb / (max(1, n_rem) * L_fb)
        for c in remaining_coords:
            disagreements = 0
            n_so_far = 0
            state = "UNRESOLVED"
            for target_n in fb_looks:
                add_n = target_n - n_so_far
                masks = np.zeros((add_n, d), dtype=bool)
                masks[:, c] = True
                y1, y2 = world.paired_flip_queries(masks)
                disagreements += int(np.count_nonzero(y1 != y2))
                n_so_far = target_n

                p_hat = disagreements / n_so_far
                r_c = _hoeffding_radius(n_so_far, alpha_fb)
                r_tot = r_c + r_cal
                d_hat = p_hat - q_hat
                if d_hat - r_tot > min_excess_m:
                    state = "RING"
                    break
                elif d_hat + r_tot < min_excess_m:
                    state = "QUIET_AT_RESOLUTION"
                    break
            if state == "RING":
                ring_coords.append(c)
            elif state == "QUIET_AT_RESOLUTION":
                quiet_groups.append((c, c + 1))
            else:
                unresolved_groups.append((c, c + 1))

    while queue:
        # Check switching / budget policies before popping next node
        if nodes_visited >= M:
            if switching_policy == "abstain":
                unresolved_groups.extend(queue)
                queue.clear()
                switch_reason = "budget_cap_abstain"
                break
            else:
                switched_to_coord = True
                switch_reason = f"{switching_policy}_budget_cap"
                rem = [c for lo, hi in queue for c in range(lo, hi)]
                queue.clear()
                _run_adaptive_coord_fallback(rem)
                break

        lo, hi = queue.pop(0)
        nodes_visited += 1
        decision, d_hat, r_tot, n_used = probe_group(lo, hi)
        width = hi - lo

        # Record shallow occupancy at level-3 granularity (width == max(2, d // 8), 8 bins total)
        # so sparse k <= 4 cannot saturate all bins (at most 4/8 <= 0.50), whereas dense laws hit ~1.0.
        target_w = max(2, d // 8)
        if max(2, d // 16) <= width <= target_w:
            shallow_total += 1
            if decision == "RING":
                shallow_ring += 1

        if decision == "RING":
            if width == 1:
                ring_coords.append(lo)
            else:
                mid = (lo + hi) // 2
                queue.append((lo, mid))
                queue.append((mid, hi))
        elif decision == "QUIET_AT_RESOLUTION":
            quiet_groups.append((lo, hi))
        else:
            unresolved_groups.append((lo, hi))

        # Check mid-search switching after level-3 coverage (>= 7 bins observed)
        if queue and switching_policy in ("shallow_tripwire", "cost_aware") and shallow_total >= 7:
            rem_coords = sum(b - a for a, b in queue)
            occ = shallow_ring / shallow_total
            # Shallow occupancy tripwire: >= 85% of level-3 bins ring -> dense law, switch immediately
            if switching_policy == "shallow_tripwire" and occ >= 0.85:
                switched_to_coord = True
                switch_reason = "shallow_occupancy_tripwire"
                rem = [c for a, b in queue for c in range(a, b)]
                queue.clear()
                _run_adaptive_coord_fallback(rem)
                break

            # Cost-aware switching: compare expected remaining tree calls vs adaptive coord calls
            if switching_policy == "cost_aware" and occ >= 0.75:
                avg_n = avg_probes_per_node_acc / max(1, nodes_visited)
                est_tree_nodes = min(M - nodes_visited, max(1.0, 2.0 * occ * rem_coords))
                est_coord_calls = rem_coords * min(look_schedule[1] if len(look_schedule) > 1 else look_schedule[0], avg_n)
                est_tree_calls = est_tree_nodes * avg_n
                if est_coord_calls < est_tree_calls + (0.5 * rem_coords * avg_n):
                    switched_to_coord = True
                    switch_reason = "cost_aware_occupancy_switch"
                    rem = [c for a, b in queue for c in range(a, b)]
                    queue.clear()
                    _run_adaptive_coord_fallback(rem)
                    break

    ring_sorted = tuple(sorted(set(ring_coords)))
    unresolved_coords = tuple(
        sorted(set(c for lo, hi in unresolved_groups for c in range(lo, hi)))
    )

    sign, law_kind, pred_fn, s2_meta = _fit_stage2_lacuna(
        world,
        ring_sorted,
        cal_info,
        n_fit=512,
        val_looks=(1024, 3072, 8192),
        delta_stage2=delta / 3.0,
        q_target=q_target,
    )

    gate_status = s2_meta.get("lacuna_gate", {}).get("gate_status", "")
    if gate_status == "UNRESOLVED_MODEL_OR_INSTRUMENT_INCOMPATIBLE":
        status = "UNRESOLVED_MODEL_OR_INSTRUMENT_INCOMPATIBLE"
    elif len(unresolved_coords) > 0:
        status = "UNRESOLVED_BUDGET_CAP" if (nodes_visited >= M and not switched_to_coord) else "UNRESOLVED_AMBIGUOUS"
    elif not s2_meta.get("lacuna_gate", {}).get("accepted", False):
        status = "UNRESOLVED_INSUFFICIENT_EVIDENCE"
    else:
        status = "RESOLVED"

    world.cost.wall_time_s += time.perf_counter() - t0_w
    world.cost.cpu_time_s += time.process_time() - t0_c
    world.cost.retained_bytes_est = (nodes_visited + len(unresolved_groups) + len(ring_sorted)) * 64

    if method_override:
        method_name = method_override
    elif mask_mode == "randomized" and switching_policy == "cost_aware":
        method_name = "R3_SCINTILLA_R1_COST_AWARE"
    else:
        method_name = f"R3_SCINTILLA_R1_{mask_mode.upper()}_{switching_policy.upper()}"

    return DiscoveryResult(
        method=method_name,
        regime=world.regime,
        noise_tag=world.noise_tag,
        status=status,
        discovered_support=ring_sorted,
        unresolved_coords=unresolved_coords,
        unresolved_groups=unresolved_groups,
        recovered_sign=sign,
        recovered_law_kind=law_kind,
        predict_fn=pred_fn,
        metadata={
            "q_hat": round(q_hat, 6),
            "r_cal": round(r_cal, 6),
            "min_excess_m": min_excess_m,
            "look_schedule": list(look_schedule),
            "max_node_visits": M,
            "nodes_visited": nodes_visited,
            "total_looks": total_looks,
            "shallow_total": shallow_total,
            "shallow_ring": shallow_ring,
            "switched_to_coord": switched_to_coord,
            "switch_reason": switch_reason,
            "quiet_groups_count": len(quiet_groups),
            "unresolved_groups_count": len(unresolved_groups),
            "unresolved_coords_count": len(unresolved_coords),
            "mask_mode": mask_mode,
            "switching_policy": switching_policy,
            **s2_meta,
        },
        cost=world.cost.to_dict(),
    )
