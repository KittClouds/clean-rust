"""C02-00 Mandatory Seam Closures:
1. SCINTILLA-01-R2 with exact per-depth node bookkeeping (no mixed-depth aggregation!)
   and distinguishable switching variants:
   - original_fallback
   - depth_scaled_occupancy
   - cost_aware
2. Multi-lag disagreement spectrum correlated-noise triage separating proposed vs committed
   knowledge mutations across IID, stationary sticky, finite correlated burst, and genuine world change.
"""

from __future__ import annotations

import math
import time
from collections import defaultdict
from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from sim.binary_world import BlindWorldInterface
from acquirers.learners import DiscoveryResult, _hoeffding_radius
from acquirers.learners_r1 import calibrate_noise_interval, _fit_stage2_lacuna


def run_r3_scintilla_r2(
    world: BlindWorldInterface,
    delta: float = 0.01,
    min_excess_m: float = 0.11,
    look_schedule: Tuple[int, ...] = (128, 256, 512, 1024, 3072, 4096),
    n_cal: int = 4096,
    max_node_visits: int = 256,
    switching_policy: str = "cost_aware",  # "original_fallback", "depth_scaled_occupancy", "cost_aware", "abstain"
    q_target: float = 0.08,
    scout_seed: int = 20261215,
) -> DiscoveryResult:
    """SCINTILLA-01-R2 with explicit (lo, hi, depth) node tuples and exact per-depth occupancy."""
    t0_w, t0_c = time.perf_counter(), time.process_time()
    d = world.dim
    rng = np.random.Generator(np.random.PCG64(scout_seed))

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

    # Explicit (node_id, lo, hi, depth) — never mix depths!
    queue: List[Tuple[int, int, int, int]] = [(0, 0, d, 0)]
    next_node_id = 1
    ring_coords: List[int] = []
    quiet_groups: List[Tuple[int, int]] = []
    unresolved_groups: List[Tuple[int, int]] = []
    nodes_visited = 0
    total_looks = 0
    switched_to_coord = False
    switch_reason = "none"

    # Per-depth exact bookkeeping
    depth_visited: Dict[int, int] = defaultdict(int)
    depth_ring: Dict[int, int] = defaultdict(int)
    avg_probes_per_node_acc = 0

    def probe_group(lo: int, hi: int) -> Tuple[str, float, float, int]:
        nonlocal total_looks, avg_probes_per_node_acc
        disagreements = 0
        n_so_far = 0
        width = hi - lo
        state = "UNRESOLVED"
        d_hat = 0.0
        r_tot = 1.0

        for target_n in look_schedule:
            add_n = target_n - n_so_far
            total_looks += 1
            masks = np.zeros((add_n, d), dtype=bool)
            if width == 1:
                masks[:, lo:hi] = True
            else:
                sub_mask = rng.random((add_n, width)) < 0.5
                world.cost.random_bits_generated += add_n * width
                masks[:, lo:hi] = sub_mask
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
        fb_looks = look_schedule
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

    # Target inspection depths:
    # - depth 4 (16 bins): trigger only at extreme saturation >= 0.9375 (>=15/16, ~0.018% for k<=16, 100% for dense)
    # - depth 5 (32 bins, d>=128): trigger at >= 0.80 (0% possible for k<=16 since 16/32=50%)
    primary_depth = 5 if d >= 128 else 4
    min_bins_primary = 20 if primary_depth == 5 else 12

    while queue:
        if nodes_visited >= M:
            if switching_policy == "abstain":
                unresolved_groups.extend((lo, hi) for _, lo, hi, _ in queue)
                queue.clear()
                switch_reason = "budget_cap_abstain"
                break
            else:
                switched_to_coord = True
                switch_reason = f"{switching_policy}_budget_cap"
                rem = [c for _, lo, hi, _ in queue for c in range(lo, hi)]
                queue.clear()
                _run_adaptive_coord_fallback(rem)
                break

        node_id, lo, hi, depth = queue.pop(0)
        nodes_visited += 1
        decision, d_hat, r_tot, n_used = probe_group(lo, hi)
        width = hi - lo

        depth_visited[depth] += 1
        if decision == "RING":
            depth_ring[depth] += 1

        if decision == "RING":
            if width == 1:
                ring_coords.append(lo)
            else:
                mid = (lo + hi) // 2
                queue.append((next_node_id, lo, mid, depth + 1))
                next_node_id += 1
                queue.append((next_node_id, mid, hi, depth + 1))
                next_node_id += 1
        elif decision == "QUIET_AT_RESOLUTION":
            quiet_groups.append((lo, hi))
        else:
            unresolved_groups.append((lo, hi))

        # Exact-depth occupancy switching (never mixes nodes across depths!)
        if queue and switching_policy in ("depth_scaled_occupancy", "cost_aware"):
            min_q_depth = min(item[3] for item in queue)
            # Fast dense catch at exact completed depth 4 (>= 15/16 = 0.9375 saturation)
            trigger_d4 = (
                d >= 128
                and min_q_depth > 4
                and depth_visited[4] >= 16
                and (depth_ring[4] / depth_visited[4]) >= 0.9375
            )
            trigger_primary = min_q_depth > primary_depth and depth_visited[primary_depth] >= min_bins_primary
            if trigger_d4 or trigger_primary:
                eval_d = 4 if trigger_d4 else primary_depth
                occ = depth_ring[eval_d] / depth_visited[eval_d]
                rem_coords = sum(b - a for _, a, b, _ in queue)
                if switching_policy == "depth_scaled_occupancy" and (occ >= 0.85 or trigger_d4):
                    switched_to_coord = True
                    switch_reason = f"depth_{eval_d}_occupancy_tripwire"
                    rem = [c for _, a, b, _ in queue for c in range(a, b)]
                    queue.clear()
                    _run_adaptive_coord_fallback(rem)
                    break
                elif switching_policy == "cost_aware" and (occ >= 0.80 or trigger_d4):
                    avg_n = avg_probes_per_node_acc / max(1, nodes_visited)
                    est_tree_nodes = min(M - nodes_visited, max(1.0, 2.0 * occ * rem_coords))
                    est_coord_calls = rem_coords * min(look_schedule[1] if len(look_schedule) > 1 else look_schedule[0], avg_n)
                    est_tree_calls = est_tree_nodes * avg_n
                    if est_coord_calls < est_tree_calls + (0.5 * rem_coords * avg_n):
                        switched_to_coord = True
                        switch_reason = f"depth_{eval_d}_cost_aware_switch"
                        rem = [c for _, a, b, _ in queue for c in range(a, b)]
                        queue.clear()
                        _run_adaptive_coord_fallback(rem)
                        break

    ring_sorted = tuple(sorted(set(ring_coords)))
    unresolved_coords = tuple(sorted(set(c for lo, hi in unresolved_groups for c in range(lo, hi))))

    sign, law_kind, pred_fn, s2_meta = _fit_stage2_lacuna(
        world, ring_sorted, cal_info, n_fit=512, val_looks=(1024, 3072, 8192), delta_stage2=delta / 3.0, q_target=q_target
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

    return DiscoveryResult(
        method=f"R3_SCINTILLA_R2_{switching_policy.upper()}",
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
            "nodes_visited": nodes_visited,
            "depth_visited": dict(sorted(depth_visited.items())),
            "depth_ring": dict(sorted(depth_ring.items())),
            "primary_depth": primary_depth,
            "switched_to_coord": switched_to_coord,
            "switch_reason": switch_reason,
            "switching_policy": switching_policy,
            **s2_meta,
        },
        cost=world.cost.to_dict(),
    )


# ----------------------------------------------------------------------
# Multi-Lag Disagreement Spectrum Correlated-Noise Triage (C02-00)
# ----------------------------------------------------------------------
def compute_lag_disagreement_spectrum(
    obs_stream: np.ndarray,
    lags: Tuple[int, ...] = (1, 2, 4, 8, 16, 32),
) -> Dict[str, Any]:
    """Compute empirical lag disagreement q(lag) = P(y_t != y_{t+lag}) on fixed-input stream."""
    n = len(obs_stream)
    spectrum: Dict[int, float] = {}
    counts: Dict[int, int] = {}
    for lag in lags:
        if lag < n:
            diff = obs_stream[:-lag] != obs_stream[lag:]
            spectrum[lag] = round(float(np.mean(diff)), 6)
            counts[lag] = int(len(diff))
    q1 = spectrum.get(lags[0], 0.0)
    q_far = spectrum.get(lags[-1], q1)
    q_mid = spectrum.get(lags[len(lags) // 2], q1)

    # Check non-stationarity: compare first-half vs second-half sample mean
    half = n // 2
    mean1 = float(np.mean(obs_stream[:half]))
    mean2 = float(np.mean(obs_stream[half:]))
    shift_mag = abs(mean2 - mean1)

    # Cluster-burst test: compare empirical variance of 8-step window sums vs IID binomial expectation
    b_size = 8
    n_blocks = n // b_size
    if n_blocks >= 4:
        blocks = obs_stream[: n_blocks * b_size].reshape(n_blocks, b_size)
        block_means = np.mean(blocks, axis=1)
        emp_var_blocks = float(np.var(block_means))
        # Expected block-mean variance under IID binary outcomes with variance var(obs_stream)/b_size
        iid_var_exp = float(np.var(obs_stream)) / b_size
        dispersion_ratio = emp_var_blocks / max(iid_var_exp, 1e-6)
    else:
        dispersion_ratio = 1.0

    # Lag-spectrum rise: stationary sticky noise rises monotonically with lag;
    # finite block bursts inflate block dispersion_ratio >> 1.5 and short-lag rise.
    lag_rise = q_far - q1
    mid_rise = q_mid - q1
    return {
        "spectrum": spectrum,
        "pair_counts": counts,
        "q_lag1": q1,
        "q_mid": q_mid,
        "q_far": q_far,
        "lag_rise": round(lag_rise, 6),
        "mid_rise": round(mid_rise, 6),
        "half_shift_mag": round(shift_mag, 6),
        "block_dispersion_ratio": round(dispersion_ratio, 4),
    }


def multi_lag_temporal_triage(
    y_calib_stream: np.ndarray,   # consecutive observations at fixed calibration input x_cal
    y_panel: np.ndarray,          # shape (reps, n_states) observations across 64-state panel
    old_law: np.ndarray,          # shape (n_states,)
    archive_laws: List[Tuple[str, np.ndarray]],
    eta_nominal: float = 0.15,
    lags: Tuple[int, ...] = (1, 2, 4, 8, 16, 32),
) -> Dict[str, Any]:
    """Classify temporal stream separating proposed knowledge mutations from committed mutations."""
    spec = compute_lag_disagreement_spectrum(y_calib_stream, lags=lags)
    reps, n_states = y_panel.shape
    dec = np.sign(y_panel.sum(axis=0))
    nd = int(np.sum(dec != old_law))

    # Proposed candidate mutation from raw disagreement count
    matched_arch: Optional[str] = None
    for aid, avec in archive_laws:
        if np.array_equal(dec, avec):
            matched_arch = aid
            break

    if nd == 0:
        proposed_mutation = "NONE"
    elif nd <= 8:
        proposed_mutation = "REFINE_CANDIDATE"
    elif matched_arch is not None:
        proposed_mutation = f"SWITCH_CANDIDATE:{matched_arch}"
    else:
        proposed_mutation = "SUSPEND_CANDIDATE"

    # Multi-lag diagnostic:
    # 1. If lag_rise > 0.06 OR block_dispersion_ratio > 1.85, calibration stream shows temporal correlation!
    # 2. Distinguish stationary sticky/burst corruption from genuine world change:
    #    - In genuine world change (with IID noise), lag_rise is small (~0) OR half_shift_mag is large on the
    #      world-change monitor AND panel disagreement nd is persistent across independent draws.
    #    - Wait: if the calibration stream itself is at fixed x_cal and x_cal changed mid-stream, half_shift_mag > 0.6
    #      while intra-half lag_rise is ~0! Let's check intra-half lag spectrum too!
    half = len(y_calib_stream) // 2
    spec_h1 = compute_lag_disagreement_spectrum(y_calib_stream[:half], lags=(1, 2, 4, 8, 16))
    spec_h2 = compute_lag_disagreement_spectrum(y_calib_stream[half:], lags=(1, 2, 4, 8, 16))
    intra_lag_rise = max(spec_h1["lag_rise"], spec_h2["lag_rise"])
    intra_disp = max(spec_h1["block_dispersion_ratio"], spec_h2["block_dispersion_ratio"])

    corr_detected = (intra_lag_rise > 0.09) or (intra_disp > 2.25)
    world_step_in_calib = (spec["half_shift_mag"] > 0.70) and (intra_lag_rise <= 0.09) and (intra_disp <= 2.25)

    # Panel split-half repeatability check
    h1_dec = np.sign(y_panel[: reps // 2].sum(axis=0))
    h2_dec = np.sign(y_panel[reps // 2 : 2 * (reps // 2)].sum(axis=0))
    panel_split_inconsistency = int(np.sum(h1_dec != h2_dec))

    if corr_detected or panel_split_inconsistency > 8:
        disposition = "INSTRUMENT_OR_WORLD_UNRESOLVED_CORR_NOISE"
        committed_mutation = "NONE_BLOCKED_BY_CORR_GUARD"
    elif world_step_in_calib or nd > 8:
        if matched_arch is not None:
            disposition = "SWITCH_CANDIDATE_VALIDATED"
            committed_mutation = f"SWITCH_TO:{matched_arch}"
        else:
            disposition = "SUSPEND_CANDIDATE"
            committed_mutation = "SUSPEND_OLD_LAW"
    elif nd > 0:
        disposition = "REFINE_CANDIDATE"
        committed_mutation = "LOCAL_REFINE_PROPOSED"
    else:
        disposition = "RETAIN"
        committed_mutation = "NONE"

    return {
        "disposition": disposition,
        "proposed_mutation": proposed_mutation,
        "committed_mutation": committed_mutation,
        "nd_with_old": nd,
        "panel_split_inconsistency": panel_split_inconsistency,
        "corr_detected": corr_detected,
        "world_step_in_calib": world_step_in_calib,
        "intra_lag_rise": round(intra_lag_rise, 5),
        "intra_block_dispersion": round(intra_disp, 4),
        "q_lag1": spec["q_lag1"],
        "q_far": spec["q_far"],
    }
